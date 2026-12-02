#!/bin/bash

# ============================================================================
# OpenWB Trixie Installer - Ein Script für alles
# ============================================================================
# Für FRISCHE Debian Trixie Installationen (kein Bookworm-Upgrade!)
#
# Verwendung:
#   bash <(curl -fsSL -H "Cache-Control: no-cache" \
#     https://raw.githubusercontent.com/Xerolux/openwb-trixie/main/install.sh)
#
#   Oder mit Option:
#   ./install.sh --install        System vorbereiten + openWB (eigenes venv)
#   ./install.sh --patches        Feature-Patches verwalten
#   ./install.sh --status         Status anzeigen
#   ./install.sh --diagnose       Diagnose-Archiv erstellen
#   ./install.sh --diagnose-upload Diagnose-Archiv erstellen + zu paste.blueml.eu hochladen
#   ./install.sh --dry-run        Nur anzeigen, nichts ändern
#   ./install.sh --help           Hilfe anzeigen
#
# Getestet auf: x86_64, ARM64, ARM32, Proxmox, Raspberry Pi
#
# Python: openWB bringt seit Dezember 2025 sein eigenes venv mit
# (runs/run_python.sh). Dieser Installer legt KEIN eigenes venv mehr an und
# kompiliert kein Python. Er sorgt nur dafür, dass das openWB-venv gebaut
# werden kann (64-bit Raspberry Pi: lokales RPi.GPIO-Wheel) und reappliziert
# die aktivierten Patches vor jedem Start von openwb2.
# ============================================================================

set -Ee -o pipefail

INSTALLER_VERSION="2026-12-02"
BUILD_ID="2026-12-02"

# ============================================================================
# Argumente parsen
# ============================================================================
MODE="${MODE:-}"
NONINTERACTIVE="${NONINTERACTIVE:-0}"
DRY_RUN="${DRY_RUN:-0}"
DIAG_UPLOAD_CONSENT="${DIAG_UPLOAD_CONSENT:-0}"
PASTE_UPLOAD_URL="${PASTE_UPLOAD_URL:-https://paste.blueml.eu}"
_GH_BASE="https://raw.githubusercontent.com/Xerolux/openwb-trixie/main"
LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)/lib"
if [ ! -d "$LIB_DIR" ] || [ ! -f "$LIB_DIR/menu.sh" ]; then
    LIB_DIR="$(mktemp -d)/lib"
    mkdir -p "$LIB_DIR"
    for _lib in menu.sh openwb-runtime.sh diagnostics.sh preflight.sh bubbletea_menu.go go.mod; do
        curl -fsSL "${_GH_BASE}/lib/${_lib}" -o "${LIB_DIR}/${_lib}" 2>/dev/null || true
    done
fi

while [[ $# -gt 0 ]]; do
    case $1 in
        --install|-i|--venv|-v)
            # --venv / -v: alter Name, bleibt als Alias erhalten
            MODE="install"
            shift
            ;;
        --python39|--legacy|-l|--python314|--latest|-p)
            echo "Diese Option ist entfallen: openWB bringt seit Dezember 2025 sein"
            echo "eigenes venv mit (runs/run_python.sh). Es wird kein Python mehr"
            echo "kompiliert und kein eigenes venv mehr angelegt."
            echo "Bitte nutzen:  ./install.sh --install"
            exit 2
            ;;
        --patches)
            MODE="patches"
            shift
            ;;
        --status|-s)
            MODE="status"
            shift
            ;;
        --diagnose|--diag|-d)
            MODE="diagnose"
            shift
            ;;
        --diagnose-upload|--diag-upload)
            MODE="diagnose_upload"
            shift
            ;;
        --non-interactive|-n)
            NONINTERACTIVE=1
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --help|-h)
            cat <<'EOF'
OpenWB Trixie Installer

Nutzung:
  ./install.sh [OPTION]

Optionen:
  --install, -i, --venv  Installation: System vorbereiten + openWB mit eigenem venv
  --patches              Feature-Patches verwalten
  --status, -s           Systemstatus anzeigen
  --diagnose, -d         Diagnose-Archiv erzeugen
  --diagnose-upload      Diagnose-Archiv erzeugen und hochladen (mit Hinweis)
  --non-interactive, -n  Ohne Menü starten
  --dry-run              Aktionen nur anzeigen, nicht ausführen
  --help, -h             Diese Hilfe anzeigen
EOF
            exit 0
            ;;
        *)
            echo "Unbekannte Option: $1"
            echo "Nutze --help für Hilfe"
            exit 1
            ;;
    esac
done

# ============================================================================
# Farben und Logging
# ============================================================================
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m'

log()       { echo -e "${BLUE}[$(date +'%H:%M:%S')]${NC} $1"; }
log_success() { echo -e "${GREEN}[$(date +'%H:%M:%S')] OK${NC} $1"; }
log_warning() { echo -e "${YELLOW}[$(date +'%H:%M:%S')] WARN${NC} $1"; }
log_error()   { echo -e "${RED}[$(date +'%H:%M:%S')] FEHLER${NC} $1"; }
log_step()    { echo -e "\n${CYAN}━━━ $1 ━━━${NC}\n"; }
log_dryrun()  { echo -e "${YELLOW}[$(date +'%H:%M:%S')] DRYRUN${NC} $1"; }

run_cmd() {
    if [ "${DRY_RUN:-0}" = "1" ]; then
        log_dryrun "$*"
        return 0
    fi
    "$@"
}

run_step() {
    local step_title="$1"
    shift
    log_step "$step_title"
    # Dry-Run: Schritt nur anzeigen. Ohne diesen Wächter würden im Dry-Run
    # z.B. Benutzer, Zeitzone/Locale oder Pakete real geändert.
    if [ "${DRY_RUN:-0}" = "1" ]; then
        log_dryrun "Schritt würde ausgeführt: $*"
        return 0
    fi
    local start_ts end_ts elapsed
    start_ts=$(date +%s)
    "$@"
    end_ts=$(date +%s)
    elapsed=$((end_ts - start_ts))
    log_success "$step_title abgeschlossen in ${elapsed}s"
}

# Diagnose-Funktionen auslagern (Wartbarkeit)
if [ -f "$LIB_DIR/diagnostics.sh" ]; then
    # shellcheck disable=SC1090
    source "$LIB_DIR/diagnostics.sh"
fi
if [ -f "$LIB_DIR/preflight.sh" ]; then
    # shellcheck disable=SC1090
    source "$LIB_DIR/preflight.sh"
fi
if [ -f "$LIB_DIR/menu.sh" ]; then
    # shellcheck disable=SC1090
    source "$LIB_DIR/menu.sh"
fi
if [ -f "$LIB_DIR/openwb-runtime.sh" ]; then
    # shellcheck disable=SC1090
    source "$LIB_DIR/openwb-runtime.sh"
fi

on_error() {
    local exit_code="$1"
    local line_no="$2"
    local cmd="$3"
    log_error "Zeile $line_no: $cmd (Exit: $exit_code)"
}
trap 'on_error $? $LINENO "$BASH_COMMAND"' ERR

# ============================================================================
# Konfiguration
# ============================================================================
OPENWB_USER="openwb"
OPENWB_DIR="/var/www/html/openWB"
PATCH_DIR="/opt/openwb-patches"
PATCH_CONF="$PATCH_DIR/enabled.conf"
TOOL_DIR="/opt/openwb-tools"
TOOL_CONF="$TOOL_DIR/enabled.conf"
if _src_dir="$(dirname "${BASH_SOURCE[0]}" 2>/dev/null)" && _tgt="$(cd "$_src_dir" 2>/dev/null && pwd)"; then
    SCRIPT_DIR="$_tgt"
else
    SCRIPT_DIR="$HOME"
fi
REPO_DIR="/home/$OPENWB_USER/openwb-trixie"
OPENWB_TRIXIE_URL="${OPENWB_TRIXIE_URL:-https://raw.githubusercontent.com/Xerolux/openwb-trixie/main/install.sh}"

# ============================================================================
# Hilfsfunktionen: Plattform-Erkennung
# ============================================================================
is_arm_arch() {
    case "$(uname -m 2>/dev/null || true)" in
        arm*|aarch64) return 0 ;;
        *) return 1 ;;
    esac
}

is_raspberry_pi() {
    local model=""
    if [ -r /proc/device-tree/model ]; then
        model=$(tr -d '\000' < /proc/device-tree/model)
    elif [ -r /sys/firmware/devicetree/base/model ]; then
        model=$(tr -d '\000' < /sys/firmware/devicetree/base/model)
    fi
    printf '%s\n' "$model" | grep -qi "raspberry pi"
}

is_trixie() {
    if [ -r /etc/os-release ]; then
        . /etc/os-release
        if [ "${VERSION_CODENAME:-}" = "trixie" ] || printf '%s\n' "${VERSION:-}" | grep -qi 'trixie'; then
            return 0
        fi
    fi
    if command -v lsb_release >/dev/null 2>&1; then
        lsb_release -c 2>/dev/null | grep -q "trixie"
        return $?
    fi
    return 1
}

detect_php_version() {
    local v
    if command -v php >/dev/null 2>&1; then
        v=$(php -r 'echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;' 2>/dev/null)
        [ -n "$v" ] && echo "$v" && return
    fi
    for v in 8.4 8.3 8.2; do
        [ -d "/etc/php/$v" ] && echo "$v" && return
    done
    echo "8.4"
}

ensure_free_space_mb() {
    local min_mb="$1"
    local avail_mb
    avail_mb=$(df -Pm / | awk 'NR==2 {print $4}')
    if [ -n "$avail_mb" ] && [ "$avail_mb" -lt "$min_mb" ]; then
        log_error "Nur ${avail_mb} MB frei auf / (mindestens ${min_mb} MB benötigt)"
        exit 1
    fi
}

