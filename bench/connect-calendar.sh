#!/usr/bin/env bash
# Signs in as the owner (magic link from Mailpit) and connects the build's
# calendar through the fake OAuth (bench:T6, root V5): /admin/calendar/connect
# → fake authorize on 3110 → /oauth/callback, then checks
# `#calendar-status[data-connected="true"]`. bench/run.sh calls it once the
# server is up, so every bench run measures the real free/busy HTTP call.
# The steps are bench/connect_calendar.js; the fake Google must already
# serve (bench/fake-google.sh start 50 for bench runs, root V13).
#
# usage: bench/connect-calendar.sh rails|phoenix|go|go-fiber
#
# Exit 0 when connected, k6's status (non-zero) when a step failed, 2 on usage.
set -euo pipefail

usage() {
  echo 'usage: bench/connect-calendar.sh rails|phoenix|go|go-fiber' >&2
  exit 2
}

[ "$#" -eq 1 ] || usage
case "$1" in
rails) port=3101 ;;
phoenix) port=3102 ;;
go) port=3103 ;;
go-fiber) port=3104 ;;
*) usage ;;
esac

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
exec k6 run --quiet \
  -e "TARGET=http://localhost:$port" \
  -e "MAILPIT=${MAILPIT:-http://localhost:8025}" \
  -e "OWNER_EMAIL=${CALENDEX_OWNER_EMAIL:-owner@example.com}" \
  "$here/connect_calendar.js"
