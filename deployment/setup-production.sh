#!/usr/bin/env bash
set -euo pipefail

echo "=========================================="
echo "Open WebUI Production Deployment"
echo "=========================================="
echo ""

if [ "$EUID" -ne 0 ]; then
  echo "Please run as root: sudo ./setup-production.sh"
  exit 1
fi

if [ ! -d /opt/open-webui ]; then
  echo "ERROR: /opt/open-webui not found."
  exit 1
fi
cd /opt/open-webui

if docker compose version >/dev/null 2>&1; then
  COMPOSE_CMD=(docker compose)
elif command -v docker-compose >/dev/null 2>&1; then
  COMPOSE_CMD=(docker-compose)
else
  echo "ERROR: Docker Compose not found."
  echo "Install docker compose plugin or docker-compose binary first."
  exit 1
fi

if [ ! -f .env ]; then
  echo "ERROR: .env file not found in /opt/open-webui"
  echo "Create it from deployment/.env.example first."
  exit 1
fi

read_env() {
  local key="$1"
  local raw
  raw="$(grep -E "^${key}=" .env | tail -n 1 | cut -d= -f2- || true)"
  raw="${raw%\"}"
  raw="${raw#\"}"
  printf "%s" "$raw"
}

DOMAIN="$(read_env DOMAIN)"
CF_DNS_API_TOKEN="$(read_env CF_DNS_API_TOKEN)"
ENV_IMAGE_TAG="$(read_env IMAGE_TAG)"
ENV_CLEANUP_DOCKER_UNUSED="$(read_env CLEANUP_DOCKER_UNUSED)"
ENV_BACKUP_RETENTION_DAYS="$(read_env BACKUP_RETENTION_DAYS)"
ENV_MAX_BACKUP_FILES="$(read_env MAX_BACKUP_FILES)"

if [ -z "${DOMAIN}" ] || [ "${DOMAIN}" = "your-domain.com" ]; then
  echo "ERROR: DOMAIN is not configured in .env"
  exit 1
fi

if [ -z "${CF_DNS_API_TOKEN}" ] || [ "${CF_DNS_API_TOKEN}" = "your-cloudflare-api-token" ]; then
  echo "ERROR: CF_DNS_API_TOKEN is not configured in .env"
  exit 1
fi

IMAGE_TAG="${IMAGE_TAG:-${ENV_IMAGE_TAG:-latest}}"
CLEANUP_DOCKER_UNUSED="${CLEANUP_DOCKER_UNUSED:-${ENV_CLEANUP_DOCKER_UNUSED:-true}}"
BACKUP_RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-${ENV_BACKUP_RETENTION_DAYS:-7}}"
MAX_BACKUP_FILES="${MAX_BACKUP_FILES:-${ENV_MAX_BACKUP_FILES:-3}}"
export IMAGE_TAG

echo "[Step 1/12] Handling legacy single-container deployment (if any)..."
if docker ps -a --format '{{.Names}}' | grep -qx 'open-webui'; then
  compose_project_label="$(docker inspect --format '{{ index .Config.Labels "com.docker.compose.project" }}' open-webui 2>/dev/null || true)"
  if [ -z "${compose_project_label}" ] || [ "${compose_project_label}" = "<no value>" ]; then
    docker stop open-webui 2>/dev/null || true
    docker rm open-webui 2>/dev/null || true
  else
    echo "open-webui is already compose-managed; skipping legacy stop/remove."
  fi
fi

echo "[Step 2/12] Installing required packages..."
apt-get update -qq
apt-get install -y apache2-utils ufw fail2ban -qq

echo "[Step 3/12] Preparing Traefik state..."
mkdir -p traefik
touch traefik/acme.json
chmod 600 traefik/acme.json

echo "[Step 4/12] Creating Docker network..."
docker network create web 2>/dev/null || true

echo "[Step 5/12] Configuring firewall..."
ufw --force reset
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment "SSH"
ufw allow 80/tcp comment "HTTP"
ufw allow 443/tcp comment "HTTPS"
ufw --force enable

echo "[Step 6/12] Enabling Fail2Ban..."
systemctl enable fail2ban
systemctl restart fail2ban

echo "[Step 7/12] Disk usage before cleanup:"
df -h /
docker system df || true

echo "[Step 8/12] Rotating old backup archives..."
find /root -maxdepth 1 -type f -name "open-webui_open-webui-data*.tar*" -mtime +"${BACKUP_RETENTION_DAYS}" -print -delete || true

mapfile -t backup_files < <(ls -1t /root/open-webui_open-webui-data*.tar* 2>/dev/null || true)
if [ "${#backup_files[@]}" -gt "${MAX_BACKUP_FILES}" ]; then
  for ((i=MAX_BACKUP_FILES; i<${#backup_files[@]}; i++)); do
    echo "Removing old backup: ${backup_files[$i]}"
    rm -f "${backup_files[$i]}"
  done
fi

if [ "${CLEANUP_DOCKER_UNUSED}" = "true" ]; then
  echo "[Step 9/12] Pruning unused Docker assets..."
  docker container prune -f || true
  docker image prune -a -f || true
  docker builder prune -a -f || true
  docker volume prune -f || true
else
  echo "[Step 9/12] Skipping Docker prune because CLEANUP_DOCKER_UNUSED=false"
fi

echo "[Step 10/12] Pulling image tag ${IMAGE_TAG}..."
docker pull "haeryz/analisis-putusan:${IMAGE_TAG}"

echo "[Step 11/12] Deploying services..."
"${COMPOSE_CMD[@]}" pull open-webui
"${COMPOSE_CMD[@]}" up -d traefik
"${COMPOSE_CMD[@]}" up -d --no-deps open-webui

echo "[Step 12/12] Waiting for health status..."
health_ok=false
for attempt in $(seq 1 60); do
  status="$(docker inspect --format '{{if .State.Health}}{{.State.Health.Status}}{{else}}starting{{end}}' open-webui 2>/dev/null || echo missing)"
  if [ "${status}" = "healthy" ]; then
    health_ok=true
    break
  fi
  if [ "${status}" = "unhealthy" ] || [ "${status}" = "missing" ]; then
    break
  fi
  sleep 5
done

echo ""
echo "=========================================="
echo "Deployment Status"
echo "=========================================="
"${COMPOSE_CMD[@]}" ps
echo ""

echo "Disk usage after deployment:"
df -h /
docker system df || true
echo ""

if [ "${health_ok}" != "true" ]; then
  echo "ERROR: open-webui did not reach healthy state in time."
  echo "Last logs:"
  "${COMPOSE_CMD[@]}" logs --tail=120 open-webui || true
  exit 1
fi

echo "Deployment complete."
echo "Main app: https://${DOMAIN}"
echo "Traefik dashboard: https://traefik.${DOMAIN}"
echo ""
echo "Useful commands:"
echo "  ${COMPOSE_CMD[*]} logs -f"
echo "  ${COMPOSE_CMD[*]} logs -f open-webui"
echo "  ${COMPOSE_CMD[*]} pull open-webui && ${COMPOSE_CMD[*]} up -d --no-deps open-webui"