# ============================================================================
# Hilfsfunktionen: System-Konfiguration
# ============================================================================
ensure_openwb_user() {
    local user_groups home_existed=false
    if id "$OPENWB_USER" >/dev/null 2>&1; then
        log "Benutzer '$OPENWB_USER' existiert"
    else
        log "Erstelle Benutzer '$OPENWB_USER'..."
        # Das Home-Verzeichnis existiert schon, wenn das Repo vorher dorthin geklont wurde.
        [ -d "/home/$OPENWB_USER" ] && home_existed=true
        sudo useradd -m -s /bin/bash "$OPENWB_USER"
        if $home_existed; then
            # useradd überspringt dann die Skel-Dateien (.profile, .bashrc) -> nachtragen
            sudo cp -rn /etc/skel/. "/home/$OPENWB_USER/" 2>/dev/null || true
            sudo chown -R "$OPENWB_USER:$OPENWB_USER" "/home/$OPENWB_USER"
        fi
    fi
    user_groups="$(id -nG "$OPENWB_USER" 2>/dev/null || true)"
    if ! printf '%s\n' "$user_groups" | grep -qw sudo; then
        sudo usermod -aG sudo "$OPENWB_USER"
    fi
    if ! printf '%s\n' "$user_groups" | grep -qw gpio; then
        sudo groupadd gpio 2>/dev/null || true
        sudo usermod -aG gpio "$OPENWB_USER" 2>/dev/null || true
    fi
    local sudoers_file="/etc/sudoers.d/openwb-nopasswd"
    if [ ! -f "$sudoers_file" ]; then
        echo "$OPENWB_USER ALL=(ALL) NOPASSWD: ALL" | sudo tee "$sudoers_file" >/dev/null
        sudo chmod 440 "$sudoers_file"
        log "NOPASSWD sudo für '$OPENWB_USER' eingerichtet"
    fi
    if ! sudo passwd -S "$OPENWB_USER" 2>/dev/null | grep -q "P "; then
        # Ein Terminal muss sich wirklich öffnen lassen: "/dev/tty" ist für root immer
        # "lesbar", auch ohne steuerndes Terminal (nohup, ssh ohne -t) - vorher starb
        # der Installer hier mit "passwd < /dev/tty".
        local have_tty=false
        if [ -t 0 ]; then
            have_tty=true
        elif ( : < /dev/tty ) 2>/dev/null; then
            have_tty=true
        fi
        if $have_tty; then
            echo ""
            log_warning "Bitte Passwort für Benutzer '$OPENWB_USER' vergeben:"
            sudo passwd "$OPENWB_USER" < /dev/tty
        else
            log_warning "Kein Terminal - Passwort für '$OPENWB_USER' nicht gesetzt. Später setzen mit: sudo passwd $OPENWB_USER"
        fi
    fi
}

ensure_openwb_password_for_sudo() {
    if sudo -H -u "$OPENWB_USER" sudo -n true >/dev/null 2>&1; then
        log "Sudo für '$OPENWB_USER' funktioniert bereits ohne Passwortabfrage"
        return 0
    fi

    if [ ! -t 0 ] && [ ! -r /dev/tty ]; then
        log_error "Kein interaktives Terminal gefunden."
        log_error "Bitte setze manuell ein Passwort: sudo passwd $OPENWB_USER"
        exit 1
    fi

    echo ""
    log_warning "Bitte jetzt ein Passwort für den Benutzer '$OPENWB_USER' vergeben."
    log "Eingabe startet mit: sudo passwd $OPENWB_USER"
    sudo passwd "$OPENWB_USER" < /dev/tty
    log_success "Passwort für '$OPENWB_USER' wurde gesetzt"
}

