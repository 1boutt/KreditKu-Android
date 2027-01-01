#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/1boutt/Mitra-Sidofastku.git"
BRANCH="gain-family"
APP_DIR="/opt/gain-family-worker"
ENV_FILE="/etc/gain-family-worker.env"
SERVICE_FILE="/etc/systemd/system/gain-family-worker.service"

if [[ "${EUID}" -ne 0 ]]; then
  echo "Jalankan dengan sudo: sudo bash oci-install.sh"
  exit 1
fi
if [[ ! -f "$ENV_FILE" ]]; then
  echo "File $ENV_FILE belum ada. Buat file environment terlebih dahulu; jangan masukkan secret ke GitHub."
  exit 2
fi

apt-get update
DEBIAN_FRONTEND=noninteractive apt-get install -y git python3 python3-venv python3-pip build-essential ca-certificates

if [[ -d "$APP_DIR/.git" ]]; then
  git -C "$APP_DIR" fetch origin "$BRANCH"
  git -C "$APP_DIR" checkout "$BRANCH"
  git -C "$APP_DIR" reset --hard "origin/$BRANCH"
else
  mkdir -p "$APP_DIR"
  git clone --depth 1 --branch "$BRANCH" "$REPO_URL" "$APP_DIR"
fi

python3 -m venv "$APP_DIR/.venv"
"$APP_DIR/.venv/bin/python" -m pip install --upgrade pip wheel
"$APP_DIR/.venv/bin/pip" install -r "$APP_DIR/server/exness_worker/requirements.txt"

cat > "$SERVICE_FILE" <<'UNIT'
[Unit]
Description=Gain Family Exness Read-Only Worker
Wants=network-online.target
After=network-online.target

[Service]
Type=simple
WorkingDirectory=/opt/gain-family-worker/server/exness_worker
EnvironmentFile=/etc/gain-family-worker.env
Environment=PYTHONUNBUFFERED=1
ExecStart=/opt/gain-family-worker/.venv/bin/python -u /opt/gain-family-worker/server/exness_worker/main.py
Restart=always
RestartSec=10
User=root
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ReadWritePaths=/opt/gain-family-worker

[Install]
WantedBy=multi-user.target
UNIT

chmod 600 "$ENV_FILE"
systemctl daemon-reload
systemctl enable gain-family-worker
systemctl restart gain-family-worker
sleep 3
systemctl --no-pager --full status gain-family-worker || true
echo
echo "Install selesai. Periksa log: journalctl -u gain-family-worker -f"
