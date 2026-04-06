#!/bin/bash

# ════════════════════════════════════════════════════════════════
#   VPS Proxy Setup by Ghassan
#   Hysteria2 Server Installer — Full Auto-Config
# ════════════════════════════════════════════════════════════════

set -euo pipefail

# ── Colors ──────────────────────────────────────────────────────
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m'

print_banner() {
    clear
    echo -e "${CYAN}${BOLD}"
    echo "  ╔══════════════════════════════════════════════════════════╗"
    echo "  ║        🚀  VPS Proxy Setup  —  by Ghassan               ║"
    echo "  ║        Hysteria2 Server Installer v1.0                  ║"
    echo "  ╚══════════════════════════════════════════════════════════╝"
    echo -e "${NC}"
}

step()    { echo -e "\n${YELLOW}${BOLD}[STEP] $1${NC}"; }
ok()      { echo -e "${GREEN}  ✔  $1${NC}"; }
info()    { echo -e "${CYAN}  ℹ  $1${NC}"; }
err()     { echo -e "${RED}${BOLD}  ✘  $1${NC}"; }
divider() { echo -e "${DIM}  ────────────────────────────────────────────────────${NC}"; }

# ── Root check ──────────────────────────────────────────────────
if [[ $EUID -ne 0 ]]; then
    err "Please run this script as root (or with sudo)."
    exit 1
fi

print_banner

# ════════════════════════════════════════════════════════════════
# STEP 1 — System update & dependencies
# ════════════════════════════════════════════════════════════════
step "1/9 — Updating system & installing dependencies"
apt-get update -y && apt-get upgrade -y
apt-get install -y curl openssl iptables
ok "System updated and dependencies installed."

# ════════════════════════════════════════════════════════════════
# STEP 2 — Kernel tuning (BBR + socket buffers)
# ════════════════════════════════════════════════════════════════
step "2/9 — Applying kernel optimizations (BBR congestion control)"
cat > /etc/sysctl.d/99-hysteria.conf <<EOF
net.core.default_qdisc=fq
net.ipv4.tcp_congestion_control=bbr
net.core.rmem_max=16777216
net.core.wmem_max=16777216
EOF
sysctl --system > /dev/null
ok "Kernel parameters applied (BBR + 16 MB socket buffers)."

# ════════════════════════════════════════════════════════════════
# STEP 3 — TLS certificate (self-signed, bing.com masquerade)
# ════════════════════════════════════════════════════════════════
step "3/9 — Generating self-signed TLS certificate (bing.com)"
mkdir -p /etc/hysteria
cd /etc/hysteria

openssl req -x509 -nodes -newkey rsa:4096 \
    -keyout /etc/hysteria/server.key \
    -out    /etc/hysteria/server.crt \
    -sha256 -days 3650 \
    -subj   "/CN=bing.com" \
    -addext "subjectAltName = DNS:bing.com,DNS:www.bing.com" \
    2>/dev/null

chmod 644 /etc/hysteria/server.crt
chmod 600 /etc/hysteria/server.key
ok "Certificate valid for 10 years — permissions secured."

# Extract fingerprint (no colons, uppercase)
FINGERPRINT=$(openssl x509 -noout -fingerprint -sha256 \
    -in /etc/hysteria/server.crt | sed 's/://g' | cut -d= -f2)
info "SHA-256 Fingerprint: ${BOLD}${FINGERPRINT}"

