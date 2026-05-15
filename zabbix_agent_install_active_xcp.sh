#!/bin/bash
# Automaatne Zabbix Agent paigaldus ja PSK krüpteerimine (ACTIVE MODE)
# Author: Renee Martin Õim (ITS22)

# Värvi koodid
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
NC='\033[0m' # No Color

# Kontrolli, kas skript käivitatakse root õigustega
if [ "$(id -u)" -ne 0 ]; then
    echo -e "${RED}Palun käivita see skript root kasutajana.${NC}"
    exit 1
fi

echo -e "${GREEN}========================================${NC}"
echo -e "${GREEN}ZABBIX AGENT PAIGALDUS JA KRÜPTEERIMINE${NC}"
echo -e "${GREEN}(ACTIVE MODE - Zabbix 7.0)${NC}"
echo -e "${GREEN}========================================${NC}"
echo ""

# Küsi kasutajalt vajalikud andmed
read -p "Sisesta Zabbix Server/Proxy IP: " ZBX_PROXY
read -p "Sisesta Hostname (nimi, mille paned zabbix serverisse): " HOSTNAME
read -p "Sisesta PSK Identity: " PSK_IDENTITY

echo ""
echo -e "${YELLOW}>>> Genereerime PSK võtme (48 tähemärki)...${NC}"

# Genereeri 48 tähemärgi pikkune PSK võti
PSK_KEY=$(openssl rand -hex 24)

echo -e "${GREEN}PSK võti genereeritud: $PSK_KEY${NC}"
echo ""

# Teen backup conf failist
CONF="/etc/zabbix/zabbix_agentd.conf"

echo -e "${YELLOW}>>> Teen süsteemi uuenduse...${NC}"
yum update -y

echo -e "${YELLOW}>>> Installin Zabbix 7.0 repo...${NC}"
yum install -y https://repo.zabbix.com/zabbix/7.0/rhel/7/x86_64/zabbix-release-latest.el7.noarch.rpm

echo -e "${YELLOW}>>> Uuendan ja paigaldan pcre2 (vajalik Zabbix 7.0 jaoks)...${NC}"
yum update -y
yum install -y pcre2 --enablerepo=epel,base,updates

echo -e "${YELLOW}>>> Installin Zabbix agendi...${NC}"
yum install -y zabbix-agent

if [ ! -f "$CONF" ]; then
    echo -e "${RED}VIGA: Konfiguratsioonifaili $CONF ei leitud!${NC}"
    exit 1
fi

echo -e "${YELLOW}>>> Teen backup: $CONF.bak${NC}"
cp "$CONF" "$CONF.bak"

echo -e "${YELLOW}>>> Muudan konfiguratsiooni...${NC}"

# --- SERVER REA MUUTMINE ---
if grep -q "^Server=" "$CONF"; then
    sed -i "s/^Server=.*/Server=$ZBX_PROXY/" "$CONF"
else
    echo "Server=$ZBX_PROXY" >> "$CONF"
fi

# --- SERVERACTIVE REA MUUTMINE (ACTIVE MODE) ---
if grep -q "^ServerActive=" "$CONF"; then
    sed -i "s/^ServerActive=.*/ServerActive=$ZBX_PROXY/" "$CONF"
else
    echo "ServerActive=$ZBX_PROXY" >> "$CONF"
fi

# --- HOSTNAME REA MUUTMINE ---
if grep -q "^Hostname=" "$CONF"; then
    sed -i "s/^Hostname=.*/Hostname=$HOSTNAME/" "$CONF"
else
    echo "Hostname=$HOSTNAME" >> "$CONF"
fi

echo -e "${YELLOW}>>> Seadistan PSK krüpteerimise...${NC}"

# Loo PSK fail
PSK_FILE="/etc/zabbix/zabbix_agentd.psk"
echo "$PSK_KEY" > "$PSK_FILE"

# Määra õiged õigused
chmod 600 "$PSK_FILE"
chown zabbix:zabbix "$PSK_FILE"

# Lisa TLS parameetrid konfiguratsioonifaili
if ! grep -q "^TLSConnect=" "$CONF"; then
    echo "TLSConnect=psk" >> "$CONF"
else
    sed -i "s/^TLSConnect=.*/TLSConnect=psk/" "$CONF"
fi

if ! grep -q "^TLSAccept=" "$CONF"; then
    echo "TLSAccept=psk" >> "$CONF"
else
    sed -i "s/^TLSAccept=.*/TLSAccept=psk/" "$CONF"
fi

if ! grep -q "^TLSPSKFile=" "$CONF"; then
    echo "TLSPSKFile=$PSK_FILE" >> "$CONF"
else
    sed -i "s|^TLSPSKFile=.*|TLSPSKFile=$PSK_FILE|" "$CONF"
fi

if ! grep -q "^TLSPSKIdentity=" "$CONF"; then
    echo "TLSPSKIdentity=$PSK_IDENTITY" >> "$CONF"
else
    sed -i "s/^TLSPSKIdentity=.*/TLSPSKIdentity=$PSK_IDENTITY/" "$CONF"
fi

# --- SERVICE ---
echo -e "${YELLOW}>>> Käivitan teenuse...${NC}"
systemctl enable zabbix-agent
systemctl restart zabbix-agent

echo ""
echo -e "${GREEN}==========================================${NC}"
echo -e "${GREEN}ZABBIX AGENT ON VALMIS! (ACTIVE MODE)${NC}"
echo -e "${GREEN}==========================================${NC}"
echo -e "Server           = ${YELLOW}$ZBX_PROXY${NC}"
echo -e "ServerActive     = ${YELLOW}$ZBX_PROXY${NC}"
echo -e "Hostname         = ${YELLOW}$HOSTNAME${NC}"
echo -e "PSK Identity     = ${YELLOW}$PSK_IDENTITY${NC}"
echo -e "PSK võti         = ${YELLOW}$PSK_KEY${NC}"
echo -e "PSK faili asukoht = ${YELLOW}$PSK_FILE${NC}"
echo -e "Config fail      = ${YELLOW}$CONF${NC}"
echo -e "Config backup    = ${YELLOW}$CONF.bak${NC}"
echo -e "${GREEN}==========================================${NC}"
echo ""
echo -e "${YELLOW}JÄRGMISED SAMMUD:${NC}"
echo -e "1. Kopeeri PSK võti: ${GREEN}$PSK_KEY${NC}"
echo -e "2. Mine Zabbix serverisse -> Configuration -> Hosts"
echo -e "3. Vali host ja mine Encryption tabi"
echo -e "4. Määra: Connections to host: PSK"
echo -e "5. Määra: Connections from host: PSK"
echo -e "6. Sisesta PSK Identity: ${GREEN}$PSK_IDENTITY${NC}"
echo -e "7. Kleebi PSK võti väljale"
echo -e "8. Salvesta muudatused"
echo ""