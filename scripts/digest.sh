#!/usr/bin/env bash
# Prints the daily digest of the repos in digest-repos.txt (or DIGEST_REPOS,
# space-separated owner/name): open Dependabot pull requests opened and workflow
# runs on the default branch that failed since the last successful digest.yml
# run started, minus 2 hours (a run may still have been going then; an item
# may show twice), and at least the last 26 hours. GitHub starts schedules
# hours late at times, so a fixed window would miss items between two runs.
# A gap is capped at 7 days. Also warns when a repo had no scheduled run in
# the last 48 hours (GitHub turns off the schedules of a public repo after 60
# days without activity). Prints nothing when there is nothing to report,
# except a short "all quiet" on Mondays, so a digest that stopped working
# shows within a week.
# The repos are public; gh reads them with any token (GH_TOKEN).
# Tests: DIGEST_NOW=<epoch seconds>.
set -euo pipefail

die() {
	echo "digest: $*" >&2
	exit 1
}

# Telegram allows 4096 characters; this counts bytes (LC_ALL=C), so it stays
# under that and never cuts a line.
max_bytes=3800
# Pull requests listed per repo.
max_prs=10

bytes() {
	local LC_ALL=C
	echo "${#1}"
}

dir=$(cd "$(dirname "$0")/.." && pwd)
repos=${DIGEST_REPOS:-$(grep -v '^#' "$dir/digest-repos.txt")}
now=${DIGEST_NOW:-$(date -u +%s)}
[[ $now =~ ^[0-9]+$ ]] || die "DIGEST_NOW is not epoch seconds"
# The workflow that sends this digest.
digest_runs=repos/al-maisan/ci/actions/workflows/digest.yml/runs
iso() { date -u -d "@$1" +%Y-%m-%dT%H:%M:%SZ; }
last=$(gh api -X GET "$digest_runs" -f branch=main -f status=success -f per_page=1 | jq -r '.workflow_runs[0].run_started_at // empty') ||
	die "cannot read the last digest run"
from=$((now - 26 * 3600))
if [[ -n $last ]]; then
	[[ $last =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] || die "bad last digest run time: $last"
	last=$(date -u -d "$last" +%s)
	((last - 2 * 3600 >= from)) || from=$((last - 2 * 3600))
	((from >= now - 7 * 86400)) || from=$((now - 7 * 86400))
fi
since=$(iso "$from")
sched_from=$(iso $((now - 48 * 3600)))

lines=()
for repo in $repos; do
	[[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "bad repo name: $repo"
	branch=$(gh api "repos/$repo" | jq -er .default_branch) || die "$repo: cannot read the repo"
	prs=$(gh api -X GET search/issues -f q="repo:$repo is:pr is:open author:app/dependabot created:>=$since" -f sort=created -f order=desc -f per_page="$max_prs" |
		jq -r --argjson max "$max_prs" '
			(.items[] | "  🔄 \(.title) \(.html_url)"),
			(if .total_count > $max then "  … \(.total_count - $max) more" else empty end)') ||
		die "$repo: cannot search pull requests"
	runs=$(gh api --paginate -X GET "repos/$repo/actions/runs" -f branch="$branch" -f created=">=$since" -f per_page=100 |
		jq -rs '
			[.[].workflow_runs[] | select(.event != "pull_request" and
				(.conclusion | IN("failure", "cancelled", "timed_out", "startup_failure")))] |
			# One line per workflow file. GitHub names the runs of its own
			# workflows (Dependabot, CodeQL) after their content, so these
			# take their label from the path.
			group_by(.path)[] | max_by(.created_at) as $last |
			($last.path | if startswith("dynamic/") then
				{"dynamic/dependabot/dependabot-updates": "Dependabot updates",
				 "dynamic/dependabot/update-graph": "Dependabot graph update",
				 "dynamic/github-code-scanning/codeql": "CodeQL"}[.] // .
			else $last.name end) as $label |
			"  ❌ \($label): \(length) failed, last \($last.html_url)"') ||
		die "$repo: cannot read workflow runs"
	scheduled=$(gh api -X GET "repos/$repo/actions/runs" -f event=schedule -f created=">=$sched_from" -f per_page=1 |
		jq -er .total_count) || die "$repo: cannot read scheduled runs"
	off=""
	[[ $scheduled != 0 ]] || off="  ⚠️ no scheduled run in 48h: schedule off? Actions tab, \"Enable workflow\""
	if [[ -n $prs || -n $runs || -n $off ]]; then
		lines+=("" "$repo")
		[[ -z $off ]] || lines+=("$off")
		[[ -z $runs ]] || mapfile -t -O "${#lines[@]}" lines <<<"$runs"
		[[ -z $prs ]] || mapfile -t -O "${#lines[@]}" lines <<<"$prs"
	fi
done

if ((${#lines[@]} == 0)); then
	[[ $(date -u -d "@$now" +%u) != 1 ]] || echo "📋 Daily digest: all quiet (weekly sign of life)"
	exit 0
fi
out="📋 Daily digest since $(date -u -d "@$from" "+%b %-d %H:%M") UTC"
for line in "${lines[@]}"; do
	if (($(bytes "$out") + $(bytes "$line") + 40 > max_bytes)); then
		out+=$'\n'"… cut, more on GitHub"
		break
	fi
	out+=$'\n'$line
done
printf '%s\n' "$out"
