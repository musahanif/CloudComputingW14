#!/usr/bin/env bash
# Failure / recovery scenarios. Run ON the EC2 host:  ./scripts/test-failure-recovery.sh
source "$(dirname "$0")/_common.sh"
start_log "05-failure-recovery"
RUN=$(( $(date +%s) % 100000 ))
call POST /tickets "{\"event_name\":\"Recovery Test Match\",\"sport\":\"Football\",\"venue\":\"Test Arena\",\"event_date\":\"2027-06-01T19:00:00+07:00\",\"section\":\"R$RUN\",\"seat_row\":\"1\",\"seat_number\":1,\"price\":300}" >/dev/null
ID="$(field "['id']")"; echo "Created reference ticket id=$ID"

section "Scenario 1: the API process crashes (SIGKILL)"
call GET /health "" none; BEFORE="$(field "['started_at']")"
echo "    restart count before: $(docker inspect -f '{{.RestartCount}}' ticketing-api)"
PID="$(docker inspect -f '{{.State.Pid}}' ticketing-api)"
echo "    \$ sudo kill -9 $PID   (simulated crash)"; T0=$SECONDS
sudo kill -9 "$PID"
sleep 1; docker ps -a --filter name=ticketing-api --format '    state now: {{.Status}}'
wait_healthy 90
echo "    recovered in ~$((SECONDS - T0))s; restart count now: $(docker inspect -f '{{.RestartCount}}' ticketing-api)"
call GET /health "" none; AFTER="$(field "['started_at']")"
check "Docker restarted the API automatically (started_at changed)" [ "$BEFORE" != "$AFTER" ]
call GET "/tickets/$ID" "" none; expect 200 "Data intact after API crash"

section "Scenario 2: the database goes down"
echo "    \$ docker stop ticketing-db"; docker stop ticketing-db >/dev/null
sleep 2
call GET /health "" none;           expect 503 "Health reports degraded (503), API itself stays up"
call GET "/tickets/$ID" "" none; expect 503 "Requests fail gracefully with 503 (no crash, no stack trace)"
echo "    \$ docker start ticketing-db"; T0=$SECONDS; docker start ticketing-db >/dev/null
wait_healthy 90; echo "    database back in ~$((SECONDS - T0))s"
call GET "/tickets/$ID" "" none; expect 200 "Service and data fully recovered after DB restart"

section "Scenario 3: whole EC2 instance reboot (manual)"
echo "    1) sudo reboot          2) SSH back in after ~1 min"
echo "    3) cd sports-ticketing-aws && ./scripts/verify-ticket.sh $ID"
echo "$ID" > "$PROJECT_DIR/evidence/.persistence_ticket_id"
section "Container logs around the failures (last 25 lines)"
docker logs --tail 25 ticketing-api 2>&1 | sed 's/^/    /'
summary
