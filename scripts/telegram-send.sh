#!/usr/bin/env bash
# Sends one Telegram message: telegram-send.sh <text>
# Reads TELEGRAM_BOT_TOKEN and TELEGRAM_CHAT_ID from the environment; without
# them it fails, so a missing secret shows as a failed job instead of a silent
# alert. The token never reaches the command line or the log.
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
[[ -n $token && -n $chat ]] || die "TELEGRAM_BOT_TOKEN or TELEGRAM_CHAT_ID not set (Actions and Dependabot secrets), no message sent"
[[ $token =~ ^[0-9]+:[A-Za-z0-9_-]+$ ]] || die "TELEGRAM_BOT_TOKEN has the wrong format"
[[ $chat =~ ^-?[0-9]+$ ]] || die "TELEGRAM_CHAT_ID is not a numeric chat id"
# Not cut: under the C locale a cut counts bytes and could split a UTF-8
# character. The texts are short; one over Telegram's 4096 characters fails
# the job (sending failed).

api=${TELEGRAM_API:-https://api.telegram.org}
printf 'url = "%s/bot%s/sendMessage"\n' "$api" "$token" |
	curl -fsS --max-time 20 --retry 2 -o /dev/null -K - \
		--data-urlencode "chat_id=$chat" --data-urlencode "text=$text" \
		--data-urlencode "disable_web_page_preview=true" ||
	die "sending failed"
echo "telegram-send: sent"
