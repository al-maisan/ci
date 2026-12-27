#!/usr/bin/env bash
# Tests for digest.sh, against a stub gh on PATH that serves JSON files.
set -uo pipefail

dir=$(cd "$(dirname "$0")/.." && pwd)
fail=0
check() { # check <name> <want> <got>
	if [[ $2 == "$3" ]]; then echo "ok   - $1"; else printf 'FAIL - %s:\nwant:\n%s\ngot:\n%s\n' "$1" "$2" "$3"; fail=1; fi
}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# The stub logs its arguments and prints $tmp/<owner>_<name>.<repo|search|runs|sched>,
# or $tmp/digest.last for the last digest run.
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'EOF'
#!/usr/bin/env bash
a="$*"
printf '%s\n' "$a" >>"$STUB_DIR/log"
[[ ${STUB_FAIL:-} != "$a" ]] || exit 1
case "$a" in
"api -X GET search/issues "*repo:*) r=${a#*repo:} r=${r%% *} kind=search ;;
"api -X GET repos/al-maisan/ci/actions/workflows/digest.yml/runs -f branch=main -f status=success -f per_page=1") r=digest kind=last ;;
"api -X GET repos/"*"/actions/runs -f event=schedule "*) r=${a#*repos/} r=${r%%/actions*} kind=sched ;;
"api --paginate -X GET repos/"*"/actions/runs "*) r=${a#*repos/} r=${r%%/actions*} kind=runs ;;
"api repos/"*) r=${a#api repos/} kind=repo ;;
*) echo "stub gh: unexpected $a" >&2; exit 2 ;;
esac
cat "$STUB_DIR/${r/\//_}.$kind" 2>/dev/null
EOF
chmod +x "$tmp/bin/gh"
export STUB_DIR=$tmp
no_digest='{"workflow_runs":[]}'
echo "$no_digest" >"$tmp/digest.last"

dg() { # dg <now>; prints the exit code and the output
	local out
	out=$(PATH=$tmp/bin:$PATH DIGEST_NOW=$1 "$dir/scripts/digest.sh" 2>&1)
	echo "$? $out"
}
quiet() { # quiet <repo>: no pull requests, no runs
	echo '{"default_branch":"main"}' >"$tmp/${1/\//_}.repo"
	echo '{"total_count":0,"items":[]}' >"$tmp/${1/\//_}.search"
	echo '{"workflow_runs":[]}' >"$tmp/${1/\//_}.runs"
	echo '{"total_count":4}' >"$tmp/${1/\//_}.sched"
}

export DIGEST_REPOS="o/a o/b"
tue=1767052800 # 2025-12-30T00:00:00Z, a Tuesday
mon=1766966400 # 2025-12-29T00:00:00Z, a Monday
quiet o/a
quiet o/b
check "nothing to report: no output" "0 " "$(dg $tue)"
check "nothing on a Monday: sign of life" "0 📋 Daily digest: all quiet (weekly sign of life)" "$(dg $mon)"
check "no digest run yet: open PRs of the last 26h, newest first" "1" "$(grep -c 'search/issues -f q=repo:o/a is:pr is:open author:app/dependabot created:>=2025-12-28T22:00:00Z -f sort=created -f order=desc' "$tmp/log")"
check "scheduled runs of the last 48h" "1" "$(grep -c 'repos/o/b/actions/runs -f event=schedule -f created=>=2025-12-28T00:00:00Z -f per_page=1' "$tmp/log")"
check "all pages of default branch runs" "1" "$(grep -c 'api --paginate -X GET repos/o/b/actions/runs -f branch=main -f created=>=2025-12-28T22:00:00Z' "$tmp/log")"

cat >"$tmp/o_b.search" <<'EOF'
{"total_count":12,"items":[{"title":"bump x","html_url":"https://g/o/b/pull/7"},{"title":"bump ü ✓","html_url":"https://g/o/b/pull/8"}]}
EOF
# Two pages, as gh --paginate prints them.
cat >"$tmp/o_b.runs" <<'EOF'
{"workflow_runs":[
{"name":"deps","path":".github/workflows/deps.yml","event":"schedule","conclusion":"failure","created_at":"2025-12-29T06:17:00Z","html_url":"https://g/r/1"},
{"name":"deps","path":".github/workflows/deps.yml","event":"schedule","conclusion":"success","created_at":"2025-12-29T18:17:00Z","html_url":"https://g/r/3"},
{"name":"ci","path":".github/workflows/ci.yml","event":"push","conclusion":"cancelled","created_at":"2025-12-29T09:00:00Z","html_url":"https://g/r/4"},
{"name":"ci","path":".github/workflows/ci.yml","event":"pull_request","conclusion":"failure","created_at":"2025-12-29T09:00:00Z","html_url":"https://g/r/5"},
{"name":"ci","path":".github/workflows/ci.yml","event":"push","conclusion":null,"created_at":"2025-12-29T23:00:00Z","html_url":"https://g/r/6"}
]}
{"workflow_runs":[
{"name":"deps","path":".github/workflows/deps.yml","event":"schedule","conclusion":"failure","created_at":"2025-12-29T12:17:00Z","html_url":"https://g/r/2"},
{"name":"npm_and_yarn in /dws for qs - Update #1","path":"dynamic/dependabot/dependabot-updates","event":"dynamic","conclusion":"failure","created_at":"2025-12-29T01:00:00Z","html_url":"https://g/r/7"},
{"name":"go_modules in /. - Update #2","path":"dynamic/dependabot/dependabot-updates","event":"dynamic","conclusion":"failure","created_at":"2025-12-29T02:00:00Z","html_url":"https://g/r/8"},
{"name":"Graph Update in /. - Update #3","path":"dynamic/dependabot/update-graph","event":"dynamic","conclusion":"failure","created_at":"2025-12-29T02:30:00Z","html_url":"https://g/r/10"},
{"name":"Analyze (go)","path":"dynamic/github-code-scanning/codeql","event":"dynamic","conclusion":"timed_out","created_at":"2025-12-29T03:00:00Z","html_url":"https://g/r/9"},
{"name":"CodeQL","path":"dynamic/github-code-scanning/codeql","event":"dynamic","conclusion":"failure","created_at":"2025-12-29T02:00:00Z","html_url":"https://g/r/11"},
{"name":"x","path":"dynamic/other/thing","event":"dynamic","conclusion":"startup_failure","created_at":"2025-12-29T04:00:00Z","html_url":"https://g/r/12"}
]}
EOF
check "report" "0 📋 Daily digest since Dec 28 22:00 UTC

