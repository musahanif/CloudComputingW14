#!/usr/bin/env bash
# Data persistence: data survives container restart AND full stack teardown/recreate.
# Run ON the EC2 host from the project folder:  ./scripts/test-persistence.sh
source "$(dirname "$0")/_common.sh"
start_log "02-data-persistence"
RUN=$(( $(date +%s) % 100000 ))

section "1. Create a ticket"
call POST /tickets "{\"event_name\":\"Persistence Test Match\",\"sport\":\"Football\",\"venue\":\"Rajamangala Stadium\",\"event_date\":\"2027-04-01T19:00:00+07:00\",\"section\":\"P$RUN\",\"seat_row\":\"1\",\"seat_number\":1,\"price\":500}"
expect 201 "Ticket created"
ID="$(field "['id']")"; echo "$ID" > "$PROJECT_DIR/evidence/.persistence_ticket_id"; echo "    -> ticket id = $ID"

section "2. Restart the API container (docker compose restart api)"
compose restart api; wait_healthy 90
call GET "/tickets/$ID" "" none; expect 200 "Ticket still there after API restart"

section "3. Restart the DATABASE container (docker compose restart db)"
compose restart db; sleep 3; wait_healthy 90
call GET "/tickets/$ID" "" none; expect 200 "Ticket still there after DB restart"

section "4. Tear down and recreate the whole stack (docker compose down; up -d)"
echo "    containers are DELETED here; only the named volume 'pgdata' remains"
compose down
compose ps
compose up -d --no-build; wait_healthy 120
compose ps
call GET "/tickets/$ID" "" none; expect 200 "Ticket still there after containers were recreated"

section "5. Where the data lives"
docker volume inspect sports-ticketing_pgdata --format 'volume={{.Name}} mountpoint={{.Mountpoint}} (on the EC2 EBS root volume)'
set -a; source "$PROJECT_DIR/.env"; set +a
docker exec ticketing-db psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -c \
  "SELECT id, event_name, section, seat_row, seat_number, status FROM tickets WHERE id = $ID;"

echo; echo "Optional step 6 (EC2 reboot): run 'sudo reboot', reconnect, then:"
echo "    ./scripts/verify-ticket.sh $ID"
summary
