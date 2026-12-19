#!/bin/bash
# update-blocklist.sh — загрузка репутационных списков и атомарная подмена ipset
set -e

# ── Конфигурация ────────────────────────────────────────────────────────────
CONFIG_FILE="/etc/reputation-block/config.env"
if [[ -f "$CONFIG_FILE" ]]; then
  source "$CONFIG_FILE"
else
  echo "ERROR: config file not found: $CONFIG_FILE" >&2
  exit 1
fi

IPSET_NAME="${IPSET_NAME:-reputation_blocklist}"
MAXELEM="${MAXELEM:-65536}"
HASHSIZE="${HASHSIZE:-16384}"

TMP_LIST="/tmp/blocklist_$$.tmp"
RESTORE_FILE="/tmp/blocklist_restore_$$.txt"

# Очистка leftover от предыдущего неудачного запуска
sudo ipset destroy "${IPSET_NAME}_new" 2>/dev/null || true

> "$TMP_LIST"

# ── Источники (порядок = приоритет правил блокировки): Spamhaus → Compromised → TorExit ──
# Порядок отобран на живом трафике; формат источников не парсим из конфига —
# в config.env только переключатели опциональных фидов (BLOCKLIST_DE, CINS; 0 = выкл).

echo "Fetching from Spamhaus DROP..."
curl -sf https://www.spamhaus.org/drop/drop.txt | sed -n 's/^\([0-9.]\+\/[0-9]\+\).*/\1/p' >> "$TMP_LIST"

echo "Fetching from Emerging Threats..."
curl -sf https://rules.emergingthreats.net/blockrules/compromised-ips.txt | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' >> "$TMP_LIST"

# Tor exit nodes: SecOps-зеркало (torproject отдаёт 401, firehol зависает).
# В списке есть IPv6 (~1000 строк), а набор hash:net = family inet — берём только IPv4.
echo "Fetching from Tor exit nodes (SecOps mirror)..."
curl -sf https://raw.githubusercontent.com/SecOps-Institute/Tor-IP-Addresses/master/tor-exit-nodes.lst | grep -xE '([0-9]{1,3}\.){3}[0-9]{1,3}' >> "$TMP_LIST"
# У .lst нет завершающего новой строки — закрываем её, иначе следующий источник склеится
echo >> "$TMP_LIST"

# ── Опциональные generic-фиды (включаются в config.env; по умолчанию выкл) ───
if [[ "${BLOCKLIST_DE:-0}" == "1" ]]; then
  echo "Fetching from blocklist.de (optional)..."
  curl -sf https://lists.blocklist.de/lists/all.txt | grep -Eo '[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+' >> "$TMP_LIST"
fi

if [[ "${CINS:-0}" == "1" ]]; then
  echo "Fetching from CINS Army (optional)..."
  curl -sf https://cinsscore.com/list/ci-badguys.txt | grep -xE '([0-9]{1,3}\.){3}[0-9]{1,3}' >> "$TMP_LIST"
fi

UNIQUE_COUNT=$(sort -u "$TMP_LIST" | awk 'NF' | wc -l)
echo "Total unique IPs/CIDRs: $UNIQUE_COUNT"

if [[ "$UNIQUE_COUNT" -eq 0 ]]; then
  echo "ERROR: no entries fetched — aborting, ${IPSET_NAME} left untouched" >&2
  rm -f "$TMP_LIST"
  exit 1
fi

# ── Атомарная подмена ───────────────────────────────────────────────────────
sudo ipset create "${IPSET_NAME}_new" hash:net hashsize "$HASHSIZE" maxelem "$MAXELEM"

sort -u "$TMP_LIST" | awk 'NF {print "add '"${IPSET_NAME}_new"' " $0}' > "$RESTORE_FILE"
sudo ipset restore -! < "$RESTORE_FILE"

# Основной набор мог не восстановиться после ребута — тогда swap уронит скрипт (set -e)
sudo ipset create "${IPSET_NAME}" hash:net hashsize "$HASHSIZE" maxelem "$MAXELEM" 2>/dev/null || true

sudo ipset swap "${IPSET_NAME}" "${IPSET_NAME}_new"
sudo ipset destroy "${IPSET_NAME}_new"

# ── Сохранение для восстановления после ребута ──────────────────────────────
sudo ipset save "${IPSET_NAME}" > /etc/reputation-block/ipset-save

# Boot-источник плагина 10-ipset (пакет ipset-persistent) — дамп ВСЕХ наборов.
# Без него после ребута iptables-restore упадёт на «Set ... doesn't exist», а 15-ip4tables
# напечатает «Error: IPv4 rules failed test load» и выйдет с кодом 0 — фильтр не поднимется.
if [[ -d /etc/iptables ]]; then
  sudo sh -c 'ipset save > /etc/iptables/ipsets'
else
  echo "WARN: /etc/iptables не найден — установите ipset-persistent (плагин 10-ipset)" >&2
fi

rm -f "$TMP_LIST" "$RESTORE_FILE"

FINAL_COUNT=$(sudo ipset list "${IPSET_NAME}" | grep -oP 'Number of entries: \K\d+')
logger -t "update-blocklist" "Updated ipset ${IPSET_NAME}: ${FINAL_COUNT} entries"
echo "Done. Final entries in ${IPSET_NAME}: ${FINAL_COUNT}"