o/b
  ❌ ci: 1 failed, last https://g/r/4
  ❌ deps: 2 failed, last https://g/r/2
  ❌ Dependabot updates: 2 failed, last https://g/r/8
  ❌ Dependabot graph update: 1 failed, last https://g/r/10
  ❌ CodeQL: 2 failed, last https://g/r/9
  ❌ dynamic/other/thing: 1 failed, last https://g/r/12
  🔄 bump x https://g/o/b/pull/7
  🔄 bump ü ✓ https://g/o/b/pull/8
  … 2 more" "$(dg $tue)"

quiet o/b
jq -n '{total_count: 200, items: [range(10) | {title: ("bump " + ("é" * 400)), html_url: "https://g/p"}]}' >"$tmp/o_a.search"
out=$(PATH=$tmp/bin:$PATH DIGEST_NOW=$tue "$dir/scripts/digest.sh")
check "long digest: under Telegram's limit" "yes" "$( (($(LC_ALL=C; printf '%s' "$out" | wc -c) <= 3800)) && echo yes || echo no)"
check "long digest: marked as cut" "… cut, more on GitHub" "$(tail -n1 <<<"$out")"
check "long digest: whole lines only" "0" "$(grep -cv -e '^$' -e '^📋' -e '^o/a$' -e "^  🔄 bump é* https://g/p$" -e '^… cut' <<<"$out")"

quiet o/a
echo '{"total_count":0}' >"$tmp/o_a.sched"
check "no scheduled run: warning" "0 📋 Daily digest since Dec 27 22:00 UTC

o/a
  ⚠️ no scheduled run in 48h: schedule off? Actions tab, \"Enable workflow\"" "$(dg $mon)"
check "scheduled runs unreadable: digest fails" "1 digest: o/a: cannot read scheduled runs" "$(STUB_FAIL='api -X GET repos/o/a/actions/runs -f event=schedule -f created=>=2025-12-28T00:00:00Z -f per_page=1' dg $tue)"
quiet o/a
check "gh fails: digest fails" "1 digest: o/a: cannot read workflow runs" "$(STUB_FAIL='api --paginate -X GET repos/o/a/actions/runs -f branch=main -f created=>=2025-12-28T22:00:00Z -f per_page=100' dg $tue)"
check "bad repo name" "1 digest: bad repo name: o/a;x" "$(DIGEST_REPOS='o/a;x' dg $tue)"
check "bad DIGEST_NOW" "1 digest: DIGEST_NOW is not epoch seconds" "$(dg 12x)"
last() { # last <time>: the last successful digest run started then
	printf '{"workflow_runs":[{"run_started_at":"%s"}]}\n' "$1" >"$tmp/digest.last"
	: >"$tmp/log"
}
echo '{"total_count":1,"items":[{"title":"bump x","html_url":"https://g/p"}]}' >"$tmp/o_a.search"
last 2025-12-28T20:00:00Z # 28h before $tue: the schedule started late
check "late digest: since the last run minus 2h" "0 📋 Daily digest since Dec 28 18:00 UTC

o/a
  🔄 bump x https://g/p" "$(dg $tue)"
check "late digest: runs since then" "1" "$(grep -c 'repos/o/a/actions/runs -f branch=main -f created=>=2025-12-28T18:00:00Z' "$tmp/log")"
check "late digest: schedule check still 48h" "1" "$(grep -c 'repos/o/a/actions/runs -f event=schedule -f created=>=2025-12-28T00:00:00Z' "$tmp/log")"
last 2025-12-29T21:00:00Z # 3h before $tue: a manual run
dg $tue >/dev/null
check "recent digest: still the last 26h" "1" "$(grep -c 'repo:o/a .*created:>=2025-12-28T22:00:00Z' "$tmp/log")"
last 2025-12-10T00:00:00Z
dg $tue >/dev/null
check "old digest: at most 7 days" "1" "$(grep -c 'repo:o/a .*created:>=2025-12-23T00:00:00Z' "$tmp/log")"
last '2025-12-29 21:00'
check "bad last run time" "1 digest: bad last digest run time: 2025-12-29 21:00" "$(dg $tue)"
check "last run unreadable: digest fails" "1 digest: cannot read the last digest run" "$(STUB_FAIL='api -X GET repos/al-maisan/ci/actions/workflows/digest.yml/runs -f branch=main -f status=success -f per_page=1' dg $tue)"
echo "$no_digest" >"$tmp/digest.last"
unset DIGEST_REPOS
first=$(grep -v -m1 '^#' "$dir/digest-repos.txt")
check "default list: digest-repos.txt" "1 digest: $first: cannot read the repo" "$(dg $tue)"
exit $fail
