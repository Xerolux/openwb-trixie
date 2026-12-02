#!/bin/bash
# ============================================================================
# openwb-trixie Laufzeit-Bibliothek
# ============================================================================
# Gemeinsame Funktionen für:
#   - openwb-trixie-boot.sh        (openwb-trixie-boot.service, läuft bei jedem
#                                   Systemstart VOR openwb2.service)
#   - openwb_post_update_hook.sh   (manueller Weg nach einem openWB-Update)
#   - install.sh                   (Installation)
#
# Hintergrund: openWB bringt seit Dezember 2025 sein eigenes Python-venv mit
# (.venvs/env.XXXXXXXX, gebaut von runs/setup_python_venv.sh, gestartet über
# runs/run_python.sh). Dieses Repo verwaltet deshalb KEIN eigenes venv mehr.
# Es sorgt nur dafür, dass das openWB-eigene venv auf Debian Trixie gebaut
# werden kann, und reappliziert die aktivierten Patches, weil openWB beim
# Update den Quellcode per "git checkout --force" / "git reset --hard"
# zurücksetzt.
#
# Aufruf als root (Boot-Service) oder als Benutzer openwb (NOPASSWD-sudo).
#
# Umgebungsvariablen (alle optional):
#   OPENWB_DIR             openWB-Verzeichnis            (/var/www/html/openWB)
#   OPENWB_USER            openWB-Benutzer               (openwb)
#   REPO_DIR               Dieses Repository             (/home/<user>/openwb-trixie)
#   OPENWB_WHEEL_DIR       Ablage für lokale Wheels      (/opt/openwb-wheels)
#   OPENWB_PIP_CONF        pip-Konfiguration             (/etc/pip.conf)
#   OPENWB_SYSTEMD_DIR     systemd-Unit-Verzeichnis      (/etc/systemd/system)
#   OPENWB_PATCH_DIR       aktivierte Patches            (/opt/openwb-patches)
#   OPENWB_SYSTEM_PYTHON   Python, aus dem openWB sein venv baut (/usr/bin/python3)
#   OPENWB_RPI_GPIO_PIN    RPi.GPIO-Version überschreiben (sonst aus openWB ermittelt)
# ============================================================================

OT_OPENWB_DIR="${OPENWB_DIR:-/var/www/html/openWB}"
OT_OPENWB_USER="${OPENWB_USER:-openwb}"
OT_REPO_DIR="${REPO_DIR:-/home/$OT_OPENWB_USER/openwb-trixie}"
OT_PATCH_DIR="${OPENWB_PATCH_DIR:-/opt/openwb-patches}"
OT_PATCH_CONF="$OT_PATCH_DIR/enabled.conf"
OT_WHEEL_DIR="${OPENWB_WHEEL_DIR:-/opt/openwb-wheels}"
OT_PIP_CONF="${OPENWB_PIP_CONF:-/etc/pip.conf}"
OT_SYSTEMD_DIR="${OPENWB_SYSTEMD_DIR:-/etc/systemd/system}"
OT_SYSTEM_PYTHON="${OPENWB_SYSTEM_PYTHON:-/usr/bin/python3}"
OT_RPI_GPIO_PIN="${OPENWB_RPI_GPIO_PIN:-}"
OT_RPI_GPIO_DEFAULT_PIN="0.7.1"
OT_RPI_GPIO_REQUIREMENTS="requirements-raspberrypi.txt"
OT_RPI_GPIO_REQUIREMENTS_URL="https://raw.githubusercontent.com/openWB/core/master/$OT_RPI_GPIO_REQUIREMENTS"
OT_LEGACY_VENV="/opt/openwb-venv"

ot_log() { echo "[openwb-trixie] $*"; }
ot_warn() { echo "[openwb-trixie] WARNUNG: $*" >&2; }

# root -> direkt ausführen, sonst per sudo
ot_sudo() {
    if [ "$(id -u)" = "0" ]; then
        "$@"
    else
        sudo "$@"
    fi
}

# als openWB-Benutzer ausführen (wichtig für git: .git muss openwb gehören)
ot_as_openwb() {
    if [ "$(id -un)" = "$OT_OPENWB_USER" ]; then
        "$@"
    else
        sudo -u "$OT_OPENWB_USER" -H "$@"
    fi
}

