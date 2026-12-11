#!/usr/bin/env bash
# Security tests. Run from your LAPTOP for the network checks to be meaningful:
#   BASE_URL=http://<EC2-public-IP> API_KEY=<key> ./scripts/test-security.sh
# (On the EC2 host it also checks container/user/secret settings.)
source "$(dirname "$0")/_common.sh"
start_log "03-security"
HOST="$(echo "$BASE_URL" | sed -E 's#^https?://##; s#[:/].*$##')"
RUN=$(( $(date +%s) % 100000 ))
GOOD="{\"event_name\":\"Security Test Match\",\"sport\":\"Football\",\"venue\":\"Test Arena\",\"event_date\":\"2027-05-01T19:00:00+07:00\",\"section\":\"S$RUN\",\"seat_row\":\"1\",\"seat_number\":1,\"price\":100}"

section "1. Authentication on write endpoints"
call POST /tickets "$GOOD" none;  expect 401 "Create WITHOUT API key is rejected"
call POST /tickets "$GOOD" wrong; expect 401 "Create with WRONG API key is rejected"
call DELETE /tickets/1 "" none;   expect 401 "Delete WITHOUT API key is rejected"
call GET /tickets?limit=1 "" none; expect 200 "Public read still works (by design)"

section "2. Input validation"
call POST /tickets "${GOOD/\"price\":100/\"price\":-50}";                 expect 422 "Negative price rejected"
call POST /tickets "${GOOD/\"seat_number\":1/\"seat_number\":\"abc\"}";   expect 422 "Wrong type rejected"
call POST /tickets "${GOOD%\}},\"status\":\"SOLD\"}";                     expect 422 "Mass-assignment of 'status' rejected"
call POST /tickets/1/purchase '{"holder_name":"X Y","holder_email":"not-an-email"}'; expect 422 "Invalid e-mail rejected"

section "3. SQL injection attempt"
call GET "/tickets?event=x%27%20OR%20%271%27%3D%271" "" none
check "Injection string treated as plain text (0 matches, no error)" [ "$LAST_STATUS" = "200" -a "$(field "['total']")" = "0" ]
call GET "/tickets?event=%27%3B%20DROP%20TABLE%20tickets%3B--" "" none; expect 200 "DROP TABLE attempt harmless"
call GET /health "" none; expect 200 "Table still there, DB healthy"

section "4. Network exposure (Security Group + Docker networking)"
for port in 5432 8000 3306 22; do
  if timeout 3 bash -c "</dev/tcp/$HOST/$port" 2>/dev/null; then echo "    port $port: OPEN"; [[ $port == 22 ]] || FAIL=$((FAIL+1))
  else echo "    port $port: closed/filtered"; [[ $port == 22 ]] || PASS=$((PASS+1)); fi
done
echo "    (only 80 should be open to the world; 22 only from your own IP)"

if command -v docker >/dev/null 2>&1 && docker ps >/dev/null 2>&1; then
  section "5. Host-level checks (running on the EC2 instance)"
  check "API container runs as non-root (uid $(docker exec ticketing-api id -u))" [ "$(docker exec ticketing-api id -u)" != "0" ]
  check "Database port is not published on the host" [ -z "$(docker port ticketing-db 2>/dev/null)" ]
  check ".env (secrets) is not tracked by git" [ -z "$(cd "$PROJECT_DIR" && git ls-files .env 2>/dev/null)" ]
  check "No AWS access keys committed in the repo" bash -c "cd '$PROJECT_DIR' && ! git grep -qE 'AKIA[0-9A-Z]{16}|aws_secret_access_key|aws_session_token'"
  TOKEN="$(curl -s -m 2 -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60')"
  echo "    IAM role on instance: $(curl -s -m 2 -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/iam/security-credentials/) (temporary credentials, no keys on disk)"
fi
summary