run_as_openwb_user() {
    if [ "${OPENWB_RUN_AS_USER:-0}" = "1" ]; then
        return 0
    fi
    ensure_openwb_user

    if [ "$(id -u)" = "0" ]; then
        export OPENWB_RUN_AS_USER=1
        log "Installer läuft als root - überspringe Benutzerwechsel"
        return 0
    fi

    if [ "$(id -un)" = "$OPENWB_USER" ]; then
        export OPENWB_RUN_AS_USER=1
        return 0
    fi

    local tmp="/tmp/openwb-trixie-install-$$.sh"
    case "$0" in
        /dev/fd/*|/proc/*)
            curl -fsSL -H "Cache-Control: no-cache" -H "Pragma: no-cache" \
                "${OPENWB_TRIXIE_URL}?_=$(date +%s)" -o "$tmp"
            ;;
        *)
            if [ -f "$0" ] && [ -r "$0" ]; then
                cp "$0" "$tmp"
            else
                curl -fsSL -H "Cache-Control: no-cache" -H "Pragma: no-cache" \
                    "${OPENWB_TRIXIE_URL}?_=$(date +%s)" -o "$tmp"
            fi
            ;;
    esac
    chmod a+r "$tmp"
    trap 'rm -f "$tmp"' EXIT
    ensure_openwb_password_for_sudo
    log "Starte Installer als Benutzer '$OPENWB_USER'..."
    exec sudo -H -u "$OPENWB_USER" env OPENWB_RUN_AS_USER=1 MODE="$MODE" bash "$tmp" "$@"
}

recover_dpkg_if_needed() {
    if sudo test -n "$(sudo find /var/lib/dpkg/updates -maxdepth 1 -type f 2>/dev/null)"; then
        log_warning "Unvollständiger dpkg-Status, repariere..."
        sudo DEBIAN_FRONTEND=noninteractive dpkg --configure -a
    fi
}

configure_german_defaults() {
    log "Setze deutsche Standards (Zeitzone/Locale/Tastatur)..."
    sudo timedatectl set-timezone Europe/Berlin 2>/dev/null || sudo ln -sf /usr/share/zoneinfo/Europe/Berlin /etc/localtime
    sudo sh -c 'echo "Europe/Berlin" > /etc/timezone'
    sudo DEBIAN_FRONTEND=noninteractive apt install -y locales keyboard-configuration console-setup tzdata
    if ! grep -q '^de_DE.UTF-8 UTF-8$' /etc/locale.gen; then
        echo 'de_DE.UTF-8 UTF-8' | sudo tee -a /etc/locale.gen > /dev/null
    fi
    sudo locale-gen de_DE.UTF-8
    sudo update-locale LANG=de_DE.UTF-8 LC_ALL=de_DE.UTF-8
    {
        echo 'keyboard-configuration keyboard-configuration/layoutcode select de'
        echo 'keyboard-configuration keyboard-configuration/modelcode select pc105'
    } | sudo debconf-set-selections
    sudo DEBIAN_FRONTEND=noninteractive dpkg-reconfigure keyboard-configuration 2>/dev/null || true
    sudo setupcon -k 2>/dev/null || true
}

configure_gpio() {
    if ! is_arm_arch || ! is_raspberry_pi; then
        log "Kein Raspberry Pi - GPIO-Konfiguration übersprungen"
        return 0
    fi

    local config_txt=""
    if [ -f "/boot/firmware/config.txt" ]; then
        config_txt="/boot/firmware/config.txt"
    elif [ -f "/boot/config.txt" ]; then
        config_txt="/boot/config.txt"
    fi

    if [ -z "$config_txt" ]; then
        log_warning "config.txt nicht gefunden"
        return 0
    fi

    log "Konfiguriere GPIO ($config_txt)..."
    sudo cp "$config_txt" "${config_txt}.backup.$(date +%Y%m%d_%H%M%S)"
    sudo sed -i 's/dtparam=audio=on/dtparam=audio=off/g' "$config_txt"
    sudo sed -i 's/^dtoverlay=vc4-kms-v3d/#dtoverlay=vc4-kms-v3d/g' "$config_txt"

    if ! grep -q "# openwb - begin" "$config_txt"; then
        sudo tee -a "$config_txt" > /dev/null << 'EOF'
# openwb - begin
# openwb-version:4
# Do not edit this section! We need begin/end and version for proper updates!
[all]
gpio=4,5,7,11,17,22,23,24,25,26,27=op,dl
gpio=6,8,9,10,12,13,16,21=ip,pu
[cm4]
gpio=22=op,dh
[all]
dtoverlay=disable-bt
enable_uart=1
avoid_warnings=1
# openwb - end
EOF
        log_success "GPIO-Konfiguration hinzugefügt"
    else
        log "GPIO-Konfiguration bereits vorhanden"
    fi
}

configure_php() {
    local php_ver
    php_ver=$(detect_php_version)
    log "Konfiguriere PHP $php_ver (Upload-Limits 300M)..."
    sudo mkdir -p "/etc/php/$php_ver/apache2/conf.d/" 2>/dev/null || true
    printf 'upload_max_filesize = 300M\npost_max_size = 300M\n' | sudo tee "/etc/php/$php_ver/apache2/conf.d/20-uploadlimit.ini" > /dev/null
}

ensure_mosquitto_local_unit() {
    if [ -f "/etc/systemd/system/mosquitto_local.service" ]; then
        return 0
    fi

    if [ ! -f "/etc/mosquitto/mosquitto_local.conf" ]; then
        sudo tee /etc/mosquitto/mosquitto_local.conf > /dev/null <<'CONFEOF'
listener 1885 127.0.0.1
allow_anonymous true
max_keepalive 600
CONFEOF
    fi

    log "Erstelle mosquitto_local systemd Unit..."
    sudo tee /etc/systemd/system/mosquitto_local.service > /dev/null <<'EOF'
[Unit]
Description=Mosquitto Local Instance (openWB)
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=/usr/sbin/mosquitto -c /etc/mosquitto/mosquitto_local.conf
Restart=on-failure

[Install]
WantedBy=multi-user.target
EOF
    sudo systemctl daemon-reload
    sudo systemctl enable mosquitto_local >/dev/null 2>&1 || true
    sudo systemctl mask mosquitto_local-sysv 2>/dev/null || true
}

# ============================================================================
# Python: openWB-eigenes venv
# ============================================================================
# openWB baut sein venv selbst (runs/setup_python_venv.sh, gestartet von
# atreboot.sh und vom openWB-Installer) und startet alles über runs/run_python.sh.
# Wir legen kein eigenes venv an und patchen keine Unit-Dateien. Wir stellen nur
# sicher, dass das openWB-venv gebaut werden kann: openWB installiert mit
# "--only-binary=:all:", und RPi.GPIO hat für 64-bit Raspberry Pi kein Wheel
# (PyPI: nur Quellcode, piwheels: nur 32-bit). Das Wheel wird lokal gebaut und
# über find-links in /etc/pip.conf bereitgestellt (lib/openwb-runtime.sh).
do_python_env() {
    if [ "${DRY_RUN:-0}" = "1" ]; then
        log_dryrun "Lokale Wheels für das openWB-venv bereitstellen (nur 64-bit Raspberry Pi)"
        return 0
    fi
    if ! ot_ensure_wheels; then
        log_error "Python-Umgebung konnte nicht vorbereitet werden"
        exit 1
    fi
    log_success "Python-Umgebung: openWB erstellt sein venv mit $(/usr/bin/python3 --version 2>&1 | awk '{print $2}')"
}

# ============================================================================
# OpenWB Installation
# ============================================================================
do_openwb_install() {
    log_step "OpenWB Installation"

    # gleiche Prüfung wie der offizielle Installer
    if [ -d "$OPENWB_DIR/web" ]; then
        log "OpenWB bereits installiert, überspringe"
        return 0
    fi

    ensure_free_space_mb 2500
    sudo mkdir -p /var/www/html
    sudo chown root:root /var/www /var/www/html 2>/dev/null || true

    local tmp_dir install_script packages_script
    tmp_dir=$(mktemp -d)
    install_script="$tmp_dir/openwb-install.sh"
    packages_script="$tmp_dir/install_packages.sh"
    # shellcheck disable=SC2064
    trap 'rm -rf "$tmp_dir"' RETURN

    log "Lade OpenWB Installer..."
    curl -fsSL https://raw.githubusercontent.com/openWB/core/master/openwb-install.sh -o "$install_script"
    curl -fsSL https://raw.githubusercontent.com/openWB/core/master/runs/install_packages.sh -o "$packages_script"

    # Upstream-Skripte nur robuster machen (unattended, idempotent) - am Python
    # wird nichts mehr geändert: der Installer baut das openWB-venv selbst.
    sed -i \
        -e 's|sudo apt-get -q update|sudo DEBIAN_FRONTEND=noninteractive apt-get -q update|g' \
        -e 's|sudo apt-get -q -y install|sudo DEBIAN_FRONTEND=noninteractive apt-get -q -y -o Dpkg::Options::=--force-confdef -o Dpkg::Options::=--force-confold install|g' \
        "$packages_script"

    sed -i \
        -e "s@curl -s \"https://raw.githubusercontent.com/openWB/core/master/runs/install_packages.sh\" | bash -s@bash \"$packages_script\"@g" \
        -e 's@mkdir "$OPENWBBASEDIR"@mkdir -p "$OPENWBBASEDIR"@g' \
        -e 's@^/usr/sbin/groupadd "\$OPENWB_GROUP"$@/usr/sbin/groupadd "$OPENWB_GROUP" || true@g' \
        -e 's@^/usr/sbin/useradd "\$OPENWB_USER" -g "\$OPENWB_GROUP" --create-home$@/usr/sbin/useradd "$OPENWB_USER" -g "$OPENWB_GROUP" --create-home || true@g' \
        -e 's@^ln -s "\${OPENWBBASEDIR}/data/config/openwb2.service"@ln -sfn "${OPENWBBASEDIR}/data/config/openwb2.service"@g' \
        -e 's@^ln -s "\${OPENWBBASEDIR}/data/config/openwb-simpleAPI.service"@ln -sfn "${OPENWBBASEDIR}/data/config/openwb-simpleAPI.service"@g' \
        "$install_script"

    sed -i '2i set -Eeuo pipefail' "$install_script"
    # openwb2 erst starten, wenn Boot-Service und Patches stehen (unten)
    sed -i 's/^systemctl start openwb2/echo "openwb2 start deferred (trixie patching)"/g' "$install_script"
    sed -i '/sudo reboot/d' "$install_script"

    log "Führe OpenWB Installer aus (klont openWB, installiert Systempakete und"
    log "baut das openWB-venv - auf einem Raspberry Pi dauert das einige Minuten)..."
    if ! sudo DEBIAN_FRONTEND=noninteractive bash "$install_script"; then
        log_error "OpenWB Installer fehlgeschlagen - Ausgabe oben prüfen"
        exit 1
    fi
    log_success "OpenWB installiert"
}

# ============================================================================
# Runtime-Patches (ohne Python: openWB bringt sein eigenes venv mit)
# ============================================================================
do_runtime_patches() {
    if [ ! -d "$OPENWB_DIR" ]; then
        log_warning "OpenWB-Verzeichnis nicht gefunden, überspringe Runtime-Patches"
        return 0
    fi

    log_step "Runtime Patches"

    # mosquitto_local als native Unit (Trixie-SysV-Generator: forking/PIDFile)
    ensure_mosquitto_local_unit

    sudo systemctl daemon-reload
    log_success "Runtime Patches angewendet"
}

install_boot_service() {
    local boot_script="$SCRIPT_DIR/openwb-trixie-boot.sh"
    local runtime_lib="$SCRIPT_DIR/lib/openwb-runtime.sh"
    if [ ! -f "$boot_script" ] || [ ! -f "$runtime_lib" ]; then
        log_warning "Boot-Service-Dateien nicht gefunden in $SCRIPT_DIR"
        return 0
    fi

    # Skript + Bibliothek nach /opt (funktioniert auch ohne Repo-Klon)
    sudo mkdir -p /opt/openwb-trixie/lib
    sudo cp "$boot_script" /opt/openwb-trixie/boot.sh
    sudo chmod 755 /opt/openwb-trixie/boot.sh
    sudo cp "$runtime_lib" /opt/openwb-trixie/lib/openwb-runtime.sh
    sudo chmod 644 /opt/openwb-trixie/lib/openwb-runtime.sh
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
    log_success "Boot-Service installiert (läuft vor openwb2: Wheels, Patches)"
}

fix_openwb_homedir() {
    if [ -d "/home/$OPENWB_USER" ]; then
        sudo chown -R "$OPENWB_USER:$OPENWB_USER" "/home/$OPENWB_USER"
    fi
}

# ============================================================================
# Post-Update Hook installieren
# ============================================================================
do_post_update_hook() {
    log_step "Post-Update Hook"

    local hook_src="$SCRIPT_DIR/openwb_post_update_hook.sh"
    if [ ! -f "$hook_src" ]; then
        log_warning "post-update hook nicht gefunden: $hook_src"
        return 0
    fi

    sudo mkdir -p "$OPENWB_DIR/data/config"
    sudo cp "$hook_src" "$OPENWB_DIR/data/config/post-update.sh"
    sudo chmod +x "$OPENWB_DIR/data/config/post-update.sh"
    log_success "Post-Update Hook installiert"
}

# ============================================================================
# OpenWB Status MOTD installieren
# ============================================================================
install_motd() {
    log_step "OpenWB Status MOTD"

    local motd_src="$SCRIPT_DIR/lib/openwb-motd.sh"
    if [ ! -f "$motd_src" ]; then
        log_warning "MOTD Script nicht gefunden: $motd_src"
        return 0
    fi

    sudo cp "$motd_src" /usr/local/bin/openwb-status
    sudo chmod +x /usr/local/bin/openwb-status

    sudo mkdir -p /etc/profile.d
    sudo tee /etc/profile.d/openwb-motd.sh > /dev/null <<'PROFILE'
#!/bin/bash
# OpenWB Status beim Login anzeigen
if [ -x /usr/local/bin/openwb-status ] && [ -n "$SSH_CONNECTION$DISPLAY" ] || [ -t 0 ]; then
    /usr/local/bin/openwb-status 2>/dev/null || true
fi
PROFILE
    sudo chmod 755 /etc/profile.d/openwb-motd.sh

    log_success "OpenWB Status MOTD installiert"
}

# ============================================================================
# Feature-Patches (modular, update-sicher, einzeln an-/abwählbar)
# ============================================================================
PATCHES_SRC_DIR=""  # wird in main() auf das repo-Verzeichnis gesetzt

patches_discover() {
    local pdir="$1"
    local patches=()
    for f in "$pdir"/*.sh; do
        [ -f "$f" ] || continue
        local basename
        basename=$(basename "$f")
        patches+=("$basename")
    done
    printf '%s\n' "${patches[@]}" | sort
}

patch_get_field() {
    local file="$1" field="$2"
    grep -m1 "^# $field:" "$file" 2>/dev/null | sed "s/^# $field: *//"
}

patch_matches_arch() {
    local file="$1"
    local arch
    arch=$(patch_get_field "$file" "Arch")
    [ -z "$arch" ] && return 0

    case "$arch" in
        arm)  is_arm_arch ;;
        rpi)  is_arm_arch && is_raspberry_pi ;;
        x86)  ! is_arm_arch ;;
        *)    return 0 ;;
    esac
}