# ----------------------------------------------------------------------------
# Plattform
# ----------------------------------------------------------------------------

# openWB installiert seine Python-Pakete mit "--only-binary=:all:" (nur Wheels).
# RPi.GPIO gibt es auf PyPI nur als Quellcode und auf piwheels.org nur für
# 32-bit (armv7). Nur auf einem 64-bit Raspberry Pi muss das Wheel lokal gebaut werden.
ot_rpi_gpio_needs_wheel() {
    [ "$(uname -m)" = "aarch64" ] && ot_is_raspberry_pi
}

ot_is_raspberry_pi() {
    local f=/proc/device-tree/model
    if [ ! -r "$f" ]; then
        return 1
    fi
    tr -d '\000' < "$f" | grep -qi '^Raspberry Pi'
}

# Aliase, damit sourced Patch-Dateien ihre gewohnten Helfer vorfinden
if ! declare -F is_raspberry_pi >/dev/null 2>&1; then
    is_raspberry_pi() { ot_is_raspberry_pi; }
fi
if ! declare -F is_arm_arch >/dev/null 2>&1; then
    is_arm_arch() {
        case "$(uname -m)" in
            arm*|aarch64) return 0 ;;
            *) return 1 ;;
        esac
    }
fi

# ----------------------------------------------------------------------------
# Lokale Wheels (64-bit Raspberry Pi)
# ----------------------------------------------------------------------------

ot_py_tag() {
    "$OT_SYSTEM_PYTHON" -c 'import sys; print(f"cp{sys.version_info[0]}{sys.version_info[1]}")'
}

