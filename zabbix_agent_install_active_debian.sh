#!/bin/bash
# Zabbix agent automaatne paigaldus koos PSK krüpteerimisega Debian 13-le
# Author: Renee Martin Õim (muudetud versioon)

set -euo pipefail

# --- Kontrolli, et skript jookseb root kasutajana ---
if [[ "$EUID" -ne 0 ]]; then
    echo "Palun käivita see skript root kasutajana (nt: sudo bash skript.sh)." >&2
    exit 1
fi

# --- Muutujad ---
ZBX_VER="7.4"
DEB_VER="debian13"
PKG_URL="https://repo.zabbix.com/zabbix/${ZBX_VER}/release/debian/pool/main/z/zabbix-release/zabbix-release_latest_${ZBX_VER}+${DEB_VER}_all.deb"
PKG_FILE="/tmp/zabbix-release_latest_${ZBX_VER}+${DEB_VER}_all.deb"
CONF="/etc/zabbix/zabbix_agentd.conf"
PSK_FILE="/etc/zabbix/zabbix_agentd.psk"
PSK_DIR="/etc/zabbix"

echo "=========================================="
echo "  ZABBIX AGENT PAIGALDUS + PSK KRÜPTEERIMINE"
echo "=========================================="
echo

# --- Küsi kasutajalt serveri IP ---
while true; do
    read -rp "Sisesta Zabbix serveri IP/host: " ZBX_SERVER
    if [[ -n "${ZBX_SERVER}" ]]; then
        break
    else
        echo "Serveri IP ei tohi olla tühi!"
    fi
done

# --- Küsi kasutajalt hostname ---
HOSTNAME_CURRENT=$(hostname)
read -rp "Sisesta agenti Hostname (vaikimisi: ${HOSTNAME_CURRENT}): " ZBX_HOSTNAME
ZBX_HOSTNAME=${ZBX_HOSTNAME:-$HOSTNAME_CURRENT}

# --- Küsi PSK Identity ---
read -rp "Sisesta PSK Identity (näiteks: PSK 001): " PSK_IDENTITY
PSK_IDENTITY=${PSK_IDENTITY:-"PSK 001"}

echo
echo "==> Laen alla Zabbix repo paketi..."
wget -q -O "$PKG_FILE" "$PKG_URL"

echo "==> Paigaldan Zabbix repo paketi..."
dpkg -i "$PKG_FILE" > /dev/null 2>&1

echo "==> Uuendan paketiloendi..."
apt update > /dev/null 2>&1

echo "==> Paigaldan zabbix-agent paketi..."
apt install -y zabbix-agent > /dev/null 2>&1

echo "==> Teen varukoopia konfiguratsioonist..."
BACKUP="${CONF}.bak.$(date +%Y%m%d-%H%M%S)"
cp "$CONF" "$BACKUP"

echo "==> Seadistan põhiparameetreid..."
sed -i "s/^Server=.*/Server=${ZBX_SERVER}/" "$CONF"
if grep -q "^ServerActive=" "$CONF"; then
    sed -i "s/^ServerActive=.*/ServerActive=${ZBX_SERVER}/" "$CONF"
else
    echo "ServerActive=${ZBX_SERVER}" >> "$CONF"
fi

if grep -q "^Hostname=" "$CONF"; then
    sed -i "s/^Hostname=.*/Hostname=${ZBX_HOSTNAME}/" "$CONF"
else
    echo "Hostname=${ZBX_HOSTNAME}" >> "$CONF"
fi

echo "==> Genereerin PSK võtme..."
#Loo PSK kaust, kui seda pole
if [[ ! -d "$PSK_DIR" ]]; then
    mkdir -p "$PSK_DIR"
fi

# Genereeri PSK võti
openssl rand -hex 32 > "$PSK_FILE"

# Sea õiged õigused
chmod 600 "$PSK_FILE"
chown zabbix:zabbix "$PSK_FILE"

echo "==> Seadistan PSK krüpteerimise..."
# Eemalda vanad TLS seaded (kui olemas)
sed -i '/^TLSConnect=/d' "$CONF"
sed -i '/^TLSAccept=/d' "$CONF"
sed -i '/^TLSPSKFile=/d' "$CONF"
sed -i '/^TLSPSKIdentity=/d' "$CONF"

# Lisa uued TLS seaded
cat >> "$CONF" << EOF

# PSK Encryption
TLSConnect=psk
TLSAccept=psk
TLSPSKFile=${PSK_FILE}
TLSPSKIdentity=${PSK_IDENTITY}
EOF

echo "==> Taaskäivitan zabbix-agent teenuse..."
systemctl restart zabbix-agent

echo "==> Lülitan zabbix-agent teenuse automaatse käivitumise sisse..."
systemctl enable zabbix-agent > /dev/null 2>&1

echo
echo "=========================================="
echo "  PAIGALDUS EDUKAS!"
echo "=========================================="
echo
echo "Zabbix serveri IP:  ${ZBX_SERVER}"
echo "Agent Hostname:     ${ZBX_HOSTNAME}"
echo "PSK Identity:       ${PSK_IDENTITY}"
echo "PSK võti (failis):  ${PSK_FILE}"
echo
echo "PSK võti (kopeeri see Zabbix serverisse):"
echo "---"
cat "$PSK_FILE"
echo "---"
echo
echo "TÄHTIS: Kopeeri ülaltoodud PSK võti ja lisa see Zabbix serveri"
echo "        web liideses vastava hosti seadistustesse!"
echo
echo "Agendi olek:"
systemctl status zabbix-agent --no-pager || true
echo
echo "Valmis!"