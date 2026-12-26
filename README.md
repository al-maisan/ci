# ci

Shared GitHub Actions workflow that keeps the Go repos of al-maisan patched
(gmt-mail, node-tracker, newsagent).

Two reusable workflows: `go-ci.yml` (build and test) and `go-deps.yml`
(dependency checks).

`.github/workflows/go-ci.yml`:

- `test`: the Go in `.go-version`, `go mod verify`, `go mod tidy -diff`,
  golangci-lint when `golangci-lint: <version>` is given, then `make ci`. Each
  repo's `ci` target holds its own checks (tests with `-race`), so `make ci`
  locally runs what CI runs.
- `workflows`: actionlint and zizmor (pinned by hash in
  `requirements/zizmor.txt`) on the repo's `.github`.

Inputs: `go-version-file`, `golangci-lint`, `fetch-depth` (0 for tags),
`target`.

Rules for both workflows: pinned runner image (`ubuntu-26.04`), a token
without permissions, actions pinned by commit, a timeout on every job,
credentials never left in the checkout. The Go cache is saved only by a push
to the default branch, so a pull request cannot plant build results for main.
Secrets reach only the two Telegram jobs, which run no code of the caller.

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
    uses: al-maisan/ci/.github/workflows/go-ci.yml@<commit sha> # pin a commit
    with:
      golangci-lint: v2.16.0
```

Required checks: `ci / test`, `ci / workflows`.

`.github/workflows/go-deps.yml` runs:

| Job | What fails it | When |
|---|---|---|
| `vuln` | `govulncheck` finds vulnerable code the repo calls, stdlib included (runs with the Go in `.go-version`) | always |
| `go-patch` | a newer Go patch release of the `.go-version` minor is out | not on pull requests |
| `distro-go (<image>)` | the repo does not build or vet with a distro's own Go (`GOTOOLCHAIN=local`), e.g. go.mod needs Go 1.26.10 but Ubuntu ships 1.26.8 | when `distro-images` is set |
| `notify` | sends a Telegram message when a check failed, or a weekly "OK" (`heartbeat`) | not on pull requests |
| `pr-opened` | sends a Telegram message when Dependabot opens a pull request | pull requests |

## Use

`.github/workflows/deps.yml` in the calling repo:

```yaml
name: deps
on:
  pull_request:
  schedule:
    - cron: "17 */6 * * *"
    - cron: "41 7 * * 1" # weekly heartbeat
  workflow_dispatch:
permissions: {}
jobs:
  deps:
    uses: al-maisan/ci/.github/workflows/go-deps.yml@<commit sha> # pin a commit
    with:
      distro-images: '["ubuntu:26.04", "fedora:44", "fedora:45"]'
      heartbeat: ${{ github.event.schedule == '41 7 * * 1' }}
    secrets:
      TELEGRAM_BOT_TOKEN: ${{ secrets.TELEGRAM_BOT_TOKEN }}
      TELEGRAM_CHAT_ID: ${{ secrets.TELEGRAM_CHAT_ID }}
```

The repo needs a `.go-version` file (`MAJOR.MINOR.PATCH`, the Go that releases
are built with), or `go-version-file: go.mod` when go.mod has a `toolchain` line. `distro-images` must list the real packaging targets; `[]`
skips `distro-go`.

Secrets, typed at the prompt (never on the command line). Dependabot runs only
see Dependabot secrets, so set both kinds:

```sh
for app in actions dependabot; do for s in TELEGRAM_BOT_TOKEN TELEGRAM_CHAT_ID; do gh secret set $s --app $app -R al-maisan/<repo>; done; done
```

Without the secrets the checks still run, but `notify` and `pr-opened` fail, so
a missing secret cannot hide an alert.

## Process

1. Dependabot opens a PR: security fixes at once, other updates every Monday
   (one grouped PR; majors alone). Telegram message + GitHub Mobile push
   (the PR is assigned).
2. CI runs (`test`, `deps / vuln`, `deps / distro-go (...)`). Read the diff
   and the changelog, then `gh pr merge <n> -R al-maisan/<repo> --squash`.
   GitHub signs the squash commit, so no YubiKey touch.
3. A failing scheduled check sends a Telegram message every 6 hours until it
   is fixed:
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

CI runs `go-ci.yml` and `go-deps.yml` on this repo itself.

The `go` line of this repo's go.mod is a floor for every caller: the tools
(govulncheck, actionlint) are built with the caller's `.go-version` Go and
`GOTOOLCHAIN=local`. Keep it at or below the lowest `.go-version` of the
callers (1.26.x); this repo's own `.go-version` is that lowest one, so CI here
fails first when a tool bump needs a newer Go. After a change is
merged, bump the pinned sha in the callers' `deps.yml`.
