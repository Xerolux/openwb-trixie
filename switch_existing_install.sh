#!/bin/bash
# ============================================================================
# openwb-trixie: bestehende openWB-Installation umstellen
# ============================================================================
# Für Systeme, auf denen openWB schon läuft: Installiert nur den Boot-Service
# (+ Laufzeit-Bibliothek), den Post-Update-Hook und wählt Patches - ohne die
# System-Schritte des Installers (apt upgrade, Locale/Zeitzone, GPIO, PHP) und
# ohne Neustart. Das ist derselbe Mechanismus, den install.sh bei Schritt 8
# einrichtet; installationen älterer openwb-trixie-Versionen (/opt/openwb-venv)
# räumt der Boot-Service beim ersten Lauf automatisch auf.
#
#   bash switch_existing_install.sh                 # Boot-Service + Hook
#   bash switch_existing_install.sh PATCH-ID ...    # zusätzlich diese Patches aktivieren
#   bash switch_existing_install.sh force-secondary-update no-reboot-on-update
#
# Als Benutzer openwb ausführen (NOPASSWD-sudo). Patch-IDs: siehe "Id:" in
# patches/*.sh. Danach openwb2 neu starten oder neu booten:
#   sudo systemctl restart openwb2
# ============================================================================

set -Ee -o pipefail

OPENWB_USER="${OPENWB_USER:-openwb}"
REPO_DIR="/home/$OPENWB_USER/openwb-trixie"
OPENWB_DIR="${OPENWB_DIR:-/var/www/html/openWB}"
PATCH_DIR="/opt/openwb-patches"
PATCH_CONF="$PATCH_DIR/enabled.conf"

BLUE='\033[0;34m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'
log()         { echo -e "${BLUE}[switch]${NC} $*"; }
log_success() { echo -e "${GREEN}[switch] OK${NC} $*"; }
log_warning() { echo -e "${YELLOW}[switch] WARN${NC} $*"; }
log_error()   { echo -e "${RED}[switch] FEHLER${NC} $*" >&2; }

if [ "$(id -un)" != "$OPENWB_USER" ]; then
    log_error "Bitte als Benutzer '$OPENWB_USER' ausführen (nicht $(id -un))."
    exit 1
fi
if [ ! -d "$OPENWB_DIR/web" ]; then
    log_error "Keine openWB-Installation unter $OPENWB_DIR - bitte den Installer nutzen."
    exit 1
fi
if ! sudo -n true 2>/dev/null; then
    log_error "sudo ohne Passwort ist für '$OPENWB_USER' nicht möglich."
    exit 1
fi

echo "### 1) Repository"
if [ -d "$REPO_DIR/.git" ]; then
    git -C "$REPO_DIR" pull -q --ff-only
    log_success "Repository aktualisiert: $(git -C "$REPO_DIR" log -1 --format=%h)"
else
    git clone -q https://github.com/Xerolux/openwb-trixie.git "$REPO_DIR"
    log_success "Repository geklont: $(git -C "$REPO_DIR" log -1 --format=%h)"
fi

echo "### 2) Boot-Service (identisch zu install.sh)"
sudo mkdir -p /opt/openwb-trixie/lib
sudo install -m 755 "$REPO_DIR/openwb-trixie-boot.sh" /opt/openwb-trixie/boot.sh
sudo install -m 644 "$REPO_DIR/lib/openwb-runtime.sh" /opt/openwb-trixie/lib/openwb-runtime.sh
sudo rm -f /opt/openwb-trixie-boot.sh   # alter Installationspfad
sudo tee /etc/systemd/system/openwb-trixie-boot.service > /dev/null <<'EOF'
[Unit]
Description=OpenWB Trixie Boot Patches
Before=openwb2.service
After=network-online.target
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/opt/openwb-trixie/boot.sh
RemainAfterExit=yes

[Install]
WantedBy=multi-user.target
EOF
sudo systemctl daemon-reload
sudo systemctl enable openwb-trixie-boot.service >/dev/null 2>&1
log_success "Boot-Service installiert und aktiviert (läuft vor openwb2)"

echo "### 3) Patches"
sudo mkdir -p "$PATCH_DIR"
sudo touch "$PATCH_CONF"
sudo chown -R "$OPENWB_USER:$OPENWB_USER" "$PATCH_DIR"
if [ $# -gt 0 ]; then
    for pid in "$@"; do
        if ! grep -q -m1 "^# Id: *$pid\$" "$REPO_DIR"/patches/*.sh 2>/dev/null; then
            log_error "Unbekannte Patch-ID '$pid' - verfügbar: $(grep -h -m1 '^# Id:' "$REPO_DIR"/patches/*.sh | sed 's/^# Id: *//' | tr '\n' ' ')"
            exit 1
        fi
        if ! grep -qx "$pid" "$PATCH_CONF"; then
            echo "$pid" >> "$PATCH_CONF"
            log "Patch aktiviert: $pid"
        fi
    done
else
    log "keine neuen Patches (aktiv: $(tr '\n' ' ' < "$PATCH_CONF"))"
fi

echo "### 4) Post-Update-Hook (manueller Weg nach Updates)"
sudo install -m 755 "$REPO_DIR/openwb_post_update_hook.sh" "$OPENWB_DIR/data/config/post-update.sh"
log_success "Hook: $OPENWB_DIR/data/config/post-update.sh"

echo "### 5) Boot-Skript einmal ausführen (läuft sonst vor jedem openwb2-Start)"
sudo /opt/openwb-trixie/boot.sh

echo "### 6) mosquitto_local prüfen"
if [ -f /etc/systemd/system/mosquitto_local.service ]; then
    sudo systemctl restart mosquitto_local
    sleep 3
    state=$(systemctl is-active mosquitto_local 2>/dev/null || true)
    if [ "$state" = active ]; then
        log_success "mosquitto_local (native Unit) aktiv"
    else
        log_warning "mosquitto_local ist '$state' - Prüfen: journalctl -u mosquitto_local -n 20"
    fi
fi

echo
log_success "fertig. openwb2 lädt gepatchten Code erst beim nächsten Start:"
echo "  sudo systemctl restart openwb2"
echo "  journalctl -u openwb-trixie-boot --no-pager      # Log des Boot-Services"
