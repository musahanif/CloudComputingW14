#!/usr/bin/env bash
# Shared helpers for the test scripts. Source it; don't run it.
set -uo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Load API_KEY etc. from .env when running on the EC2 host
if [[ -f "$PROJECT_DIR/.env" && -z "${API_KEY:-}" ]]; then
  set -a; source "$PROJECT_DIR/.env"; set +a
fi
BASE_URL="${BASE_URL:-http://localhost}"
API_KEY="${API_KEY:-}"
PASS=0; FAIL=0; LAST_STATUS=""; LAST_BODY=""
_BODY_FILE="$(mktemp)"

start_log() {   # start_log <name> : everything printed is also saved to evidence/<name>-<time>.log
  mkdir -p "$PROJECT_DIR/evidence"
  LOG_FILE="$PROJECT_DIR/evidence/$1-$(date +%Y%m%d-%H%M%S).log"
  exec > >(tee "$LOG_FILE") 2>&1
  echo "=================================================================="
  echo " $1"
  echo " Date     : $(date '+%Y-%m-%d %H:%M:%S %Z')"
  echo " Target   : $BASE_URL"
  echo " Run from : $(hostname)"
  echo "=================================================================="
}

pretty() { if command -v jq >/dev/null 2>&1; then jq . 2>/dev/null || cat; else python3 -m json.tool 2>/dev/null || cat; fi; }

# call METHOD PATH [JSON_BODY] [auth: key|none|wrong]
call() {
  local method="$1" path="$2" body="${3:-}" auth="${4:-key}"
  local args=(-s -m 10 -o "$_BODY_FILE" -w '%{http_code}' -X "$method" "$BASE_URL$path" -H 'Content-Type: application/json')
  case "$auth" in
    key)   args+=(-H "X-API-Key: $API_KEY"); label="valid API key" ;;
    wrong) args+=(-H "X-API-Key: not-the-real-key"); label="WRONG API key" ;;
    none)  label="no API key" ;;
  esac
  [[ -n "$body" ]] && args+=(--data-raw "$body")
  LAST_STATUS="$(curl "${args[@]}" 2>/dev/null)" || true
  [[ -z "$LAST_STATUS" ]] && LAST_STATUS="000"
  LAST_BODY="$(cat "$_BODY_FILE" 2>/dev/null)"; : > "$_BODY_FILE"
  echo
  echo ">>> $method $path   [$label]"
  [[ -n "$body" ]] && echo "    request: $body"
  echo "<<< HTTP $LAST_STATUS"
  [[ -n "$LAST_BODY" ]] && echo "$LAST_BODY" | pretty | sed 's/^/    /'
}

expect() {  # expect <status> <description>
  if [[ "$LAST_STATUS" == "$1" ]]; then PASS=$((PASS+1)); echo "    [PASS] $2"
  else FAIL=$((FAIL+1)); echo "    [FAIL] $2 (expected HTTP $1, got $LAST_STATUS)"; fi
}

check() {   # check <description> <command...> : PASS if the command succeeds
  local desc="$1"; shift
  if "$@"; then PASS=$((PASS+1)); echo "    [PASS] $desc"; else FAIL=$((FAIL+1)); echo "    [FAIL] $desc"; fi
}

field() { python3 -c "import sys,json; print(json.load(sys.stdin)$1)" <<< "$LAST_BODY" 2>/dev/null; }

wait_healthy() {  # wait until /health returns 200 (max $1 seconds, default 120)
  local max="${1:-120}" t0=$SECONDS
  echo "    waiting for $BASE_URL/health to return 200 ..."
  until [[ "$(curl -s -m 3 -o /dev/null -w '%{http_code}' "$BASE_URL/health")" == "200" ]]; do
    (( SECONDS - t0 > max )) && { echo "    gave up after ${max}s"; return 1; }
    sleep 1
  done
  echo "    healthy again after $((SECONDS - t0))s"
}

section() { echo; echo "------------------------------------------------------------------"; echo "## $*"; echo "------------------------------------------------------------------"; }

summary() {
  echo; echo "=================================================================="
  echo " RESULT: $PASS passed, $FAIL failed"
  [[ -n "${LOG_FILE:-}" ]] && echo " Evidence saved to: ${LOG_FILE#$PROJECT_DIR/}"
  echo "=================================================================="
  rm -f "$_BODY_FILE"
  [[ $FAIL -eq 0 ]]
}

compose() { (cd "$PROJECT_DIR" && docker compose "$@"); }
