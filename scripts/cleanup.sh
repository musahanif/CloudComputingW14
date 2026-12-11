#!/usr/bin/env bash
# Remove everything this project created. Run on the EC2 host AFTER your evidence + video are done.
#   ./scripts/cleanup.sh --yes
set -euo pipefail
cd "$(dirname "$0")/.."
[[ "${1:-}" == "--yes" ]] || { echo "This DELETES the containers, the database volume and the ECR repository. Re-run with --yes"; exit 1; }
REGION="${AWS_REGION:-us-east-1}"; REPO="${ECR_REPO:-sports-ticketing-api}"

echo "==> Stopping containers and deleting the data volume"
docker compose down -v --rmi all || true
echo "==> Deleting ECR repository $REPO (and all its images)"
aws ecr delete-repository --repository-name "$REPO" --region "$REGION" --force >/dev/null && echo "    deleted" || echo "    (already gone)"
cat <<'MSG'

Finish in the AWS Console (EC2):
  1. Instances  -> select ticketing-server -> Instance state -> Terminate
  2. Security Groups -> delete "ticketing-sg" (after the instance is terminated)
  3. Elastic IPs -> release it, if you allocated one
  4. Key Pairs -> delete "ticketing-key" if you created one
Then End Lab in Learner Lab.
MSG
