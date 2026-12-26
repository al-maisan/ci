#!/usr/bin/env bash
# Sends one Telegram message: telegram-send.sh <text>
# Reads TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID from the environment. Without
# them it warns and exits 0, so a repo without the secrets still gets its
# check results. The token never reaches the command line or the log.
# Tests: TELEGRAM_API=<base URL>.
set -euo pipefail

die() {
	echo "telegram-send: $*" >&2
	exit 1
}

text=${1:-}
[[ -n $text ]] || die "usage: telegram-send.sh <text>"
token=${TELEGRAM_BOT_TOKEN:-}
chat=${TELEGRAM_CHAT_ID:-}
if [[ -z $token || -z $chat ]]; then
	echo "::warning::telegram-send: TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID not set, no message sent"
	exit 0
fi
[[ $token =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || die "TELEGRAM_BOT_TOKEN has the wrong format"
[[ $chat =~ ^-?[0-9]+$ ]] || die "TELEGRAM_CHAT_ID is not a numeric chat id"
# Telegram's limit is 4096 characters.
text=${text:0:4096}

api=${TELEGRAM_API:-https://api.telegram.org}
printf 'url = "%s/bot%s/sendMessage"\n' "$api" "$token" |
	curl -fsS --max-time 20 --retry 2 -o /dev/null -K - \
		--data-urlencode "chat_id=$chat" --data-urlencode "text=$text" \
		--data-urlencode "disable_web_page_preview=true" ||
	die "sending failed"
echo "telegram-send: sent"
