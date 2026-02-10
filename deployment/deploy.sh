#!/usr/bin/env bash
set -euo pipefail

echo "================================================"
echo "Open WebUI Deployment Bootstrap"
echo "================================================"
echo ""

if [ "$EUID" -ne 0 ]; then
  echo "Please run as root (use sudo)."
  exit 1
fi

if ! command -v docker >/dev/null 2>&1; then
  echo "[1/8] Installing Docker..."
  curl -fsSL https://get.docker.com -o /tmp/get-docker.sh
  sh /tmp/get-docker.sh
  systemctl enable --now docker
else
  echo "[1/8] Docker already installed."
fi

echo "[2/8] Checking Docker Compose..."
if docker compose version >/dev/null 2>&1; then
  COMPOSE_CMD="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE_CMD="docker-compose"
else
  echo "Docker Compose is missing. Install plugin package and rerun."
  echo "Example: apt-get install -y docker-compose-plugin"
  exit 1
fi

echo "[3/8] Creating deployment directory..."
mkdir -p /opt/open-webui/traefik
cd /opt/open-webui

echo "[4/8] Confirming required files..."
for required in docker-compose.yml .env traefik/traefik.yml traefik/config.yml; do
  if [ ! -f "$required" ]; then
    echo "Missing required file: $required"
    exit 1
  fi
done

echo "[5/8] Preparing SSL certificate storage..."
touch traefik/acme.json
chmod 600 traefik/acme.json

echo "[6/8] Creating Docker network..."
docker network create web 2>/dev/null || true

echo "[7/8] Installing baseline host protections..."
apt-get update -qq
apt-get install -y ufw fail2ban -qq
ufw allow 22/tcp
ufw allow 80/tcp
ufw allow 443/tcp
ufw --force enable
systemctl enable --now fail2ban

echo "[8/8] Bootstrap complete."
echo ""
echo "Next steps:"
echo "1. Ensure IMAGE_TAG is set in /opt/open-webui/.env (or keep latest)."
echo "2. Run setup-production.sh to perform health-gated rollout and cleanup."
echo "3. Run '${COMPOSE_CMD} logs -f open-webui' to monitor startup."
