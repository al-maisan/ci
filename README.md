# ci

Shared GitHub Actions workflow that keeps the Go repos of al-maisan patched
(gmt-mail, node-tracker, newsagent).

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
permissions:
  contents: read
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

Without the secrets the checks still run; `notify` and `pr-opened` only warn.

## Develop

```sh
for t in scripts/*_test.sh; do $t || exit 1; done; shellcheck scripts/*.sh; go tool actionlint
```

CI also runs `go-deps.yml` on this repo itself (job `self`). After a change is
merged, bump the pinned sha in the callers' `deps.yml`.
