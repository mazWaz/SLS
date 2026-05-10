#!/usr/bin/env bash
# Setup Raspberry Pi as fullscreen kiosk for SLS Ghost Hunter.
# Run once after installing the .deb package.
set -euo pipefail

if [[ $EUID -ne 0 ]]; then
  echo "Run with sudo." >&2
  exit 1
fi

# Install minimal compositor for Wayland kiosk
apt update
apt install -y --no-install-recommends cage seatd

systemctl enable seatd
usermod -aG seat,video,input pi || true

# Find installed binary
BIN=$(command -v sls-ghost-hunter || echo /usr/bin/sls-ghost-hunter)

cat > /etc/systemd/system/sls-kiosk.service <<EOF
[Unit]
Description=SLS Ghost Hunter Kiosk
After=seatd.service systemd-user-sessions.service

[Service]
User=pi
PAMName=login
TTYPath=/dev/tty7
TTYReset=yes
TTYVHangup=yes
StandardInput=tty
StandardOutput=journal
ExecStart=/usr/bin/cage -s -- ${BIN}
Restart=always
RestartSec=2

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable sls-kiosk.service

echo "Kiosk service installed. Reboot to start."
echo "  sudo reboot"
