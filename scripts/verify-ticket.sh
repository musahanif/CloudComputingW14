#!/usr/bin/env bash
# After an EC2 reboot: prove the stack came back by itself and data survived.
#   ./scripts/verify-ticket.sh [ticket-id]
source "$(dirname "$0")/_common.sh"
start_log "04-after-ec2-reboot"
ID="${1:-$(cat "$PROJECT_DIR/evidence/.persistence_ticket_id" 2>/dev/null)}"
section "Host uptime (proves a reboot happened)"
uptime -s | sed 's/^/    booted at: /'
section "Containers restarted automatically (restart: unless-stopped + docker enabled at boot)"
docker ps --format 'table {{.Names}}\t{{.Status}}\t{{.Ports}}'
wait_healthy 120
call GET /health "" none; expect 200 "API healthy after reboot"
call GET "/tickets/$ID" "" none; expect 200 "Ticket $ID still exists after EC2 reboot"
summary
