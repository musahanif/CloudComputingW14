#!/usr/bin/env bash
# Build the API image and push it to Amazon ECR.
# Run on the EC2 instance (it uses the LabInstanceProfile IAM role - no access keys needed).
set -euo pipefail
cd "$(dirname "$0")/.."

REGION="${AWS_REGION:-us-east-1}"
REPO="${ECR_REPO:-sports-ticketing-api}"
ACCOUNT_ID="$(aws sts get-caller-identity --query Account --output text)"
REGISTRY="$ACCOUNT_ID.dkr.ecr.$REGION.amazonaws.com"
TAG="$(git rev-parse --short HEAD 2>/dev/null || date +%Y%m%d%H%M)"
IMAGE="$REGISTRY/$REPO"

echo "==> ECR repository: $REPO ($REGION)"
if ! aws ecr describe-repositories --repository-names "$REPO" --region "$REGION" >/dev/null 2>&1; then
  aws ecr create-repository --repository-name "$REPO" --region "$REGION" \
    --image-scanning-configuration scanOnPush=true --image-tag-mutability MUTABLE >/dev/null
  echo "    created (scan on push enabled)"
fi

echo "==> Logging Docker in to $REGISTRY"
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "$REGISTRY"

echo "==> Building $IMAGE:$TAG"
docker build -t "$IMAGE:$TAG" -t "$IMAGE:latest" .

echo "==> Pushing"
docker push "$IMAGE:$TAG"
docker push "$IMAGE:latest"

# Remember which image to deploy
touch .env
if grep -q '^API_IMAGE=' .env; then sed -i "s|^API_IMAGE=.*|API_IMAGE=$IMAGE:$TAG|" .env; else echo "API_IMAGE=$IMAGE:$TAG" >> .env; fi
echo "==> Done. API_IMAGE=$IMAGE:$TAG written to .env"
aws ecr describe-images --repository-name "$REPO" --region "$REGION" \
  --query 'imageDetails[].{tags:imageTags,pushed:imagePushedAt,sizeMB:imageSizeInBytes}' --output table || true
