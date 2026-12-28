# ci

[![ci](https://github.com/al-maisan/ci/actions/workflows/ci.yml/badge.svg?branch=main)](https://github.com/al-maisan/ci/actions/workflows/ci.yml)
[![latest tag](https://img.shields.io/github/v/tag/al-maisan/ci?sort=semver)](https://github.com/al-maisan/ci/tags)
[![licence: GPL-3.0](https://img.shields.io/github/license/al-maisan/ci)](LICENSE)

Shared, hardened GitHub Actions workflows for Go repos: gmt-mail,
node-tracker, newsagent and verity-team/dws call them; anarchy has its own
workflows, and the daily digest covers it too.

A Go repo calls two reusable workflows from here instead of copying CI steps:
one builds and tests it, the other keeps it patched (vulnerable code, Go patch
releases, distro Go versions). One daily Telegram digest covers all repos.
The security rules (no token permissions, pinned actions, pinned runner
image) live in one place.

| Workflow | What it does | Called from |
|---|---|---|
| [`go-ci.yml`](.github/workflows/go-ci.yml) | build and test: `go mod verify`, `go mod tidy -diff`, `make ci`; lints the repo's workflows | the repo's `ci.yml` |
| [`go-deps.yml`](.github/workflows/go-deps.yml) | dependency checks: `govulncheck`, new Go patch release, build with each distro's Go | the repo's `deps.yml` |
| [`digest.yml`](.github/workflows/digest.yml) | one Telegram message a day for all repos in [`digest-repos.txt`](digest-repos.txt) | runs here, daily |

Contents: [Quick start](#quick-start) ·
[go-ci.yml](#go-ciyml) · [go-deps.yml](#go-depsyml) · [digest.yml](#digestyml) ·
[Versions and pinning](#versions-and-pinning) · [Security](#security) ·
[Process](#process) · [Develop](#develop) · [Licence](#licence)

## Quick start

The calling repo needs:

- to be public: every job runs with a token without permissions, which cannot
  check out a private repo (granting `contents: read` in the caller does not
  help, the job's own `permissions: {}` wins);
- a `.go-version` file with the Go that releases are built with
  (`MAJOR.MINOR.PATCH`, e.g. `1.26.12`), or `go-version-file: go.mod` when
  go.mod has a `toolchain` line;
- a `Makefile` with a `ci` target (for `go-ci.yml`).

Then add the two files below ([ci.yml](#go-ciyml), [deps.yml](#go-depsyml))
to `.github/workflows/`, with the commit of the newest
[tag](https://github.com/al-maisan/ci/tags) after the `@`.

What a run looks like (this repo calls both workflows on itself; the caller's
job ids here are `ci`, `self` and `self-no-distro`; the last one calls
`go-deps.yml` without `distro-images`, so its `distro-go` is skipped):

```console
$ gh run view 51965559316 -R al-maisan/ci
✓ main ci · 51965559316

JOBS
✓ ci / workflows in 20s (ID 160668383800)
✓ ci / test in 9s (ID 160668384098)
✓ self-no-distro / vuln in 23s (ID 160668384116)
✓ self / go-patch in 6s (ID 160668384125)
✓ self / vuln in 29s (ID 160668384172)
✓ self-no-distro / go-patch in 7s (ID 160668384179)
✓ self / distro-go (fedora:44) in 41s (ID 160668384215)
✓ self / distro-go (ubuntu:26.04) in 32s (ID 160668384429)
- self-no-distro / distro-go (${{ matrix.image }}) (ID 160668385916)
```

## go-ci.yml

Build and test. In the tags since `v1.1.0`.

| Job | What it runs | Timeout |
|---|---|---|
| `test` | the Go in `go-version-file`, `go mod verify`, `go mod tidy -diff`, installs golangci-lint when `golangci-lint: <version>` is given, then `make <target>` | 30 min |
| `workflows` | actionlint and zizmor (pinned by hash in `requirements/zizmor.txt`) on the repo's `.github` | 10 min |

Each repo's `ci` target holds its own checks (tests with `-race`), so
`make ci` locally runs what CI runs. The workflow only installs golangci-lint;
the Makefile runs it.

`workflows` builds the actionlint that this repo's `go.mod` pins and runs it
in the caller's checkout, so it reads the caller's `.github/actionlint.yaml`
(if any).

### Inputs

| Input | Type | Default | Meaning |
|---|---|---|---|
| `go-version-file` | string | `.go-version` | File with the release Go version (`MAJOR.MINOR.PATCH`), or a go.mod with a `toolchain` line |
| `golangci-lint` | string | `""` | golangci-lint version to install (e.g. `v2.16.0`); empty installs none |
| `fetch-depth` | number | `1` | Commits to fetch; `0` fetches all history and tags |
| `target` | string | `ci` | Make target to run |

Secrets: none. Permissions: none (`permissions: {}` on the workflow and on
every job).

### Use

`.github/workflows/ci.yml` in the calling repo:

```yaml
name: ci
on:
  push:
    branches: [main]
  pull_request:
permissions: {}
concurrency:
  group: ci-${{ github.ref }}
  cancel-in-progress: ${{ github.event_name == 'pull_request' }}
jobs:
  ci:
    uses: al-maisan/ci/.github/workflows/go-ci.yml@<commit of the newest tag> # v2.0.1
    with:
      golangci-lint: v2.16.0
```

Required checks: `ci / test`, `ci / workflows` (`<caller's job id> / <job>`).

## go-deps.yml

Dependency checks. In the tags since `v1.0.0`.

| Job | What fails it | When | Timeout |
|---|---|---|---|
| `vuln` | `govulncheck` finds vulnerable code the repo calls, stdlib included (runs with the Go in `go-version-file`, default `.go-version`) | always | 15 min |
| `go-patch` | a newer Go patch release of the minor in `go-version-file` (default `.go-version`; for a go.mod, its `toolchain` line) is out, or that minor is no longer supported | not on pull requests | 5 min |
| `distro-go (<image>)` | the repo does not build or vet with a distro's own Go (`GOTOOLCHAIN=local`), e.g. go.mod needs Go 1.26.10 but Ubuntu ships 1.26.8 | when `distro-images` is set | 20 min |

`govulncheck` is the version this repo's `go.mod` pins. `go-patch` reads the
release list from `https://go.dev/dl/?mode=json`. `distro-go` installs
`golang-any` (Ubuntu, Debian) or `golang` (Fedora) in the image and runs
`go build ./... && go vet ./...`.

### Inputs

| Input | Type | Default | Meaning |
|---|---|---|---|
| `distro-images` | string | `"[]"` | JSON list of `ubuntu:*`, `debian:*` or `fedora:*` images, e.g. `["ubuntu:26.04", "fedora:44"]`; `[]` (an empty list) skips `distro-go` |
| `go-version-file` | string | `.go-version` | File with the release Go version (`MAJOR.MINOR.PATCH`), or a go.mod with a `toolchain` line |

`distro-images` must list the real packaging targets. Any other image name
fails `distro-go`.

### Secrets

None since `v2.0.0`; failures reach Telegram through [digest.yml](#digestyml).
Up to `v1.3.0` the jobs `notify` and `pr-opened` sent a message per failure
and per Dependabot pull request, with the secrets `TELEGRAM_BOT_TOKEN` and
`TELEGRAM_CHAT_ID`.

Permissions: none (`permissions: {}` on the workflow and on every job).

### Use

`.github/workflows/deps.yml` in the calling repo:

```yaml
name: deps
on:
  pull_request:
  schedule:
    - cron: "17 */6 * * *"
  workflow_dispatch:
permissions: {}
jobs:
  deps:
    uses: al-maisan/ci/.github/workflows/go-deps.yml@<commit of the newest tag> # v2.0.1
    with:
      distro-images: '["ubuntu:26.04", "fedora:44", "fedora:45"]'
```

Add the repo to [`digest-repos.txt`](digest-repos.txt) so its failures and
Dependabot pull requests reach the daily digest.

## digest.yml

Runs here every day at 07:05 UTC (and by hand: `gh workflow run digest.yml
-R al-maisan/ci`). [`scripts/digest.sh`](scripts/digest.sh) reads each repo in
[`digest-repos.txt`](digest-repos.txt) and lists, since the last successful
digest run started (minus 2 hours, at least 26 hours, at most 7 days; GitHub
starts schedules hours late at times, and an item can show on two days):

- a warning when the repo had no scheduled run in the last 48 hours: GitHub
  turns off the schedules of a public repo after 60 days without activity;
- failed, cancelled or timed-out workflow runs on the default branch (not
  pull request runs), one line per workflow file with the count and the last
  run; GitHub's own Dependabot and CodeQL runs are named by kind;
- Dependabot pull requests opened and still open, newest first, at most 10
  per repo.

It sends one message, and none when there is nothing to report, except a
short "all quiet" on Mondays, so a digest that stopped working shows within
a week, and a "digest failed" message when the job fails. A long digest is cut at whole lines below Telegram's 4096 characters.
The repos are public, so the job's own token reads them (`actions: read`);
`ci.yml` runs the script on every pull request, without sending, to show
that. Open Dependabot alerts are not listed: reading them needs a token
with access to each repo's security alerts.

Only this repo needs the secrets, typed at the prompt (never on the command
line):

```sh
for s in TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID; do gh secret set $s --app actions -R al-maisan/ci; done
```

## Versions and pinning

- Releases are signed tags `vMAJOR.MINOR.PATCH` on `main`
  ([list](https://github.com/al-maisan/ci/tags)).
- Pin the full commit sha of a tag, with the tag in a comment:
  `@cd4474745f94090503c2d68a5a31d266b5140fd8 # v1.2.0`. A tag or branch name
  can be moved to other code later; a commit sha cannot.
- The tools come from the same commit: the workflow checks out this repo at
  the pinned sha and takes its scripts, actionlint, govulncheck and zizmor
  from there. One pin fixes all of them (from `v1.2.0` on; see the table).
- To get the sha of a tag:

  ```sh
  git ls-remote https://github.com/al-maisan/ci.git 'refs/tags/v1.2.0^{}'
  ```

| Tag | Commit | Has |
|---|---|---|
| `v2.0.1` | see [tags](https://github.com/al-maisan/ci/tags) | `actions/setup-go` v7.1.0, `golangci-lint-action` v10.0.0; the digest reads back to its last successful run; use this one |
| `v2.0.0` | `976e7dde73ebb234267bdc5bcac12c4803b7c9cf` | `digest.yml`; no Telegram jobs in `go-deps.yml` (input `heartbeat` and the secrets removed) |
| `v1.3.0` | `612caf42fe97d6c780bbd92071dcb59d98b05bfc` | Go version in the cache key; one Telegram message per failure and per Dependabot pull request |
| `v1.2.1` | `7479095fb276e75ce302e634818369c07c88562c` | `pr-opened` without actions |
| `v1.2.0` | `cd4474745f94090503c2d68a5a31d266b5140fd8` | `go-ci.yml`, `go-deps.yml` |
| `v1.1.0` | `5bf518b2da1111f9d8eb97c69b8162c50527c5c9` | `go-ci.yml`, `go-deps.yml`; do not use, see below |
| `v1.0.0` | `9c30ca4e07e5a2907f0a287617ba4294794a7c4a` | `go-deps.yml`, before the hardening; do not use |

`v1.1.0` (and `v1.0.0`) build the tools without `GOWORK=off`: a pull request
that adds a `go.work` at the caller's root can make `vuln` (and, in `v1.1.0`,
`workflows`) build and run its own code instead of the pinned tool, and so
pass falsely. In `v1.1.0` golangci-lint-action also saves its own cache on
pull requests, and a missing Telegram secret only warns.

`v1.0.0`'s `go-deps.yml` does not follow the [Security](#security) rules
below: it runs on `ubuntu-latest`, has no timeouts, gives the token
`contents: read`, sets no `permissions:` per job and leaves the setup-go cache
on.

## Security

Rules for all workflows (as of `v2.0.1`):

- **No token permissions.** `permissions: {}` on the workflow and on every
  job. The examples set it in the caller too.
- **Actions pinned by commit**, with the version in a comment. Dependabot
  bumps them (`.github/dependabot.yml`).
- **Pinned runner image** (`ubuntu-26.04`), not `ubuntu-latest`.
- **A timeout on every job.**
- **Credentials never left in the checkout** (`persist-credentials: false`).
- **Pinned tools.** actionlint and govulncheck by this repo's `go.sum`, zizmor
  by hash (`pip --require-hashes`). The two Go tools are built with
  `GOWORK=off`, so a `go.work` in the caller's root cannot swap in other code.
- **Not pinned by hash.** golangci-lint: the caller gives a version and the
  action downloads it. The `distro-go` images are tags (`ubuntu:26.04`), not
  digests, and their Go comes from the distro's package repos.
- **No cache planting.** The Go cache is saved only by a push to the default
  branch, so a pull request cannot plant build results for main.
  golangci-lint-action's own cache is off (`skip-cache: true`). `go-deps.yml`
  uses no Go cache. The key is `go-<os>-<go version>-<hash of all
  go.mod/go.sum>`, so a Go bump starts a new cache; a repo's own job may
  restore the same key read-only (dws `dbtest`).
- **Secrets stay away from the caller's code.** `go-ci.yml` and `go-deps.yml`
  take no secrets. Only the sending step of `digest.yml` gets the Telegram
  secrets; it runs in this repo, on schedule or by hand, from `main`.
- **The Telegram token never reaches a command line or the log.**
  `scripts/telegram-send.sh` passes it to curl on stdin, and refuses a token
  or chat id of the wrong format.

`test` and `distro-go` run the caller's own code (`make`, `go build`), as any
CI does; they get no secrets and a token without permissions.

## Process

1. Dependabot opens a PR: security fixes at once, other updates every Monday
   (one grouped PR; majors alone). Listed in the next daily digest; GitHub
   Mobile push at once (the PR is assigned).
2. CI runs (`test`, `deps / vuln`, `deps / distro-go (...)`). Read the diff
   and the changelog, then `gh pr merge <n> -R al-maisan/<repo> --squash`.
   GitHub signs the squash commit, so no YubiKey touch.
3. A failing scheduled check (every 6 hours) shows in the daily digest until
   it is fixed:
   - `vuln`: bump the module (or Go) that has the fix.
   - `go-patch`: bump `.go-version` (anarchy: the toolchain line in go.mod) in a PR.
   - `distro-go`: see below.
4. Release, then deploy (newsagent: install on the host). `make ppa` runs on
   the Ubuntu host shb only.
5. No Monday "OK" message from a repo: its schedule may be off (GitHub turns
   it off after 60 days without activity); re-enable it under Actions.

When `distro-go` fails on a bump (go.mod needs a newer Go than a distro has):

1. Not a security fix: hold the dep (`@dependabot ignore this minor version`).
2. Security fix, `vuln` shows the code does not call it: hold it the same way
   and say so in the PR.
3. Security fix the code calls: take it and skip the PPA for that release
   until Ubuntu ships the newer Go (say so in the release notes).

Response times:

| Level | What | Merged | Released / deployed |
|---|---|---|---|
| P1 | `vuln` fails, or a critical/high Dependabot alert | 24 h | 48 h |
| P2 | new Go patch release | 3 days | 7 days (P1 if `vuln` shows the code calls the fix) |
| P3 | vuln the code does not call; medium/low alert | 7 days | next release |
| P4 | weekly version and action bumps | 14 days | next release |
| P5 | major version bumps | 30 days, or ignore with a reason | - |

## Develop

```sh
make ci
```

`make ci` needs Go (1.26 or newer) and `shellcheck`. It runs `gofmt`,
`go vet`, `shellcheck`, actionlint, the Go tests and the script tests
(`scripts/*_test.sh`).

CI runs `go-ci.yml` and `go-deps.yml` on this repo itself, so a change is
tried before callers pin it. After a change is merged, bump the pinned sha in
the callers' `ci.yml` and `deps.yml`.

The `go` line of this repo's go.mod is a floor for every caller: govulncheck
is built with the Go in the caller's `go-version-file` and `GOTOOLCHAIN=local`
(setup-go sets it), so that Go must not be older than the `go` line.
(actionlint is built with this repo's own `.go-version`.) Keep the `go` line
at or below the lowest `.go-version` of the callers (1.26.x); this repo's own
`.go-version` is that lowest one, so CI here fails first when a tool bump
needs a newer Go.

## Licence

[GPL-3.0](LICENSE)