# Pit-Anforderung "RPi.GPIO==x.y.z" aus openWB ermitteln:
# 1. lokale requirements-raspberrypi.txt, 2. GitHub (master), 3. Default.
# Rückgabe 1, wenn openWB RPi.GPIO offensichtlich nicht mehr braucht.
ot_rpi_gpio_pin() {
    local line f
    if [ -n "$OT_RPI_GPIO_PIN" ]; then
        printf '%s\n' "$OT_RPI_GPIO_PIN"
        return 0
    fi
    f="$OT_OPENWB_DIR/$OT_RPI_GPIO_REQUIREMENTS"
    if [ -f "$f" ]; then
        line=$(grep -i -m1 '^RPi[._-]GPIO[[:space:]]*==' "$f" 2>/dev/null || true)
        if [ -n "$line" ]; then
            line=${line##*=}
            printf '%s\n' "${line//[[:space:]]/}"
            return 0
        fi
        return 1
    fi
    if command -v curl >/dev/null 2>&1; then
        line=$(curl -fsSL --max-time 15 "$OT_RPI_GPIO_REQUIREMENTS_URL" 2>/dev/null \
            | grep -i -m1 '^RPi[._-]GPIO[[:space:]]*==' || true)
        if [ -n "$line" ]; then
            line=${line##*=}
            printf '%s\n' "${line//[[:space:]]/}"
            return 0
        fi
        return 1
    fi
    printf '%s\n' "$OT_RPI_GPIO_DEFAULT_PIN"
}

# Pfad des vorhandenen Wheels für Version $1 und den aktuellen Python-Tag
ot_rpi_gpio_wheel() {
    local ver=$1 tag
    tag=$(ot_py_tag) || return 0
    ls "$OT_WHEEL_DIR"/rpi_gpio-"$ver"-"$tag"-*.whl 2>/dev/null | head -n 1
}

ot_build_prereqs_ok() {
    command -v gcc >/dev/null 2>&1 || return 1
    "$OT_SYSTEM_PYTHON" -c 'import os, sysconfig, sys
sys.exit(0 if os.path.exists(os.path.join(sysconfig.get_path("include"), "Python.h")) else 1)' >/dev/null 2>&1
}

ot_ensure_build_prereqs() {
    ot_build_prereqs_ok && return 0
    ot_log "Installiere Build-Abhängigkeiten für lokale Wheels (gcc, python3-dev)..."
    if ! ot_sudo env DEBIAN_FRONTEND=noninteractive timeout 600 apt-get install -y gcc python3-dev; then
        ot_warn "gcc / python3-dev konnten nicht installiert werden"
        return 1
    fi
    ot_build_prereqs_ok
}

_ot_build_rpi_gpio_wheel() {
    local ver=$1 tmp=$2
    "$OT_SYSTEM_PYTHON" -m venv "$tmp/venv" || return 1
    "$tmp/venv/bin/python" -m pip wheel --disable-pip-version-check --no-deps --no-cache-dir -q \
        -w "$tmp/out" "RPi.GPIO==$ver" || return 1
    ot_sudo mkdir -p "$OT_WHEEL_DIR"
    ot_sudo rm -f "$OT_WHEEL_DIR"/rpi_gpio-*.whl
    ot_sudo install -m 644 "$tmp"/out/rpi_gpio-*.whl "$OT_WHEEL_DIR/"
}

ot_build_rpi_gpio_wheel() {
    local ver=$1 tmp
    ot_ensure_build_prereqs || return 1
    tmp=$(mktemp -d /tmp/openwb-rpi-gpio.XXXXXX) || return 1
    if _ot_build_rpi_gpio_wheel "$ver" "$tmp"; then
        rm -rf "$tmp"
        return 0
    fi
    rm -rf "$tmp"
    return 1
}

# "find-links = <wheel-dir>" unter [global] in der pip-Konfiguration sicherstellen.
# openWBs setup_python_venv.sh wertet die pip-Konfiguration aus; eigene Skripte
# müssen dafür nicht angefasst werden.
ot_ensure_pip_conf() {
    local conf="$OT_PIP_CONF" entry="find-links = $OT_WHEEL_DIR" tmp
    if [ -f "$conf" ] && ot_sudo grep -qE \
        "^[[:space:]]*find-links[[:space:]]*=[[:space:]]*${OT_WHEEL_DIR}[[:space:]]*$" "$conf"; then
        return 0
    fi
    tmp=$(mktemp) || return 1
    if [ ! -f "$conf" ]; then
        {
            echo "[global]"
            echo "# openwb-trixie: lokale Wheels (RPi.GPIO) für 64-bit Raspberry Pi"
            echo "$entry"
        } > "$tmp"
    elif ot_sudo grep -q '^\[global\][[:space:]]*$' "$conf"; then
        if ! ot_sudo awk -v e="$entry" '
                { print }
                /^\[global\][[:space:]]*$/ && !done {
                    print "# openwb-trixie: lokale Wheels (RPi.GPIO) für 64-bit Raspberry Pi"
                    print e
                    done = 1
                }' "$conf" > "$tmp"; then
            rm -f "$tmp"
            return 1
        fi
    else
        {
            echo "[global]"
            echo "# openwb-trixie: lokale Wheels (RPi.GPIO) für 64-bit Raspberry Pi"
            echo "$entry"
            echo
            cat "$conf"
        } > "$tmp" || {
            rm -f "$tmp"
            return 1
        }
    fi
    if [ -f "$conf" ] && [ ! -e "$conf.openwb-trixie-backup" ]; then
        ot_sudo cp -p "$conf" "$conf.openwb-trixie-backup"
    fi
    if ot_sudo cp "$tmp" "$conf"; then
        rm -f "$tmp"
        ot_log "$conf: find-links -> $OT_WHEEL_DIR eingetragen (Backup: $conf.openwb-trixie-backup)"
        return 0
    fi
    rm -f "$tmp"
    return 1
}

# Hauptfunktion: stellt Wheel + pip-Konfiguration bereit (idempotent).
ot_ensure_wheels() {
    ot_rpi_gpio_needs_wheel || return 0
    local ver wheel
    if ! ver=$(ot_rpi_gpio_pin); then
        ot_log "openWB benötigt kein RPi.GPIO mehr - keine lokalen Wheels nötig"
        return 0
    fi
    wheel=$(ot_rpi_gpio_wheel "$ver")
    if [ -n "$wheel" ]; then
        ot_log "RPi.GPIO $ver: Wheel vorhanden ($(basename "$wheel"))"
    else
        ot_log "RPi.GPIO $ver: baue lokales Wheel für $(uname -m) ..."
        if ! ot_build_rpi_gpio_wheel "$ver"; then
            ot_warn "Wheel für RPi.GPIO $ver konnte nicht gebaut werden - das openWB-venv lässt sich ohne nicht erstellen"
            return 1
        fi
        wheel=$(ot_rpi_gpio_wheel "$ver")
        if [ -z "$wheel" ]; then
            ot_warn "Wheel für RPi.GPIO $ver nach dem Bauen nicht gefunden in $OT_WHEEL_DIR"
            return 1
        fi
        ot_log "Wheel erstellt: $(basename "$wheel")"
    fi
    if ! ot_ensure_pip_conf; then
        ot_warn "find-links konnte nicht in $OT_PIP_CONF eingetragen werden"
        return 1
    fi
    return 0
}

# ----------------------------------------------------------------------------
# Aufräumen: Installationen älterer Repo-Versionen (/opt/openwb-venv)
# ----------------------------------------------------------------------------
# Ältere Versionen dieses Repos haben openWB auf ein eigenes venv umgebogen:
# Unit-Dateien auf /opt/openwb-venv umgeschrieben, Pins aus requirements.txt
# entfernt, pip3-Wrapper und asyncio-Shim installiert. Das kollidiert mit dem
# openWB-eigenen venv. Alles wird hier auf den openWB-Urzustand zurückgestellt.

ot_legacy_venv_detected() {
    local f
    if [ -d "$OT_LEGACY_VENV" ]; then
        return 0
    fi
    for f in "$OT_OPENWB_DIR/data/config/openwb2.service" \
        "$OT_OPENWB_DIR/data/config/openwb-simpleAPI.service" \
        "$OT_SYSTEMD_DIR/openwbRemoteSupport.service" \
        "$OT_SYSTEMD_DIR/openwb2.service" "$OT_SYSTEMD_DIR/openwb-simpleAPI.service"; do
        if [ -f "$f" ] && ot_sudo grep -q "openwb-venv" "$f"; then
            return 0
        fi
    done
    if [ -f /usr/local/bin/pip3 ] && ot_sudo grep -q "openwb-venv" /usr/local/bin/pip3; then
        return 0
    fi
    if [ -f /usr/local/bin/openwb-activate ]; then
        return 0
    fi
    return 1
}

# wahr, wenn requirements.txt gegenüber HEAD Pins verloren hat
ot_requirements_unpinned() {
    local f="$OT_OPENWB_DIR/requirements.txt" head work
    [ -f "$f" ] || return 1
    head=$(ot_as_openwb git -C "$OT_OPENWB_DIR" show HEAD:requirements.txt 2>/dev/null | grep -c '==' || true)
    work=$(grep -c '==' "$f" 2>/dev/null || true)
    [ "${head:-0}" -gt "${work:-0}" ]
}

ot_cleanup_legacy_venv() {
    [ -d "$OT_OPENWB_DIR" ] || return 0
    ot_legacy_venv_detected || return 0
    ot_log "Installation einer älteren openwb-trixie-Version gefunden (/opt/openwb-venv) - stelle openWB-eigene Dateien wieder her"
    local changed=0 u etc tmpl
    for u in openwb2.service openwb-simpleAPI.service; do
        tmpl="$OT_OPENWB_DIR/data/config/$u"
        if [ -f "$tmpl" ] && ot_sudo grep -q "openwb-venv" "$tmpl"; then
            if ot_as_openwb git -C "$OT_OPENWB_DIR" checkout -- "data/config/$u"; then
                ot_log "  data/config/$u aus Git wiederhergestellt"
            else
                ot_warn "  data/config/$u konnte nicht wiederhergestellt werden"
            fi
        fi
    done
    if ot_requirements_unpinned; then
        if ot_as_openwb git -C "$OT_OPENWB_DIR" checkout -- requirements.txt; then
            ot_log "  requirements.txt (Versions-Pins) aus Git wiederhergestellt"
        fi
    fi
    # openWB erwartet Unit-Dateien als Symlink auf die Vorlagen in data/config/
    for u in openwb2.service openwb-simpleAPI.service; do
        etc="$OT_SYSTEMD_DIR/$u"
        tmpl="$OT_OPENWB_DIR/data/config/$u"
        [ -f "$tmpl" ] || continue
        if [ -L "$etc" ] && [ "$(readlink -f "$etc")" = "$(readlink -f "$tmpl")" ]; then
            continue
        fi
        if ot_sudo rm -f "$etc" && ot_sudo ln -s "$tmpl" "$etc"; then
            ot_log "  $u: Symlink auf openWB-Vorlage wiederhergestellt"
            changed=1
        fi
    done
    etc="$OT_SYSTEMD_DIR/openwbRemoteSupport.service"
    tmpl="$OT_OPENWB_DIR/data/config/openwbRemoteSupport.service"
    if [ -f "$etc" ] && [ -f "$tmpl" ] \
        && ot_sudo grep -q "openwb-venv" "$etc" && ! ot_sudo grep -q "openwb-venv" "$tmpl"; then
        if ot_sudo cp "$tmpl" "$etc"; then
            ot_log "  openwbRemoteSupport.service aus openWB-Vorlage wiederhergestellt"
            changed=1
        fi
    fi
    if [ -f /usr/local/bin/pip3 ] && ot_sudo grep -q "openwb-venv" /usr/local/bin/pip3; then
        ot_sudo rm -f /usr/local/bin/pip3
        ot_log "  pip3-Wrapper entfernt"
    fi
    if [ -f /usr/local/bin/openwb-activate ]; then
        ot_sudo rm -f /usr/local/bin/openwb-activate
        ot_log "  openwb-activate entfernt"
    fi
    if [ "$changed" = "1" ]; then
        ot_sudo systemctl daemon-reload || true
    fi
    if [ -d "$OT_LEGACY_VENV" ]; then
        ot_log "  $OT_LEGACY_VENV wird nicht mehr benötigt - entfernen mit: sudo rm -rf $OT_LEGACY_VENV"
        ot_log "  Die Python-Pakete stellt openWB jetzt selbst in $OT_OPENWB_DIR/.venvs bereit (beim nächsten Start)."
    fi
    return 0
}

# ----------------------------------------------------------------------------
# Aktivierte Feature-Patches reapplizieren (/opt/openwb-patches/enabled.conf)
# ----------------------------------------------------------------------------

ot_patch_get_field() {
    grep -m1 "^# $2:" "$1" 2>/dev/null | sed "s/^# $2: *//"
}

ot_apply_enabled_patches() {
    if [ ! -s "$OT_PATCH_CONF" ]; then
        return 0
    fi
    if [ ! -d "$OT_REPO_DIR/patches" ]; then
        ot_warn "Patch-Dateien nicht gefunden: $OT_REPO_DIR/patches"
        return 0
    fi
    export OPENWB_DIR="$OT_OPENWB_DIR" PATCHES_SRC_DIR="$OT_REPO_DIR" REPO_DIR="$OT_REPO_DIR"
    ot_log "Reappliziere aktivierte Feature-Patches..."
    local pid pfile f
    while IFS= read -r pid; do
        [ -n "$pid" ] || continue
        pfile=""
        for f in "$OT_REPO_DIR"/patches/*.sh; do
            [ -f "$f" ] || continue
            if [ "$(ot_patch_get_field "$f" Id)" = "$pid" ]; then
                pfile="$f"
                break
            fi
        done
        if [ -z "$pfile" ]; then
            ot_warn "Patch '$pid' nicht in $OT_REPO_DIR/patches gefunden"
            continue
        fi
        # shellcheck disable=SC1090
        if ! source "$pfile"; then
            ot_warn "Patch '$pid' konnte nicht geladen werden"
            continue
        fi
        if patch_check; then
            ot_log "  $pid: bereits aktiv"
        elif patch_apply; then
            ot_log "  $pid: angewendet"
            if [ -n "${PATCH_FILE:-}" ] && [ "${PATCH_FILE:0:1}" != "/" ] \
                && [ -e "$OT_OPENWB_DIR/$PATCH_FILE" ]; then
                ot_sudo chown -R "$OT_OPENWB_USER:$OT_OPENWB_USER" "$OT_OPENWB_DIR/$PATCH_FILE"
            fi
        else
            ot_warn "Patch '$pid' konnte nicht angewendet werden (openWB-Code geändert?)"
        fi
    done < "$OT_PATCH_CONF"
    # Dateien, die beim Patchen als root geschrieben wurden, gehören wieder openWB
    ot_sudo find "$OT_OPENWB_DIR/packages" "$OT_OPENWB_DIR/runs" -type f \
        ! -user "$OT_OPENWB_USER" -exec chown "$OT_OPENWB_USER:$OT_OPENWB_USER" {} + 2>/dev/null || true
    return 0
}

# ----------------------------------------------------------------------------
# System-Anpassungen
# ----------------------------------------------------------------------------

# Frühere Versionen dieses Repos haben openWBs automatische Neustarts in
# atreboot.sh unterdrückt (openWB startet das System neu, wenn es config.txt,
# den RAM-Disk-Eintrag in /etc/fstab oder seine Units geändert hat). Folge war,
# dass solche Änderungen erst beim nächsten manuellen Reboot gegriffen haben -
# für Nutzer wirkt es dann, als "passiert nichts". openWB darf sich wieder selbst
# neu starten: eine vorhandene Unterdrückung wird hier einmal zurückgenommen.
ot_restore_atreboot_reboots() {
    local f="$OT_OPENWB_DIR/runs/atreboot.sh"
    [ -f "$f" ] || return 0
    if ! grep -q 'reboot suppressed by openwb-trixie' "$f"; then
        return 0
    fi
    if ot_as_openwb git -C "$OT_OPENWB_DIR" checkout -- runs/atreboot.sh 2>/dev/null \
        && ! grep -q 'reboot suppressed by openwb-trixie' "$f"; then
        ot_log "atreboot.sh: Unterdrückung der automatischen Neustarts zurückgenommen"
        return 0
    fi
    # kein Git (oder checkout machen nichts): Original-Zeile direkt wiederherstellen
    if ot_sudo sed -i 's/echo "reboot suppressed by openwb-trixie"/sudo reboot now/g' "$f"; then
        ot_log "atreboot.sh: Unterdrückung zurückgenommen (ohne Git)"
    else
        ot_warn "atreboot.sh: Unterdrückung konnte nicht zurückgenommen werden"
    fi
}

# Auf Trixie führte die per SysV-Generator erzeugte Unit von mosquitto_local zu
# Problemen (Type=forking/PIDFile). native Unit erstellen, falls noch eine
# init.d-Variante ohne native Unit vorhanden ist.
ot_ensure_mosquitto_local_unit() {
    local unit="$OT_SYSTEMD_DIR/mosquitto_local.service"
    if [ -f "$unit" ] || [ ! -f /etc/init.d/mosquitto_local ]; then
        return 0
    fi
    ot_log "Erstelle native systemd Unit für mosquitto_local..."
    ot_sudo tee "$unit" > /dev/null << 'EOF'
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
    ot_sudo systemctl daemon-reload || true
    ot_sudo systemctl enable mosquitto_local >/dev/null 2>&1 || true
    ot_sudo systemctl mask mosquitto_local-sysv >/dev/null 2>&1 || true
}

ot_fix_homedir() {
    if [ -d "/home/$OT_OPENWB_USER" ]; then
        ot_sudo chown -R "$OT_OPENWB_USER:$OT_OPENWB_USER" "/home/$OT_OPENWB_USER" 2>/dev/null || true
    fi
}

# ----------------------------------------------------------------------------
# Hauptprogramm (Boot-Service / Post-Update-Hook)
# ----------------------------------------------------------------------------

ot_main() {
    if [ ! -d "$OT_OPENWB_DIR" ]; then
        ot_log "openWB ist nicht installiert - nichts zu tun"
        return 0
    fi
    # git als openwb ausführen: als root verweigert git wegen der Besitzverhältnisse
    ot_log "Laufzeit-Checks vor openwb2 (openWB $(ot_as_openwb git -C "$OT_OPENWB_DIR" log -1 --format=%h 2>/dev/null || echo '?'))"
    ot_cleanup_legacy_venv || ot_warn "Bereinigung der alten venv-Installation fehlgeschlagen"
    ot_ensure_wheels || ot_warn "lokale Wheels konnten nicht bereitgestellt werden"
    ot_restore_atreboot_reboots || true
    ot_ensure_mosquitto_local_unit || true
    # Patches fremder Herkunft: Fehler dürfen den Start nicht abbrechen
    (set +e; ot_apply_enabled_patches) || true
    ot_fix_homedir
    ot_sudo systemctl daemon-reload 2>/dev/null || true
    ot_log "fertig"
    return 0
}
