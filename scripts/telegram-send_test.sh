#!/usr/bin/env bash
# Tests for telegram-send.sh, against a stub curl on PATH.
set -uo pipefail

dir=$(cd "$(dirname "$0")/.." && pwd)
fail=0
check() { # check <name> <want> <got>
	if [[ $2 == "$3" ]]; then echo "ok   - $1"; else echo "FAIL - $1: want '$2', got '$3'"; fail=1; fi
}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# The stub records its arguments and the config read from stdin (-K -).
mkdir "$tmp/bin"
cat >"$tmp/bin/curl" <<EOF
#!/usr/bin/env bash
printf '%s\n' "\$@" >"$tmp/args"
cat >"$tmp/config"
exit \${STUB_EXIT:-0}
EOF
chmod +x "$tmp/bin/curl"

ts() { # ts <args...>; prints the exit code and the output
	local out
	out=$(PATH=$tmp/bin:$PATH TELEGRAM_API=https://api.example "$dir/scripts/telegram-send.sh" "$@" 2>&1)
	echo "$? $out"
}

export TELEGRAM_BOT_TOKEN=123:abc_DEF-9 TELEGRAM_CHAT_ID=-1001
check "sent" "0 telegram-send: sent" "$(ts 'hi there')"
check "url via stdin" 'url = "https://api.example/bot123:abc_DEF-9/sendMessage"' "$(<"$tmp/config")"
check "config from stdin (-K -)" "-K -" "$(grep -x -A1 -- '-K' "$tmp/args" | paste -sd' ')"
check "token not in args" "no" "$(grep -q 'abc_DEF' "$tmp/args" && echo yes || echo no)"
check "text in args" "text=hi there" "$(grep '^text=' "$tmp/args")"
check "chat in args" "chat_id=-1001" "$(grep '^chat_id=' "$tmp/args")"
check "no text" "1 telegram-send: usage: telegram-send.sh <text>" "$(ts)"
ts 'Grüße – ✓' >/dev/null
check "UTF-8 text unchanged" "text=Grüße – ✓" "$(grep '^text=' "$tmp/args")"
check "curl fails" "1 telegram-send: sending failed" "$(STUB_EXIT=22 ts hi)"
check "bad token" "1 telegram-send: TELEGRAM_BOT_TOKEN has the wrong format" "$(TELEGRAM_BOT_TOKEN='x y' ts hi)"
check "bad chat" "1 telegram-send: TELEGRAM_CHAT_ID is not a numeric chat id" "$(TELEGRAM_CHAT_ID='@me' ts hi)"
rm -f "$tmp/args"
check "no token: fails" "1 telegram-send: TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID not set (Actions and Dependabot secrets), no message sent" "$(TELEGRAM_BOT_TOKEN='' ts hi)"
check "no chat: fails" "1 telegram-send: TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID not set (Actions and Dependabot secrets), no message sent" "$(TELEGRAM_CHAT_ID='' ts hi)"
check "no secrets: curl not run" "no" "$([[ -e $tmp/args ]] && echo yes || echo no)"
exit $fail
