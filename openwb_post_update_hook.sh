#!/bin/bash
# ============================================================================
# openwb-trixie Post-Update-Hook (manueller Weg nach einem openWB-Update)
# ============================================================================
# openWB ruft diese Datei NICHT selbst auf. Nach einem openWB-Update reicht
# normalerweise der Neustart: der Boot-Service (openwb-trixie-boot.service)
# erledigt vor jedem Start von openwb2 dieselben Schritte. Dieses Skript ist
# der manuelle Weg ohne Reboot:
#   1. Laufzeit-Checks (Bereinigung, Wheels, Patches)  -> lib/openwb-runtime.sh
#   2. PHP Upload-Limit
#   3. openWB-Services neu starten
#
# Aufruf:  sudo bash openwb_post_update_hook.sh
# Installation (macht install.sh): Kopie nach
#          /var/www/html/openWB/data/config/post-update.sh
# ============================================================================

set -Eeo pipefail

ot_log() { echo "[openwb-trixie] $*"; }
ot_warn() { echo "[openwb-trixie] WARNUNG: $*" >&2; }
# wird von lib/openwb-runtime.sh identisch überschrieben; hier als Fallback
ot_sudo() {
    if [ "$(id -u)" = "0" ]; then "$@"; else sudo "$@"; fi
}

if [ "$(id -u)" != "0" ] && ! sudo -n true 2>/dev/null; then
    echo "Bitte als root oder mit sudo ausführen (sudo -n funktioniert nicht)." >&2
    exit 1
fi

# Bibliothek finden: Repo (aktuell) bevorzugt, sonst Installationskopie
_ot_lib_found=0
for _d in "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)" \
    "/home/${OPENWB_USER:-openwb}/openwb-trixie" "/opt/openwb-trixie"; do
    if [ -n "$_d" ] && [ -f "$_d/lib/openwb-runtime.sh" ]; then
        # shellcheck source=/dev/null
        source "$_d/lib/openwb-runtime.sh"
        _ot_lib_found=1
        break
    fi
done
if [ "$_ot_lib_found" != "1" ]; then
    ot_warn "lib/openwb-runtime.sh nicht gefunden - nur PHP-Limit und Service-Neustart"
fi

if [ "$_ot_lib_found" = "1" ]; then
    ot_log "=== Post-Update Hook gestartet ==="
    ot_main
fi

# PHP Upload-Limit (openWB setzt es nur für PHP 7.x)
php_ver=$(php -r 'echo PHP_MAJOR_VERSION . "." . PHP_MINOR_VERSION;' 2>/dev/null || true)
php_ini="/etc/php/${php_ver:-}/apache2/conf.d/20-uploadlimit.ini"
if [ -n "$php_ver" ] && [ -d "$(dirname "$php_ini")" ] \
    && { [ ! -f "$php_ini" ] || ! grep -q '^upload_max_filesize = 300M' "$php_ini" 2>/dev/null; }; then
    if printf 'upload_max_filesize = 300M\npost_max_size = 300M\n' | ot_sudo tee "$php_ini" > /dev/null; then
        ot_log "PHP Upload-Limit gesetzt (300M)"
        ot_sudo systemctl reload apache2 2>/dev/null || true
    fi
fi

# openWB-Services neu starten (die Patches werden erst beim Start geladen)
for _svc in openwb2 openwb-simpleAPI openwbRemoteSupport; do
    if ot_sudo systemctl is-enabled "$_svc" >/dev/null 2>&1; then
        ot_log "Starte $_svc neu..."
        ot_sudo systemctl restart "$_svc" 2>/dev/null || ot_warn "$_svc konnte nicht neu gestartet werden"
    fi
done

ot_log "=== Post-Update Hook abgeschlossen ==="
exit 0
