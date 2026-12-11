#!/usr/bin/env bash
# Run every automated test on the EC2 host and collect logs in evidence/.
cd "$(dirname "$0")/.."
./scripts/test-api.sh;              echo
./scripts/test-persistence.sh;      echo
./scripts/test-security.sh;         echo
./scripts/test-failure-recovery.sh; echo
echo "All logs:"; ls -1 evidence/*.log