patches_load_enabled() {
    if [ ! -d "$PATCH_DIR" ]; then
        sudo mkdir -p "$PATCH_DIR"
        sudo chown "$(id -un):$(id -un)" "$PATCH_DIR" 2>/dev/null || true
    fi
    [ -f "$PATCH_CONF" ] || sudo touch "$PATCH_CONF"
    sudo chown "$(id -un):$(id -un)" "$PATCH_CONF" 2>/dev/null || true
}

patch_is_enabled() {
    local pid="$1"
    grep -qx "$pid" "$PATCH_CONF" 2>/dev/null
}

patch_enable() {
    local pid="$1"
    patches_load_enabled
    if ! patch_is_enabled "$pid"; then
        echo "$pid" >> "$PATCH_CONF"
    fi
}

patch_disable() {
    local pid="$1"
    [ -f "$PATCH_CONF" ] || return
    sed -i "/^${pid}$/d" "$PATCH_CONF"
}

patches_apply_enabled() {
    patches_load_enabled
    [ -s "$PATCH_CONF" ] || return 0

    log "Wende aktivierte Feature-Patches an..."
    while IFS= read -r pid; do
        [ -z "$pid" ] && continue
        local pfile=""
        for f in "$PATCHES_SRC_DIR"/patches/*.sh; do
            [ -f "$f" ] || continue
            if [ "$(patch_get_field "$f" "Id")" = "$pid" ]; then
                pfile="$f"
                break
            fi
        done
        if [ -z "$pfile" ]; then
            log_warning "Patch '$pid' nicht gefunden (überspringe)"
            continue
        fi
        export OPENWB_DIR
        source "$pfile"
        if patch_check; then
            log "  $pid: bereits aktiv"
        else
            if patch_apply; then
                log_success "  $pid: angewendet"
            else
                log_error "  $pid: FEHLER"
            fi
        fi
    done < "$PATCH_CONF"
}

whiptail_patches_menu() {
    if [ ! -d "$PATCHES_SRC_DIR/patches" ]; then
        whiptail --title "Fehler" --msgbox "patches/ Verzeichnis nicht gefunden.\nBitte Repository aktualisieren." 10 50
        return 1
    fi

    patches_load_enabled

    local args=()
    local patch_files=()

    while IFS= read -r pfile; do
        [ -z "$pfile" ] && continue
        local full="$PATCHES_SRC_DIR/patches/$pfile"
        patch_matches_arch "$full" || continue
        local pid name desc
        pid=$(patch_get_field "$full" "Id")
        name=$(patch_get_field "$full" "Name")
        desc=$(patch_get_field "$full" "Desc")
        [ -z "$pid" ] && continue

        patch_files+=("$pid")
        if patch_is_enabled "$pid"; then
            args+=("$pid" "$name — $desc" "ON")
        else
            args+=("$pid" "$name — $desc" "OFF")
        fi
    done <<< "$(patches_discover "$PATCHES_SRC_DIR/patches")"

    if [ ${#args[@]} -eq 0 ]; then
        whiptail --title "Feature-Patches" --msgbox "Keine Patches verfügbar." 10 50
        return 0
    fi

    local selected
    # Abbruch (ESC/Abbrechen) darf weder errexit noch den ERR-Trap auslösen
    local rc=0
    selected=$(whiptail --title "Feature-Patches" \
        --cancel-button "Zurück" \
        --checklist "\n[*] = installiert    [ ] = verfügbar\n\nPatches werden nach OpenWB-Updates automatisch reapplied." \
        22 78 ${#patch_files[@]} \
        "${args[@]}" \
        3>&1 1>&2 2>&3) || rc=$?

    [ $rc -ne 0 ] && return 0

    # selected enthält IDs in Anführungszeichen, z.B.: "force-secondary-update" "no-reboot-on-update"
    local sel_pids=()
    eval 'for w in '$selected'; do sel_pids+=("$w"); done'

    # Patches die aktiviert waren aber nicht mehr ausgewählt sind → entfernen
    for pid in "${patch_files[@]}"; do
        local is_sel=false
        for sp in "${sel_pids[@]}"; do
            [ "$pid" = "$sp" ] && is_sel=true && break
        done

        local pfile=""
        for f in "$PATCHES_SRC_DIR"/patches/*.sh; do
            [ -f "$f" ] || continue
            if [ "$(patch_get_field "$f" "Id")" = "$pid" ]; then
                pfile="$f"
                break
            fi
        done
        [ -z "$pfile" ] && continue

        export OPENWB_DIR
        source "$pfile"

        if [ "$is_sel" = true ] && ! patch_is_enabled "$pid"; then
            # Installieren
            if patch_apply; then
                patch_enable "$pid"
            fi
        elif [ "$is_sel" = false ] && patch_is_enabled "$pid"; then
            # Entfernen
            if patch_revert; then
                patch_disable "$pid"
            fi
        fi
    done

    whiptail --title "Fertig" --msgbox "Patch-Änderungen angewendet.\nAktivierte Patches werden nach OpenWB-Updates automatisch reapplied." 10 60
}

patches_menu() {
    local available
    available=$(patches_discover "$PATCHES_SRC_DIR/patches")
    [ -n "$available" ] || return 0

    patches_load_enabled

    local BOLD='\033[1m' DIM='\033[2m' W='\033[0m'
    local GR='\033[0;32m' BG='\033[1;32m' BB='\033[1;34m'
    local BY='\033[1;33m' RED='\033[0;31m' CY='\033[0;36m'

    while true; do
        local count=0
        local patch_ids=()

        echo ""
        echo -e "  ${BB}┌──────────────────────────────────────────────────────────┐${W}"
        echo -e "  ${BB}│${W}          ${BOLD}Feature-Patches (update-sicher)${W}                        ${BB}│${W}"
        echo -e "  ${BB}├──────────────────────────────────────────────────────────┤${W}"

        while IFS= read -r pfile; do
            [ -z "$pfile" ] && continue
            local full="$PATCHES_SRC_DIR/patches/$pfile"
            patch_matches_arch "$full" || continue
            local pid name desc
            pid=$(patch_get_field "$full" "Id")
            name=$(patch_get_field "$full" "Name")
            desc=$(patch_get_field "$full" "Desc")
            [ -z "$pid" ] && continue

            count=$((count + 1))
            patch_ids+=("$pid")

            if patch_is_enabled "$pid"; then
                echo -e "  ${BB}│${W}  ${GR}[${count}] INSTALLED${W}  ${BOLD}${name}${W}"
            else
                echo -e "  ${BB}│${W}  ${BY}[${count}] verfügbar${W}   ${name}${W}"
            fi
            echo -e "  ${BB}│${W}       ${DIM}${desc}${W}"
        done <<< "$available"

        echo -e "  ${BB}│${W}                                                          ${BB}│${W}"
        echo -e "  ${BB}│${W}  ${DIM}[0] Zurück zum Hauptmenü${W}                                ${BB}│${W}"
        echo -e "  ${BB}│${W}  ${DIM}[r] Patch entfernen${W}                                   ${BB}│${W}"
        echo -e "  ${BB}└──────────────────────────────────────────────────────────┘${W}"
        echo ""

        echo -ne "  ${BOLD}Wahl${W} [0-${count}/r]: "
        read -n 1 -r < /dev/tty
        echo

        case "$REPLY" in
            0|"") return 0 ;;
            r|R)
                echo -ne "  Patch-Nummer zum ${RED}Entfernen${W}: "
                read -r num < /dev/tty
                if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le "$count" ]; then
                    local pid="${patch_ids[$((num-1))]}"
                    local full="$PATCHES_SRC_DIR/patches/$(ls "$PATCHES_SRC_DIR/patches/" | sed -n "${num}p")"
                    export OPENWB_DIR
                    source "$full"
                    if patch_revert; then
                        patch_disable "$pid"
                        log_success "Patch '$pid' entfernt und deaktiviert"
                    else
                        log_error "Patch '$pid' konnte nicht entfernt werden"
                    fi
                else
                    echo -e "  ${RED}Ungültige Nummer${W}"
                fi
                continue
                ;;
        esac

        if [[ "$REPLY" =~ ^[0-9]+$ ]] && [ "$REPLY" -ge 1 ] && [ "$REPLY" -le "$count" ]; then
            local pid="${patch_ids[$((REPLY-1))]}"
            local full="$PATCHES_SRC_DIR/patches/$(ls "$PATCHES_SRC_DIR/patches/" | sed -n "${REPLY}p")"
            export OPENWB_DIR
            source "$full"

            if patch_is_enabled "$pid"; then
                echo -e "  ${GR}Patch '$pid' ist bereits installiert.${W}"
                echo -ne "  Entfernen? (j/N): "
                read -n 1 -r yn < /dev/tty
                echo
                if [[ "$yn" =~ ^[JjYy]$ ]]; then
                    if patch_revert; then
                        patch_disable "$pid"
                        log_success "Patch '$pid' entfernt und deaktiviert"
                    fi
                fi
            else
                echo -e "  Installiere '${BOLD}$(patch_get_field "$full" "Name")${W}'..."
                if patch_apply; then
                    patch_enable "$pid"
                    log_success "Patch '$pid' installiert und aktiviert"
                else
                    log_error "Patch '$pid' konnte nicht installiert werden"
                fi
            fi
        fi
    done
}

# ============================================================================
# Legacy Wallbox Module (eigener Menüpunkt)
# ============================================================================

legacy_wallbox_ids() {
    echo "legacy-wallbox-goe legacy-wallbox-keba legacy-wallbox-simpleevse"
}

whiptail_legacy_wallbox_menu() {
    if [ ! -d "$PATCHES_SRC_DIR/patches" ]; then
        whiptail --title "Fehler" --msgbox "patches/ Verzeichnis nicht gefunden." 10 50
        return 1
    fi

    patches_load_enabled

    local args=()
    local patch_files=()

    local wb_id
    for wb_id in $(legacy_wallbox_ids); do
        local pfile=""
        for f in "$PATCHES_SRC_DIR"/patches/*.sh; do
            [ -f "$f" ] || continue
            if [ "$(patch_get_field "$f" "Id")" = "$wb_id" ]; then
                pfile="$f"
                break
            fi
        done
        [ -z "$pfile" ] && continue
        if ! patch_matches_arch "$pfile"; then
            continue
        fi

        local name desc
        name=$(patch_get_field "$pfile" "Name")
        desc=$(patch_get_field "$pfile" "Desc")

        patch_files+=("$wb_id")
        if patch_is_enabled "$wb_id"; then
            args+=("$wb_id" "$name — $desc" "ON")
        else
            args+=("$wb_id" "$name — $desc" "OFF")
        fi
    done

    if [ ${#args[@]} -eq 0 ]; then
        whiptail --title "Legacy Wallbox Module" --msgbox "Keine Legacy-Wallbox-Module gefunden.\nBitte Repository aktualisieren." 10 55
        return 0
    fi

    local selected
    # Abbruch (ESC/Abbrechen) darf weder errexit noch den ERR-Trap auslösen
    local rc=0
    selected=$(whiptail --title "Legacy Wallbox Module" \
        --cancel-button "Zurück" \
        --checklist "\n[*] = installiert    [ ] = verfügbar\n\nLegacy Wallbox-Module fuer openWB 2.x.\nDiese Module wurden aus evcc-Code abgeleitet und\nfuer openWB 2.x angepasst. Sie werden nach\nOpenWB-Updates automatisch reinstalliert.\n\nHINWEIS: Nicht auf echter Hardware getestet!" \
        20 78 ${#patch_files[@]} \
        "${args[@]}" \
        3>&1 1>&2 2>&3) || rc=$?

    [ $rc -ne 0 ] && return 0

    local sel_pids=()
    eval 'for w in '$selected'; do sel_pids+=("$w"); done'

    for wb_id in "${patch_files[@]}"; do
        local is_sel=false
        for sp in "${sel_pids[@]}"; do
            [ "$wb_id" = "$sp" ] && is_sel=true && break
        done

        local pfile=""
        for f in "$PATCHES_SRC_DIR"/patches/*.sh; do
            [ -f "$f" ] || continue
            if [ "$(patch_get_field "$f" "Id")" = "$wb_id" ]; then
                pfile="$f"
                break
            fi
        done
        [ -z "$pfile" ] && continue

        export OPENWB_DIR PATCHES_SRC_DIR REPO_DIR
        source "$pfile"

        if [ "$is_sel" = true ] && ! patch_is_enabled "$wb_id"; then
            if patch_apply; then
                patch_enable "$wb_id"
            fi
        elif [ "$is_sel" = false ] && patch_is_enabled "$wb_id"; then
            if patch_revert; then
                patch_disable "$wb_id"
            fi
        fi
    done

    whiptail --title "Fertig" --msgbox "Legacy Wallbox-Änderungen angewendet.\nAktivierte Module werden nach OpenWB-Updates\nautomatisch reinstalliert.\n\nopenWB neu starten: sudo systemctl restart openwb2" 12 55
}

legacy_wallbox_menu() {
    if [ ! -d "$PATCHES_SRC_DIR/patches" ]; then
        log_error "patches/ Verzeichnis nicht gefunden"
        return 1
    fi

    patches_load_enabled

    local BOLD='\033[1m' DIM='\033[2m' W='\033[0m'
    local GR='\033[0;32m' BG='\033[1;32m' BB='\033[1;34m'
    local BY='\033[1;33m' RED='\033[0;31m' CY='\033[0;36m'

    while true; do
        local count=0
        local wb_ids=()

        echo ""
        echo -e "  ${BB}┌──────────────────────────────────────────────────────────┐${W}"
        echo -e "  ${BB}│${W}        ${BOLD}Legacy Wallbox Module (evcc-optimiert)${W}              ${BB}│${W}"
        echo -e "  ${BB}├──────────────────────────────────────────────────────────┤${W}"
        echo -e "  ${BB}│${W}  ${DIM}Module fuer openWB 2.x, nicht auf Hardware getestet${W}      ${BB}│${W}"
        echo -e "  ${BB}├──────────────────────────────────────────────────────────┤${W}"

        local wb_id
        for wb_id in $(legacy_wallbox_ids); do
            local pfile=""
            for f in "$PATCHES_SRC_DIR"/patches/*.sh; do
                [ -f "$f" ] || continue
                if [ "$(patch_get_field "$f" "Id")" = "$wb_id" ]; then
                    pfile="$f"
                    break
                fi
            done
            [ -z "$pfile" ] && continue
            if ! patch_matches_arch "$pfile"; then
                continue
            fi

            local name desc
            name=$(patch_get_field "$pfile" "Name")
            desc=$(patch_get_field "$pfile" "Desc")

            count=$((count + 1))
            wb_ids+=("$wb_id")

            if patch_is_enabled "$wb_id"; then
                echo -e "  ${BB}│${W}  ${GR}[${count}] INSTALLED${W}  ${BOLD}${name}${W}"
            else
                echo -e "  ${BB}│${W}  ${BY}[${count}] verfügbar${W}   ${name}${W}"
            fi
            echo -e "  ${BB}│${W}       ${DIM}${desc}${W}"
        done

        echo -e "  ${BB}│${W}                                                          ${BB}│${W}"
        echo -e "  ${BB}│${W}  ${DIM}[0] Zurück zum Hauptmenü${W}                                ${BB}│${W}"
        echo -e "  ${BB}│${W}  ${DIM}[r] Modul entfernen${W}                                   ${BB}│${W}"
        echo -e "  ${BB}└──────────────────────────────────────────────────────────┘${W}"
        echo ""

        echo -ne "  ${BOLD}Wahl${W} [0-${count}/r]: "
        read -n 1 -r < /dev/tty
        echo

        case "$REPLY" in
            0|"") return 0 ;;
            r|R)
                echo -ne "  Modul-Nummer zum ${RED}Entfernen${W}: "
                read -r num < /dev/tty
                if [[ "$num" =~ ^[0-9]+$ ]] && [ "$num" -ge 1 ] && [ "$num" -le "$count" ]; then
                    local pid="${wb_ids[$((num-1))]}"
                    local pfile=""
                    for f in "$PATCHES_SRC_DIR"/patches/*.sh; do
                        [ -f "$f" ] || continue
                        if [ "$(patch_get_field "$f" "Id")" = "$pid" ]; then
                            pfile="$f"
                            break
                        fi
                    done
                    [ -z "$pfile" ] && continue
                    export OPENWB_DIR PATCHES_SRC_DIR REPO_DIR
                    source "$pfile"
                    if patch_revert; then
                        patch_disable "$pid"
                        log_success "Modul '$pid' entfernt und deaktiviert"
                    else
                        log_error "Modul '$pid' konnte nicht entfernt werden"
                    fi
                else
                    echo -e "  ${RED}Ungültige Nummer${W}"
                fi
                continue
                ;;
        esac

        if [[ "$REPLY" =~ ^[0-9]+$ ]] && [ "$REPLY" -ge 1 ] && [ "$REPLY" -le "$count" ]; then
            local pid="${wb_ids[$((REPLY-1))]}"
            local pfile=""
            for f in "$PATCHES_SRC_DIR"/patches/*.sh; do
                [ -f "$f" ] || continue
                if [ "$(patch_get_field "$f" "Id")" = "$pid" ]; then
                    pfile="$f"
                    break
                fi
            done
            [ -z "$pfile" ] && continue
            export OPENWB_DIR PATCHES_SRC_DIR REPO_DIR
            source "$pfile"

            if patch_is_enabled "$pid"; then
                echo -e "  ${GR}Modul '$pid' ist bereits installiert.${W}"
                echo -ne "  Entfernen? (j/N): "
                read -n 1 -r yn < /dev/tty
                echo
                if [[ "$yn" =~ ^[JjYy]$ ]]; then
                    if patch_revert; then
                        patch_disable "$pid"
                        log_success "Modul '$pid' entfernt und deaktiviert"
                    fi
                fi
            else
                echo -e "  Installiere '${BOLD}$(patch_get_field "$pfile" "Name")${W}'..."
                if patch_apply; then
                    patch_enable "$pid"
                    log_success "Modul '$pid' installiert und aktiviert"
                else
                    log_error "Modul '$pid' konnte nicht installiert werden"
                fi
            fi
        fi
    done
}

# ============================================================================
# Tools (modular, installierbar/entfernbar)
# ============================================================================
TOOLS_SRC_DIR=""

tools_discover() {
    local tdir="$1"
    local tools=()
    for f in "$tdir"/*.sh; do
        [ -f "$f" ] || continue
        tools+=("$(basename "$f")")
    done
    printf '%s\n' "${tools[@]}" | sort
}

tool_get_field() {
    local file="$1" field="$2"
    grep -m1 "^# $field:" "$file" 2>/dev/null | sed "s/^# $field: *//"
}

