# Open WebUI Production Deployment

Production deployment with Docker Compose + Traefik + Cloudflare DNS challenge.

## Prerequisites

1. Ubuntu/Debian VPS
2. Domain pointed to the VPS
3. Cloudflare API token (Zone DNS edit permission)

## Files

```text
deployment/
|-- docker-compose.yml        # Runtime stack (Traefik + Open WebUI)
|-- .env.example              # Environment template
|-- deploy.sh                 # Host bootstrap
|-- setup-production.sh       # Health-gated rollout + cleanup
|-- recover-disk-space.sh     # Incident cleanup helper
`-- traefik/
    |-- traefik.yml
    `-- config.yml
```

## Quick Start

```bash
# local machine
scp -r deployment root@202.155.90.40:/opt/open-webui

# server
cd /opt/open-webui
cp .env.example .env
nano .env
chmod +x deploy.sh setup-production.sh recover-disk-space.sh
./deploy.sh
./setup-production.sh
```

## Required `.env` values

- `DOMAIN=your-domain.com`
- `CF_API_EMAIL=your-email@example.com`
- `CF_DNS_API_TOKEN=your-token`
- `TRAEFIK_PASSWORD_HASH=<htpasswd hash>`
- `IMAGE_TAG=latest` or immutable release tag

## Update flow (low downtime)

```bash
cd /opt/open-webui
sed -i 's/^IMAGE_TAG=.*/IMAGE_TAG=v1.2.3/' .env
./setup-production.sh
```

The script now:
- pulls the selected image tag
- updates only `open-webui` with `--no-deps`
- waits for container health before reporting success

## Disk pressure recovery

```bash
cd /opt/open-webui
./recover-disk-space.sh
```

Optional aggressive model-cache cleanup:

```bash
PURGE_EMBEDDING_CACHE=true ./recover-disk-space.sh
```

## Useful commands

```bash
docker compose ps
docker compose logs -f open-webui
docker compose logs -f traefik
docker compose pull open-webui
docker compose up -d --no-deps open-webui
```

## Backup/retention controls

Configure in `.env`:
- `BACKUP_RETENTION_DAYS=7`
- `MAX_BACKUP_FILES=3`
- `CLEANUP_DOCKER_UNUSED=true`
