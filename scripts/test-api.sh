#!/usr/bin/env bash
# Functional test of every endpoint (CRUD + purchase). Run from the EC2 host or your laptop:
#   BASE_URL=http://<EC2-public-IP> API_KEY=<key> ./scripts/test-api.sh
source "$(dirname "$0")/_common.sh"
start_log "01-api-functional"
RUN=$(( $(date +%s) % 100000 ))
TICKET="{\"event_name\":\"Bangkok United vs Buriram United\",\"sport\":\"Football\",\"venue\":\"Thammasat Stadium\",\"event_date\":\"2027-01-17T19:00:00+07:00\",\"section\":\"T$RUN\",\"seat_row\":\"12\",\"seat_number\":7,\"price\":850}"

section "Service health"
call GET /health "" none;            expect 200 "API is up and connected to PostgreSQL"
call GET / "" none;                  expect 200 "Root endpoint responds"

section "CREATE  POST /tickets"
call POST /tickets "$TICKET";     expect 201 "Ticket created"
ID="$(field "['id']")"; echo "    -> new ticket id = $ID"

section "READ  GET /tickets/{id} and GET /tickets"
call GET "/tickets/$ID" "" none;  expect 200 "Read single ticket"
call GET "/tickets?sport=football&limit=5" "" none;  expect 200 "List with filter"

section "UPDATE  PUT /tickets/{id}"
call PUT "/tickets/$ID" '{"price": 990.50}'; expect 200 "Price updated"

section "Business rule: purchase, then double purchase"
call POST "/tickets/$ID/purchase" '{"holder_name":"Somchai Jaidee","holder_email":"somchai@example.com"}'; expect 200 "Ticket purchased (status SOLD)"
call POST "/tickets/$ID/purchase" '{"holder_name":"Another Fan","holder_email":"fan@example.com"}';       expect 409 "Second purchase of same seat rejected"
call POST /tickets "$TICKET";     expect 409 "Duplicate seat for same event rejected"

section "DELETE  DELETE /tickets/{id}"
call DELETE "/tickets/$ID";       expect 204 "Ticket deleted"
call GET "/tickets/$ID" "" none;  expect 404 "Deleted ticket no longer found"
summary