tools_load_enabled() {
    if [ ! -d "$TOOL_DIR" ]; then
        sudo mkdir -p "$TOOL_DIR"
        sudo chown "$OPENWB_USER:$OPENWB_USER" "$TOOL_DIR" 2>/dev/null || true
    fi
    [ -f "$TOOL_CONF" ] || sudo touch "$TOOL_CONF"
    sudo chown "$OPENWB_USER:$OPENWB_USER" "$TOOL_CONF" 2>/dev/null || true
}

tool_is_enabled() {
    local tid="$1"
    grep -qx "$tid" "$TOOL_CONF" 2>/dev/null
}

tool_enable() {
    local tid="$1"
    tools_load_enabled
    if ! tool_is_enabled "$tid"; then
        echo "$tid" >> "$TOOL_CONF"
    fi
}

tool_disable() {
    local tid="$1"
    [ -f "$TOOL_CONF" ] || return
    sed -i "/^${tid}$/d" "$TOOL_CONF"
}

whiptail_tools_menu() {
    if [ ! -d "$TOOLS_SRC_DIR/tools" ]; then
        whiptail --title "Fehler" --msgbox "tools/ Verzeichnis nicht gefunden." 10 50
        return 1
    fi

    tools_load_enabled

    local args=()
    local tool_files=()

    while IFS= read -r tfile; do
        [ -z "$tfile" ] && continue
        local full="$TOOLS_SRC_DIR/tools/$tfile"
        local tid name desc
        tid=$(tool_get_field "$full" "Id")
        name=$(tool_get_field "$full" "Name")
        desc=$(tool_get_field "$full" "Desc")
        [ -z "$tid" ] && continue

        tool_files+=("$tid")
        if tool_is_enabled "$tid"; then
            args+=("$tid" "$name — $desc" "ON")
        else
            args+=("$tid" "$name — $desc" "OFF")
        fi
    done <<< "$(tools_discover "$TOOLS_SRC_DIR/tools")"

    if [ ${#args[@]} -eq 0 ]; then
        whiptail --title "Tools" --msgbox "Keine Tools verfügbar." 10 50
        return 0
    fi

    local selected
    # Abbruch (ESC/Abbrechen) darf weder errexit noch den ERR-Trap auslösen
    local rc=0
    selected=$(whiptail --title "Tools" \
        --cancel-button "Zurück" \
        --checklist "\n[*] = installiert    [ ] = verfügbar\n\nLeertaste = Auswählen, Enter = Übernehmen" \
        22 78 ${#tool_files[@]} \
        "${args[@]}" \
        3>&1 1>&2 2>&3) || rc=$?

    [ $rc -ne 0 ] && return 0

    local sel_tids=()
    eval 'for w in '$selected'; do sel_tids+=("$w"); done'

    for tid in "${tool_files[@]}"; do
        local is_sel=false
        for st in "${sel_tids[@]}"; do
            [ "$tid" = "$st" ] && is_sel=true && break
        done

        local tfile=""
        for f in "$TOOLS_SRC_DIR"/tools/*.sh; do
            [ -f "$f" ] || continue
            if [ "$(tool_get_field "$f" "Id")" = "$tid" ]; then
                tfile="$f"
                break
            fi
        done
        [ -z "$tfile" ] && continue

        export OPENWB_DIR
        source "$tfile"

        if [ "$is_sel" = true ] && ! tool_is_enabled "$tid"; then
            if tool_apply; then
                tool_enable "$tid"
            fi
        elif [ "$is_sel" = false ] && tool_is_enabled "$tid"; then
            if tool_revert; then
                tool_disable "$tid"
            fi
        fi
    done

    whiptail --title "Fertig" --msgbox "Tool-Änderungen angewendet." 8 40
}

# ============================================================================
# Finale Überprüfung
# ============================================================================
do_final_check() {
    log_step "Überprüfung"

    local BOLD='\033[1m' DIM='\033[2m' W='\033[0m'
    local GR='\033[0;32m' BG='\033[1;32m' BB='\033[1;34m'
    local BY='\033[1;33m' RED='\033[0;31m' CY='\033[0;36m'

    echo ""
    echo -e "  ${BB}┌─────────────────────────────────────────────────────────┐${W}"
    echo -e "  ${BB}│${W}       ${BG}OpenWB Trixie — Installation abgeschlossen${W}          ${BB}│${W}"
    echo -e "  ${BB}├─────────────────────────────────────────────────────────┤${W}"

    local deb_ver
    deb_ver=$(. /etc/os-release 2>/dev/null && echo "${VERSION_CODENAME:-${VERSION:-?}}" || echo "?")
    echo -e "  ${BB}│${W}  ${BOLD}Debian:${W}       $deb_ver"
    echo -e "  ${BB}│${W}  ${BOLD}Architektur:${W}  $(uname -m)$(is_raspberry_pi && echo " ${CY}(Raspberry Pi)${W}" || true)"

    echo -e "  ${BB}│${W}  ${BOLD}Python:${W}       ${GR}$(/usr/bin/python3 --version 2>&1 | awk '{print $2}')${W} (System, openWB-eigenes venv)"

    echo -e "  ${BB}│${W}  ${BOLD}Post-Update:${W}  ${GR}installiert${W}"
    echo -e "  ${BB}├─────────────────────────────────────────────────────────┤${W}"
    echo -e "  ${BB}│${W}  ${BOLD}Services:${W}"

    for svc in mosquitto mosquitto_local openwb2 openwb-simpleAPI apache2; do
        local status
        status=$(systemctl is-active "$svc" 2>/dev/null || echo "?")
        if [ "$status" = "active" ]; then
            echo -e "  ${BB}│${W}    ${GR}OK${W}    $svc"
        else
            echo -e "  ${BB}│${W}    ${RED}$status${W}  $svc"
        fi
    done

    echo -e "  ${BB}├─────────────────────────────────────────────────────────┤${W}"
    echo -e "  ${BB}│${W}  ${BOLD}Web-Interface:${W}  ${CY}http://$(hostname -I 2>/dev/null | awk '{print $1}')${W}"

    if [ -f "$PATCH_CONF" ] && [ -s "$PATCH_CONF" ]; then
        echo -e "  ${BB}│${W}  ${BOLD}Feature-Patches:${W}"
        while IFS= read -r pid; do
            [ -z "$pid" ] && continue
            echo -e "  ${BB}│${W}    ${GR}aktiv${W}  $pid"
        done < "$PATCH_CONF"
    fi

    echo -e "  ${BB}│${W}"
    echo -e "  ${BB}│${W}  ${BY}System wird in 10 Sekunden neu gestartet...${W}"
    if is_arm_arch && is_raspberry_pi; then
        echo -e "  ${BB}│${W}  ${BY}(GPIO-Konfiguration wird bei Reboot aktiviert)${W}"
    fi
    echo -e "  ${BB}│${W}"
    echo -e "  ${BB}│${W}  Nach dem Reboot:"
    echo -e "  ${BB}│${W}    1. Im Browser oeffnen: ${CY}http://$(hostname -I 2>/dev/null | awk '{print $1}')${W}"
    echo -e "  ${BB}│${W}    2. OpenWB konfigurieren und starten"
    echo -e "  ${BB}└─────────────────────────────────────────────────────────┘${W}"
    echo ""

    if [ "${DRY_RUN:-0}" = "1" ]; then
        log_dryrun "System würde in 10 Sekunden neu gestartet"
        return 0
    fi
    sleep 10
    log "Reboote System..."
    sync
    reboot
}

# ============================================================================
# HAUPTPROGRAMM
# ============================================================================
do_patches_mode() {
    if [ ! -d "$OPENWB_DIR" ]; then
        log_error "OpenWB ist noch nicht installiert! Bitte zuerst die Installation (Option 1 / --install) ausführen."
        return 1
    fi

    sudo mkdir -p "$PATCH_DIR"
    sudo chown "$OPENWB_USER:$OPENWB_USER" "$PATCH_DIR" 2>/dev/null || true
    sudo touch "$PATCH_CONF" 2>/dev/null || true
    sudo chown "$OPENWB_USER:$OPENWB_USER" "$PATCH_CONF" 2>/dev/null || true

    run_as_openwb_user

    if [ -d "/home/$OPENWB_USER/openwb-trixie" ]; then
        cd "/home/$OPENWB_USER/openwb-trixie"
        log "Aktualisiere Repository..."
        git pull --ff-only 2>/dev/null || git reset --hard origin/main 2>/dev/null || true
        PATCHES_SRC_DIR="$(pwd)"
    elif [ -d "$SCRIPT_DIR/patches" ]; then
        PATCHES_SRC_DIR="$SCRIPT_DIR"
    else
        log "Klone Repository für Patch-Dateien..."
        cd "/home/$OPENWB_USER"
        git clone https://github.com/Xerolux/openwb-trixie.git
        cd openwb-trixie
        PATCHES_SRC_DIR="$(pwd)"
    fi

    if [ ! -d "$PATCHES_SRC_DIR/patches" ]; then
        log_error "patches/ Verzeichnis nicht gefunden in $PATCHES_SRC_DIR"
        return 1
    fi

    patches_apply_enabled
    patches_menu
    echo ""
}

ensure_repo() {
    if [ -d "$SCRIPT_DIR/patches" ] && [ -d "$SCRIPT_DIR/tools" ]; then
        REPO_DIR="$SCRIPT_DIR"
        return 0
    fi

    if ! command -v git >/dev/null 2>&1; then
        log "Installiere git..."
        # Ein frisches Image hat oft weder git noch Paketlisten. Ohne "apt-get update"
        # scheitert "apt-get install git" - vorher wurde das mit "2>/dev/null || true"
        # verschluckt und der Installer starb später beim Klonen.
        if ! sudo DEBIAN_FRONTEND=noninteractive apt-get -q update \
            || ! sudo DEBIAN_FRONTEND=noninteractive apt-get -q -y install git; then
            log_error "git konnte nicht installiert werden - Paketquellen/Netzwerkverbindung prüfen"
            exit 1
        fi
    fi

    if [ -d "$REPO_DIR" ]; then
        cd "$REPO_DIR"
        git pull --ff-only 2>/dev/null || git reset --hard origin/main 2>/dev/null || true
        if [ -f "$REPO_DIR/lib/menu.sh" ]; then
            return 0
        fi
        log_warning "Repository vorhanden aber unvollständig, klone neu..."
        cd /tmp
        sudo rm -rf "$REPO_DIR"
    fi

    log "Bereite Repository vor..."
    sudo mkdir -p "$REPO_DIR"
    sudo chown "$(id -un):$(id -gn)" "$REPO_DIR" 2>/dev/null || true
    if ! git clone https://github.com/Xerolux/openwb-trixie.git "$REPO_DIR"; then
        log_error "git clone fehlgeschlagen - prüfe Netzwerkverbindung"
        sudo rm -rf "$REPO_DIR"
        exit 1
    fi
}

verify_repo() {
    if [ ! -d "$REPO_DIR/.git" ] || [ ! -f "$REPO_DIR/lib/menu.sh" ]; then
        log_error "Repository nicht gefunden oder unvollständig: $REPO_DIR"
        log_error "Bitte erneut starten oder manuell klonen:"
        log_error "  git clone https://github.com/Xerolux/openwb-trixie.git $REPO_DIR"
        exit 1
    fi
}

show_status() {
    local BOLD='\033[1m' DIM='\033[2m' W='\033[0m'
    local GR='\033[0;32m' BG='\033[1;32m' BB='\033[1;34m'
    local BY='\033[1;33m' RED='\033[0;31m' CY='\033[0;36m'

    echo ""
    echo -e "  ${BB}┌─────────────────────────────────────────────────────────────┐${W}"
    echo -e "  ${BB}│${W}           ${BG}OpenWB Trixie — System Status${W}                  ${BB}│${W}"
    echo -e "  ${BB}├─────────────────────────────────────────────────────────────┤${W}"

    local deb_ver
    deb_ver=$(. /etc/os-release 2>/dev/null && echo "${VERSION_CODENAME:-${VERSION:-?}}" || echo "?")
    echo -e "  ${BB}│${W}  ${BOLD}Debian:${W}       $deb_ver"
    echo -e "  ${BB}│${W}  ${BOLD}Architektur:${W}  $(uname -m)$(is_raspberry_pi && echo " (Raspberry Pi)" || true)"

    local ip_addr
    ip_addr=$(hostname -I 2>/dev/null | awk '{print $1}')
    echo -e "  ${BB}│${W}  ${BOLD}IP:${W}           ${CY}${ip_addr:-?}${W}"
    echo -e "  ${BB}│${W}  ${BOLD}Hostname:${W}     $(hostname 2>/dev/null || echo "?")"

    echo -e "  ${BB}├─────────────────────────────────────────────────────────────┤${W}"
    echo -e "  ${BB}│${W}  ${BOLD}Python / venv:${W}"
    echo -e "  ${BB}│${W}    ${GR}System:${W}   $(/usr/bin/python3 --version 2>&1 | awk '{print $2}') (/usr/bin/python3)"
    # openWB bringt sein eigenes venv mit (.venvs/env.XXXXXXXX, Symlink .venv)
    local owb_venv rpi_pin rpi_wheel
    owb_venv=$(readlink -f "$OPENWB_DIR/.venv" 2>/dev/null || true)
    if [ -n "$owb_venv" ] && [ -x "$owb_venv/bin/python3" ]; then
        echo -e "  ${BB}│${W}    ${GR}openWB:${W}    ${BG}$("$owb_venv/bin/python3" --version 2>&1 | awk '{print $2}')${W} ($(basename "$owb_venv"))"
    else
        echo -e "  ${BB}│${W}    ${BY}openWB-venv noch nicht erstellt${W} (entsteht beim Start von openwb2)"
    fi
    if ot_rpi_gpio_needs_wheel; then
        rpi_pin=""
        # Pin nur lokal ermitteln - ohne openWB-Installation kein Netzwerkzugriff im Status
        if [ -f "$OPENWB_DIR/requirements-raspberrypi.txt" ]; then
            rpi_pin=$(ot_rpi_gpio_pin || true)
        fi
        if [ -z "$rpi_pin" ]; then
            echo -e "  ${BB}│${W}    ${BY}Wheels:${W}     RPi.GPIO-Wheel wird bei der Installation gebaut${W}"
        else
            rpi_wheel=$(ot_rpi_gpio_wheel "$rpi_pin")
            if [ -n "$rpi_wheel" ]; then
                echo -e "  ${BB}│${W}    ${GR}Wheels:${W}     ${BG}$(basename "$rpi_wheel")${W} (/opt/openwb-wheels)"
            else
                echo -e "  ${BB}│${W}    ${RED}Wheels:${W}     RPi.GPIO $rpi_pin: Wheel fehlt${W} (erstellt der Boot-Service)"
            fi
        fi
    fi

    echo -e "  ${BB}├─────────────────────────────────────────────────────────────┤${W}"
    echo -e "  ${BB}│${W}  ${BOLD}Installer:${W}"

    local current_build
    if [ -d "$REPO_DIR/.git" ]; then
        current_build=$(git -C "$REPO_DIR" rev-parse --short HEAD 2>/dev/null || true)
    elif [ -d "$SCRIPT_DIR/.git" ]; then
        #Repo kann einem anderen Benutzer gehören ("dubious ownership") - dann Build-ID fallen lassen
        current_build=$(git -C "$SCRIPT_DIR" -c safe.directory="$SCRIPT_DIR" rev-parse --short HEAD 2>/dev/null || true)
    fi
    current_build="${current_build:-${BUILD_ID:-?}}"

    local remote_build
    # ohne Netz darf das Skript nicht enden
    remote_build=$(git ls-remote --refs https://github.com/Xerolux/openwb-trixie.git HEAD 2>/dev/null | awk '{print substr($1,1,7)}') || remote_build=""

    if [ -n "$current_build" ] && [ "$current_build" != "?" ]; then
        echo -e "  ${BB}│${W}    ${BOLD}Installiert:${W}  ${BG}${current_build}${W}"
    else
        echo -e "  ${BB}│${W}    ${BOLD}Installiert:${W}  ${RED}Information nicht verfügbar${W}"
    fi
    if [ -n "$remote_build" ]; then
        if [ "$current_build" = "$remote_build" ]; then
            echo -e "  ${BB}│${W}    ${BOLD}Aktuell:${W}      ${GR}${remote_build} (up to date)${W}"
        else
            echo -e "  ${BB}│${W}    ${BOLD}Aktuell:${W}      ${BY}${remote_build} (Update verfügbar!)${W}"
        fi
    fi

    echo -e "  ${BB}├─────────────────────────────────────────────────────────────┤${W}"
    echo -e "  ${BB}│${W}  ${BOLD}OpenWB:${W}"

    if [ -d "$OPENWB_DIR" ]; then
        local owb_ver
        # als root verweigert git im openwb-eigenen Repo (Besitzschutz); --status läuft
        # auch als root, noch vor dem Benutzerwechsel. Fehler darf das Skript nicht beenden.
        owb_ver=$(git -c safe.directory="$OPENWB_DIR" -C "$OPENWB_DIR" log -1 --format='%h %cs' 2>/dev/null) || owb_ver=""
        if [ -n "$owb_ver" ]; then
            echo -e "  ${BB}│${W}    ${BOLD}Version:${W}     ${GR}$owb_ver${W}"
        else
            echo -e "  ${BB}│${W}    ${BOLD}Status:${W}       ${GR}installiert${W}"
        fi
    else
        echo -e "  ${BB}│${W}    ${RED}nicht installiert${W}"
    fi

    echo -e "  ${BB}├─────────────────────────────────────────────────────────────┤${W}"
    echo -e "  ${BB}│${W}  ${BOLD}Services:${W}"

    for svc in mosquitto mosquitto_local openwb2 openwb-simpleAPI apache2 openwbRemoteSupport; do
        local status
        status=$(systemctl is-active "$svc" 2>/dev/null || echo "?")
        if [ "$status" = "active" ]; then
            echo -e "  ${BB}│${W}    ${GR}OK${W}    $svc"
        else
            echo -e "  ${BB}│${W}    ${RED}$status${W}  $svc"
        fi
    done

    if [ -f "$PATCH_CONF" ] && [ -s "$PATCH_CONF" ]; then
        echo -e "  ${BB}├─────────────────────────────────────────────────────────────┤${W}"
        echo -e "  ${BB}│${W}  ${BOLD}Feature-Patches:${W}"
        while IFS= read -r pid; do
            [ -z "$pid" ] && continue
            echo -e "  ${BB}│${W}    ${GR}aktiv${W}  $pid"
        done < "$PATCH_CONF"
    fi

    echo -e "  ${BB}├─────────────────────────────────────────────────────────────┤${W}"
    echo -e "  ${BB}│${W}  ${BOLD}Boot-Service:${W}  $(systemctl is-active openwb-trixie-boot.service 2>/dev/null || echo "?")"

    local post_update_status="fehlt"
    [ -f "$OPENWB_DIR/data/config/post-update.sh" ] && post_update_status="installiert"
    echo -e "  ${BB}│${W}  ${BOLD}Post-Update:${W}   ${post_update_status}"
    if [ -f /tmp/openwb-trixie-last-diagnose-link.txt ]; then
        echo -e "  ${BB}│${W}  ${BOLD}Letzter Diagnose-Link:${W} $(cat /tmp/openwb-trixie-last-diagnose-link.txt 2>/dev/null)"
    fi

    echo -e "  ${BB}│${W}"
    echo -e "  ${BB}│${W}  ${CY}Web-Interface:${W}  http://${ip_addr:-?}"
    echo -e "  ${BB}└─────────────────────────────────────────────────────────────┘${W}"
    echo ""
}

main() {
    if [ "$MODE" = "status" ]; then
        show_status
        exit 0
    fi

    if [ "$MODE" = "diagnose" ]; then
        generate_diagnostics_bundle
        exit 0
    fi
    if [ "$MODE" = "diagnose_upload" ]; then
        local diag_file anon_file
        diag_file="$(generate_diagnostics_bundle | tail -n1)"
        anon_file="$(anonymize_diagnostics_bundle "$diag_file" | tail -n1)"
        upload_diagnostics_bundle "$anon_file"
        exit 0
    fi

    if ! is_trixie; then
        log_error "Dies ist KEIN Debian Trixie System!"
        log_error "Bitte zuerst Debian Trixie installieren."
        echo ""
        echo "Download: https://www.debian.org/devel/"
        exit 1
    fi

    local USE_WHIPTAIL=1
    if [ "${DRY_RUN:-0}" != "1" ] && ensure_whiptail; then
        USE_WHIPTAIL=0
    fi

    log_success "Debian Trixie erkannt ($(cat /etc/debian_version 2>/dev/null || echo "?"))"
    log "Architektur: $(uname -m)$(is_raspberry_pi && echo ' (Raspberry Pi)' || true)"

    # Repository bereitstellen (fuer Patches + Tools)
    if [ "${DRY_RUN:-0}" = "1" ] && [ ! -d "$SCRIPT_DIR/patches" ]; then
        log_dryrun "Repository würde nach $REPO_DIR geklont - Dry-Run hier beendet"
        exit 0
    fi
    ensure_repo

    while [ -z "$MODE" ]; do
        local choice=""
        if command -v go >/dev/null 2>&1; then
            choice=$(bubbletea_main_menu)
        elif [ $USE_WHIPTAIL -eq 0 ]; then
            choice=$(whiptail_main_menu)
        else
            choice=$(text_main_menu)
        fi
        case "$choice" in
            quit) echo "Tschüss!"; exit 0 ;;
            install|venv) MODE="install" ;;
            patches)
                if [ ! -d "$OPENWB_DIR" ]; then
                    if [ $USE_WHIPTAIL -eq 0 ]; then
                        whiptail --title "Fehler" --msgbox "OpenWB ist noch nicht installiert!\nBitte zuerst Option 1 (openWB installieren) ausführen." 10 55
                    else
                        log_error "OpenWB ist noch nicht installiert!"
                    fi
                    continue
                fi

                sudo mkdir -p "$PATCH_DIR"
                sudo chown "$OPENWB_USER:$OPENWB_USER" "$PATCH_DIR" 2>/dev/null || true
                sudo touch "$PATCH_CONF" 2>/dev/null || true
                sudo chown "$OPENWB_USER:$OPENWB_USER" "$PATCH_CONF" 2>/dev/null || true

                run_as_openwb_user

                PATCHES_SRC_DIR="$REPO_DIR"
                patches_apply_enabled
                if [ $USE_WHIPTAIL -eq 0 ]; then
                    whiptail_patches_menu
                else
                    patches_menu
                fi
                continue
                ;;
            tools)
                if [ ! -d "$OPENWB_DIR" ]; then
                    if [ $USE_WHIPTAIL -eq 0 ]; then
                        whiptail --title "Fehler" --msgbox "OpenWB ist noch nicht installiert!\nBitte zuerst Option 1 (openWB installieren) ausführen." 10 55
                    else
                        log_error "OpenWB ist noch nicht installiert!"
                    fi
                    continue
                fi

                run_as_openwb_user
                TOOLS_SRC_DIR="$REPO_DIR"
                whiptail_tools_menu
                continue
                ;;
            legacy_wallbox)
                if [ ! -d "$OPENWB_DIR" ]; then
                    if [ $USE_WHIPTAIL -eq 0 ]; then
                        whiptail --title "Fehler" --msgbox "OpenWB ist noch nicht installiert!\nBitte zuerst Option 1 (openWB installieren) ausführen." 10 55
                    else
                        log_error "OpenWB ist noch nicht installiert!"
                    fi
                    continue
                fi

                run_as_openwb_user
                PATCHES_SRC_DIR="$REPO_DIR"
                if [ $USE_WHIPTAIL -eq 0 ]; then
                    whiptail_legacy_wallbox_menu
                else
                    legacy_wallbox_menu
                fi
                continue
                ;;
            status)
                show_status
                if [ $USE_WHIPTAIL -ne 0 ]; then
                    echo ""
                    read -p "  Enter drücken um fortzufahren..." -r < /dev/tty
                fi
                continue
                ;;
            diagnose)
                generate_diagnostics_bundle
                if [ $USE_WHIPTAIL -ne 0 ]; then
                    echo ""
                    read -p "  Enter drücken um fortzufahren..." -r < /dev/tty
                fi
                continue
                ;;
            diagnose_upload)
                local diag_file anon_file
                diag_file="$(generate_diagnostics_bundle | tail -n1)"
                anon_file="$(anonymize_diagnostics_bundle "$diag_file" | tail -n1)"
                upload_diagnostics_bundle "$anon_file"
                if [ $USE_WHIPTAIL -ne 0 ]; then
                    echo ""
                    read -p "  Enter drücken um fortzufahren..." -r < /dev/tty
                fi
                continue
                ;;
        esac
    done

    if [ "$MODE" = "patches" ]; then
        do_patches_mode
        exit 0
    fi

    # Als openwb-User ausführen (legt ggf. Benutzer + Sudoers an)
    if [ "${DRY_RUN:-0}" = "1" ]; then
        log_dryrun "Benutzer '$OPENWB_USER' würde angelegt/geprüft, Installer würde als '$OPENWB_USER' laufen"
    else
        run_as_openwb_user
    fi
    run_preflight_checks

    # ── Schritt 1: System aktualisieren ──
    run_step "Schritt 1/8: System aktualisieren" true
    run_cmd recover_dpkg_if_needed
    run_cmd sudo apt update
    run_cmd sudo DEBIAN_FRONTEND=noninteractive apt upgrade -y

    # ── Schritt 2: Deutsche Standards ──
    run_step "Schritt 2/8: Deutsche Standards" configure_german_defaults

    # ── Schritt 3: Build-Abhängigkeiten ──
    run_step "Schritt 3/8: Abhängigkeiten installieren" true
    run_cmd recover_dpkg_if_needed
    # openWB installiert seine Systempakete selbst (runs/install_packages.sh).
    # Hier steht nur, was dieser Installer und das openWB-venv auf Trixie brauchen:
    run_cmd sudo DEBIAN_FRONTEND=noninteractive apt install -y \
        python3 python3-venv python3-pip \
        git curl wget whiptail usbutils inotify-tools \
        apache2 libapache2-mod-php php php-gd php-curl php-xml php-json \
        mosquitto mosquitto-clients openssh-server

    if is_arm_arch && is_raspberry_pi; then
        run_cmd sudo DEBIAN_FRONTEND=noninteractive apt install -y dnsmasq 2>/dev/null || true
        run_cmd sudo DEBIAN_FRONTEND=noninteractive apt install -y libgpiod-dev 2>/dev/null || true
        # 64-bit Raspberry Pi: RPi.GPIO-Wheel lokal bauen (lib/openwb-runtime.sh)
        if [ "$(uname -m)" = "aarch64" ]; then
            run_cmd sudo DEBIAN_FRONTEND=noninteractive apt install -y gcc python3-dev
        fi
    fi
    log_success "Abhängigkeiten installiert"

    # ── Schritt 4: Repository vorbereiten ──
    run_step "Schritt 4/8: Repository vorbereiten" true
    verify_repo
    cd "$REPO_DIR"
    SCRIPT_DIR="$REPO_DIR"
    PATCHES_SRC_DIR="$REPO_DIR"
    log_success "Repository bereit"

    # ── Schritt 5: GPIO ──
    run_step "Schritt 5/8: GPIO-Konfiguration" configure_gpio

    # ── Schritt 6: PHP ──
    run_step "Schritt 6/8: PHP konfigurieren" configure_php

    # ── Schritt 7: Python ──
    run_step "Schritt 7/8: Python-Umgebung (openWB-eigenes venv)" do_python_env

    # ── Schritt 8: OpenWB ──
    # Alle Aktionen über run_cmd: so bleibt auch dieser Schritt im Dry-Run trocken
    run_step "Schritt 8/8: OpenWB installieren + patches" true
    run_cmd do_openwb_install
    run_cmd do_runtime_patches
    run_cmd ot_cleanup_legacy_venv
    run_cmd fix_openwb_homedir
    run_cmd install_boot_service
    run_cmd do_post_update_hook
    run_cmd install_motd

    # Bereits aktivierte Feature-Patches anwenden (ohne Menü)
    run_cmd patches_apply_enabled

    # Services starten
    log "Starte Services..."
    run_cmd sudo systemctl daemon-reload
    for svc in mosquitto mosquitto_local; do
        run_cmd sudo systemctl enable "$svc" 2>/dev/null || true
        run_cmd sudo systemctl restart "$svc" 2>/dev/null || true
    done
    run_cmd sudo systemctl enable openwb2 2>/dev/null || true
    run_cmd sudo systemctl restart openwb2 2>/dev/null || true
    sleep 3
    run_cmd sudo systemctl restart openwb-simpleAPI 2>/dev/null || true

    # Finale Überprüfung
    do_final_check
}

main "$@"
