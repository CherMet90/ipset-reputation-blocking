#!/bin/bash
# install.sh — устанавливает только базовые зависимости и ipset
# iptables правила НЕ трогает — используйте rules.v4 вручную.
set -e
[[ $EUID -ne 0 ]] && { echo "Run as root"; exit 1; }

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

if [[ ! -f "${SCRIPT_DIR}/config.env" ]]; then
    if [[ -f "${SCRIPT_DIR}/config.env.example" ]]; then
        echo ">>> config.env not found, copying from config.env.example..."
        cp "${SCRIPT_DIR}/config.env.example" "${SCRIPT_DIR}/config.env"
        echo ">>> Please edit config.env with your settings and re-run install.sh"
        exit 0
    else
        echo ">>> config.env not found and no example available. Aborting."
        exit 1
    fi
fi

source "${SCRIPT_DIR}/config.env"

IPSET_NAME="${IPSET_NAME:-reputation_blocklist}"
MAXELEM="${MAXELEM:-65536}"
HASHSIZE="${HASHSIZE:-16384}"
INSTALL_DIR="/etc/reputation-block"
BIN_DIR="/usr/local/sbin"

echo ">>> Installing packages..."
apt update -qq && DEBIAN_FRONTEND=noninteractive apt install -y -qq ipset curl ipset-persistent

echo ">>> Copying config and script..."
mkdir -p "$INSTALL_DIR"
cp -n "${SCRIPT_DIR}/config.env" "${INSTALL_DIR}/config.env" 2>/dev/null || true
cp "${SCRIPT_DIR}/update-blocklist.sh" "${BIN_DIR}/update-blocklist.sh"
chmod +x "${BIN_DIR}/update-blocklist.sh"

echo ">>> Setting up rsyslog logging..."
RSYSLOG_CONF="/etc/rsyslog.d/iptables-repblock.conf"
tee "$RSYSLOG_CONF" <<'EOL' > /dev/null
:msg, contains, "IPTABLES-REPBLOCK: " -/var/log/iptables-repblock.log
& stop
EOL
touch /var/log/iptables-repblock.log
chown syslog:adm /var/log/iptables-repblock.log 2>/dev/null || true
chmod 640 /var/log/iptables-repblock.log
systemctl restart rsyslog

echo ">>> Setting up logrotate..."
tee /etc/logrotate.d/iptables-repblock <<'EOL' > /dev/null
/var/log/iptables-repblock.log {
    rotate 7
    daily
    missingok
    notifempty
    compress
    delaycompress
    sharedscripts
    postrotate
        /usr/lib/rsyslog/rsyslog-rotate
    endscript
}
EOL

echo ">>> Creating ipset (if not exists)..."
ipset create "$IPSET_NAME" hash:net hashsize "$HASHSIZE" maxelem "$MAXELEM" 2>/dev/null || true
if [[ -n "$WHITELIST" ]]; then
    ipset create whitelist hash:net 2>/dev/null || true
    for ip in $WHITELIST; do
        ipset add whitelist "$ip" 2>/dev/null || true
    done
fi

echo ">>> Setting up daily cron..."
ln -sf "${BIN_DIR}/update-blocklist.sh" /etc/cron.daily/update-blocklist

echo ">>> Initial blocklist fill..."
"${BIN_DIR}/update-blocklist.sh"

echo "Done. Now manually configure iptables using rules.v4 template."