# ════════════════════════════════════════════════════════════════
# STEP 4 — Install Hysteria2
# ════════════════════════════════════════════════════════════════
step "4/9 — Installing Hysteria2 binary"
bash <(curl -fsSL https://get.hy2.sh/)
ok "Hysteria2 installed to /usr/local/bin/hysteria."

# ════════════════════════════════════════════════════════════════
# STEP 5 — Interactive configuration
# ════════════════════════════════════════════════════════════════
step "5/9 — Configuration"
divider

# Auth password
echo ""
while true; do
    read -rsp "  ${BOLD}Authentication password:${NC} " AUTH_PASS; echo ""
    [[ -z "$AUTH_PASS" ]] && { err "Password cannot be empty."; continue; }
    read -rsp "  ${BOLD}Confirm password:${NC}        " AUTH_CONFIRM; echo ""
    [[ "$AUTH_PASS" == "$AUTH_CONFIRM" ]] && { ok "Authentication password confirmed."; break; }
    err "Passwords do not match — try again."
done

echo ""

# Obfuscation (optional)
read -rp "  ${BOLD}Enable Salamander obfuscation layer?${NC} (y/n) [recommended]: " OBF_CHOICE
OBF_ENABLED=false
OBF_PASS=""

if [[ "${OBF_CHOICE,,}" == "y" ]]; then
    OBF_ENABLED=true
    echo ""
    while true; do
        read -rsp "  ${BOLD}Obfuscation password:${NC}        " OBF_PASS; echo ""
        [[ -z "$OBF_PASS" ]] && { err "Obfuscation password cannot be empty."; continue; }
        read -rsp "  ${BOLD}Confirm obfuscation password:${NC} " OBF_CONFIRM; echo ""
        [[ "$OBF_PASS" == "$OBF_CONFIRM" ]] && { ok "Obfuscation password confirmed."; break; }
        err "Passwords do not match — try again."
    done
else
    ok "Obfuscation skipped."
fi

# ════════════════════════════════════════════════════════════════
# STEP 6 — Write server config.yaml
# ════════════════════════════════════════════════════════════════
step "6/9 — Writing server config.yaml"

if $OBF_ENABLED; then
    cat > /etc/hysteria/config.yaml <<EOF
listen: :443

tls:
  cert: /etc/hysteria/server.crt
  key: /etc/hysteria/server.key

auth:
  type: password
  password: "${AUTH_PASS}"

masquerade:
  type: proxy
  proxy:
    url: https://www.bing.com
    rewriteHost: true

obfs:
  type: salamander
  salamander:
    password: "${OBF_PASS}"
EOF
else
    cat > /etc/hysteria/config.yaml <<EOF
listen: :443

tls:
  cert: /etc/hysteria/server.crt
  key: /etc/hysteria/server.key

auth:
  type: password
  password: "${AUTH_PASS}"

masquerade:
  type: proxy
  proxy:
    url: https://www.bing.com
    rewriteHost: true
EOF
fi
ok "Server config written to /etc/hysteria/config.yaml."

# ════════════════════════════════════════════════════════════════
# STEP 7 — Systemd service
# ════════════════════════════════════════════════════════════════
step "7/9 — Creating systemd service"
cat > /etc/systemd/system/hysteria-server.service <<EOF
[Unit]
Description=Hysteria Server Service (config.yaml)
After=network.target

[Service]
Type=simple
ExecStart=/usr/local/bin/hysteria server --config /etc/hysteria/config.yaml
WorkingDirectory=~
User=root
Group=root
Restart=on-failure
RestartSec=10
Environment=HYSTERIA_LOG_LEVEL=info
CapabilityBoundingSet=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
AmbientCapabilities=CAP_NET_ADMIN CAP_NET_BIND_SERVICE CAP_NET_RAW
NoNewPrivileges=true

[Install]
WantedBy=multi-user.target
EOF
systemctl daemon-reload
ok "Systemd service file created."

# ════════════════════════════════════════════════════════════════
# STEP 8 — Port hopping via iptables (UDP 20000–50000 → 443)
# ════════════════════════════════════════════════════════════════
step "8/9 — Configuring UDP port hopping (20000–50000 → 443)"
iptables -t nat -A PREROUTING -p udp --dport 20000:50000 -j REDIRECT --to-ports 443
apt-get install -y iptables-persistent
netfilter-persistent save
ok "Port hopping rules applied and persisted across reboots."

# ════════════════════════════════════════════════════════════════
# STEP 9 — Start service & health check
# ════════════════════════════════════════════════════════════════
step "9/9 — Starting Hysteria server"
systemctl enable --now hysteria-server
sleep 2

if ! systemctl is-active --quiet hysteria-server; then
    err "Service failed to start! Check logs below:"
    journalctl -xe -u hysteria-server --no-pager -n 30
    exit 1
fi
ok "Hysteria server is active and running."

# ════════════════════════════════════════════════════════════════
# OUTPUT — Detect server IP & generate client files
# ════════════════════════════════════════════════════════════════
step "Generating client configuration files..."

# Detect public IP
SERVER_IP=$(curl -s --max-time 5 https://api.ipify.org \
    || curl -s --max-time 5 https://ifconfig.me \
    || curl -s --max-time 5 https://icanhazip.com \
    || hostname -I | awk '{print $1}')

CRT_CONTENT=$(cat /etc/hysteria/server.crt)

# ── cert-info.txt ────────────────────────────────────────────
cat > /root/cert-info.txt <<EOF
════════════════════════════════════════════════════════════
  Hysteria2 Certificate Info — VPS Proxy Setup by Ghassan
════════════════════════════════════════════════════════════

Server IP  : ${SERVER_IP}
Generated  : $(date)

──────────────────────────────────────────────────────────
[1]  pinSHA256 Fingerprint  (PC / Desktop clients)
──────────────────────────────────────────────────────────
${FINGERPRINT}

──────────────────────────────────────────────────────────
[2]  Full Certificate PEM  (Android / Mobile clients)
──────────────────────────────────────────────────────────
${CRT_CONTENT}
EOF

ok "Certificate info saved → /root/cert-info.txt"

# ── client-config.yaml ──────────────────────────────────────
if $OBF_ENABLED; then
    cat > /root/client-config.yaml <<EOF
# ════════════════════════════════════════════════════════════
#  Hysteria2 Client Config — VPS Proxy Setup by Ghassan
# ════════════════════════════════════════════════════════════

server: ${SERVER_IP}:443,20000-50000

auth: "${AUTH_PASS}"

transport:
  type: udp
  udp:
    hopInterval: 10s

tls:
  sni: www.bing.com
  insecure: true
  pinSHA256: ${FINGERPRINT}

obfs:
  type: salamander
  salamander:
    password: "${OBF_PASS}"

# ── Local Proxy Ports ────────────────────────────────────────
socks5:
  listen: 127.0.0.1:1080

http:
  listen: 127.0.0.1:8080

# ── Bandwidth hints ──────────────────────────────────────────
bandwidth:
  up: 20 mbps
  down: 100 mbps
EOF
else
    cat > /root/client-config.yaml <<EOF
# ════════════════════════════════════════════════════════════
#  Hysteria2 Client Config — VPS Proxy Setup by Ghassan
# ════════════════════════════════════════════════════════════

server: ${SERVER_IP}:443,20000-50000

auth: "${AUTH_PASS}"

transport:
  type: udp
  udp:
    hopInterval: 10s

tls:
  sni: www.bing.com
  insecure: true
  pinSHA256: ${FINGERPRINT}

# ── Local Proxy Ports ────────────────────────────────────────
socks5:
  listen: 127.0.0.1:1080

http:
  listen: 127.0.0.1:8080

# ── Bandwidth hints ──────────────────────────────────────────
bandwidth:
  up: 20 mbps
  down: 100 mbps
EOF
fi

ok "Client config saved → /root/client-config.yaml"

# ════════════════════════════════════════════════════════════════
# FINAL SUMMARY
# ════════════════════════════════════════════════════════════════
echo ""
echo -e "${CYAN}${BOLD}"
echo "  ╔══════════════════════════════════════════════════════════╗"
echo "  ║              ✅  Setup Complete!                        ║"
echo "  ╚══════════════════════════════════════════════════════════╝"
echo -e "${NC}"
divider
printf "  ${BOLD}%-20s${NC} %s\n" "Server IP:"    "${SERVER_IP}"
printf "  ${BOLD}%-20s${NC} %s\n" "Port:"         "443  (+UDP hop 20000–50000)"
printf "  ${BOLD}%-20s${NC} %s\n" "Auth Password:" "${AUTH_PASS}"
if $OBF_ENABLED; then
    printf "  ${BOLD}%-20s${NC} %s\n" "Obfs Password:" "${OBF_PASS}"
else
    printf "  ${BOLD}%-20s${NC} %s\n" "Obfuscation:"  "Disabled"
fi
printf "  ${BOLD}%-20s${NC} %s\n" "Fingerprint:" "${FINGERPRINT}"
divider
echo ""
echo -e "  ${BOLD}📄 Files saved in /root/ :${NC}"
echo -e "     ${CYAN}cert-info.txt${NC}        — SHA256 fingerprint + full PEM certificate"
echo -e "     ${CYAN}client-config.yaml${NC}   — ready-to-use client config (copy to your device)"
echo ""
echo -e "  ${BOLD}🔧 Useful commands:${NC}"
echo -e "     ${YELLOW}systemctl status hysteria-server${NC}   — service health"
echo -e "     ${YELLOW}journalctl -fu hysteria-server${NC}     — live logs"
echo -e "     ${YELLOW}cat /root/cert-info.txt${NC}            — view certs & fingerprint"
echo -e "     ${YELLOW}cat /root/client-config.yaml${NC}       — view client config"
echo ""
