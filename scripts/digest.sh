#!/usr/bin/env bash
# Prints the daily digest of the repos in digest-repos.txt (or DIGEST_REPOS,
# space-separated owner/name): Dependabot pull requests opened and workflow
# runs on the default branch that failed in the 24 hours before now. Prints
# nothing when there is nothing to report, except a short "all quiet" on
# Mondays, so a digest that stopped working shows within a week.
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
since=$(date -u -d "@$((now - 86400))" +%Y-%m-%dT%H:%M:%SZ)

lines=()
for repo in $repos; do
	[[ $repo =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "bad repo name: $repo"
	branch=$(gh api "repos/$repo" | jq -er .default_branch) || die "$repo: cannot read the repo"
	prs=$(gh api -X GET search/issues -f q="repo:$repo is:pr author:app/dependabot created:>=$since" -f per_page="$max_prs" |
		jq -r --argjson max "$max_prs" '
			(.items[] | "  🔄 \(.title) \(.html_url)"),
			(if .total_count > $max then "  … \(.total_count - $max) more" else empty end)') ||
		die "$repo: cannot search pull requests"
	runs=$(gh api -X GET "repos/$repo/actions/runs" -f branch="$branch" -f created=">=$since" -f per_page=100 |
		jq -r '
			[.workflow_runs[] | select(.event != "pull_request" and
				(.conclusion | IN("failure", "cancelled", "timed_out", "startup_failure")))] |
			# Dependabot names each update run after its dependencies.
			map(.name = if .event == "dynamic" and (.name | test(" in /")) then "Dependabot updates" else .name end) |
			group_by(.name)[] | max_by(.created_at) as $last |
			"  ❌ \($last.name): \(length) failed, last \($last.html_url)"') ||
		die "$repo: cannot read workflow runs"
	if [[ -n $prs || -n $runs ]]; then
		lines+=("" "$repo")
		[[ -z $runs ]] || mapfile -t -O "${#lines[@]}" lines <<<"$runs"
		[[ -z $prs ]] || mapfile -t -O "${#lines[@]}" lines <<<"$prs"
	fi
done

if ((${#lines[@]} == 0)); then
	[[ $(date -u -d "@$now" +%u) != 1 ]] || echo "📋 Daily digest: all quiet (weekly sign of life)"
	exit 0
fi
out="📋 Daily digest (last 24h)"
for line in "${lines[@]}"; do
	if (($(bytes "$out") + $(bytes "$line") + 40 > max_bytes)); then
		out+=$'\n'"… cut, more on GitHub"
		break
	fi
	out+=$'\n'$line
done
printf '%s\n' "$out"
