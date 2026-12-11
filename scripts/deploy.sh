#!/usr/bin/env bash
# Deploy/redeploy the stack on the EC2 host: create .env (random secrets) if needed,
# pull the API image from ECR, start both containers, wait until healthy.
set -euo pipefail
cd "$(dirname "$0")/.."
REGION="${AWS_REGION:-us-east-1}"

if [[ ! -f .env ]] || ! grep -q '^POSTGRES_PASSWORD=' .env || grep -q 'change-me' .env; then
  echo "==> Creating .env with random secrets"
  existing_image="$(grep '^API_IMAGE=' .env 2>/dev/null | cut -d= -f2- || true)"
  cp .env.example .env
  sed -i "s|^POSTGRES_PASSWORD=.*|POSTGRES_PASSWORD=$(openssl rand -hex 16)|" .env
  sed -i "s|^API_KEY=.*|API_KEY=$(openssl rand -hex 24)|" .env
  [[ -n "$existing_image" ]] && sed -i "s|^API_IMAGE=.*|API_IMAGE=$existing_image|" .env
  chmod 600 .env
fi
set -a; source .env; set +a

if [[ "$API_IMAGE" == *.dkr.ecr.* ]]; then
  echo "==> Pulling $API_IMAGE from ECR"
  aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "${API_IMAGE%%/*}"
  docker compose pull
  docker compose up -d --no-build
else
  echo "==> API_IMAGE is not an ECR image - building locally"
  docker build -t "$API_IMAGE" . && docker compose up -d --no-build
fi

echo "==> Waiting for the API to become healthy"
for i in $(seq 1 60); do
  if [[ "$(curl -s -o /dev/null -w '%{http_code}' http://localhost/health)" == "200" ]]; then break; fi
  sleep 2
done
docker compose ps
curl -s http://localhost/health; echo

TOKEN="$(curl -s -m 2 -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' || true)"
PUBLIC_IP="$(curl -s -m 2 -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/public-ipv4 || true)"
echo
echo "==> Deployed. Open:  http://${PUBLIC_IP:-<EC2-public-IP>}/docs"
echo "    Your API key is in .env (API_KEY=...). Do not commit or screenshot it."
