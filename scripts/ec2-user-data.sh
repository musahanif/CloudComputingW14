#!/bin/bash
# EC2 "User data" for Amazon Linux 2023 (x86_64). Paste into
# Launch instance > Advanced details > User data. Runs once, as root, at first boot.
set -eux
dnf update -y
dnf install -y docker git
systemctl enable --now docker          # Docker (and our containers) start on every boot
usermod -aG docker ec2-user

# Docker Compose v2 plugin
mkdir -p /usr/local/lib/docker/cli-plugins
curl -fsSL "https://github.com/docker/compose/releases/latest/download/docker-compose-linux-x86_64" \
  -o /usr/local/lib/docker/cli-plugins/docker-compose
chmod +x /usr/local/lib/docker/cli-plugins/docker-compose

echo "bootstrap finished" > /var/log/ticketing-bootstrap.done
