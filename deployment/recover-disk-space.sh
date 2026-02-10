#!/usr/bin/env bash
set -euo pipefail

echo "=========================================="
echo "Open WebUI Disk Recovery"
echo "=========================================="
echo ""

if [ "$EUID" -ne 0 ]; then
  echo "Please run as root: sudo ./recover-disk-space.sh"
  exit 1
fi

BACKUP_RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-7}"
MAX_BACKUP_FILES="${MAX_BACKUP_FILES:-3}"
PURGE_EMBEDDING_CACHE="${PURGE_EMBEDDING_CACHE:-false}"

echo "[1/6] Disk usage before cleanup:"
df -h /
docker system df || true
echo ""

echo "[2/6] Removing old root backup archives..."
find /root -maxdepth 1 -type f -name "open-webui_open-webui-data*.tar*" -mtime +"${BACKUP_RETENTION_DAYS}" -print -delete || true

mapfile -t backup_files < <(ls -1t /root/open-webui_open-webui-data*.tar* 2>/dev/null || true)
if [ "${#backup_files[@]}" -gt "${MAX_BACKUP_FILES}" ]; then
  for ((i=MAX_BACKUP_FILES; i<${#backup_files[@]}; i++)); do
    echo "Removing old backup: ${backup_files[$i]}"
    rm -f "${backup_files[$i]}"
  done
fi

echo "[3/6] Pruning unused Docker resources..."
docker container prune -f || true
docker image prune -a -f || true
docker builder prune -a -f || true
docker volume prune -f || true

if [ "${PURGE_EMBEDDING_CACHE}" = "true" ]; then
  echo "[4/6] Purging embedding model cache from named volume..."
  cache_path="/var/lib/docker/volumes/open-webui_open-webui-data/_data/cache/embedding/models"
  if [ -d "${cache_path}" ]; then
    rm -rf "${cache_path:?}/"*
  fi
else
  echo "[4/6] Skipping embedding cache purge (PURGE_EMBEDDING_CACHE=false)."
fi

echo "[5/6] Vacuuming old journal logs..."
journalctl --vacuum-time=7d || true

echo "[6/6] Disk usage after cleanup:"
df -h /
docker system df || true
echo ""

echo "Cleanup complete."
