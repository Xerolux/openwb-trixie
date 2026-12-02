#!/bin/bash
# ============================================================================
# openwb-trixie Boot-Skript (openwb-trixie-boot.service)
# ============================================================================
# Läuft bei jedem Systemstart VOR openwb2.service:
#   1. Installationen älterer Repo-Versionen (/opt/openwb-venv) bereinigen
#   2. Lokale Wheels für das openWB-eigenes venv bereitstellen (64-bit Pi)
#   3. Aktivierte Feature-Patches reapplizieren (openWB setzt den Quellcode
#      bei jedem Update mit "git checkout --force" zurück)
#   4. System-Anpassung (native mosquitto_local-Unit); eine von früheren
#      Versionen eingetragene Unterdrückung von openWBs automatischen Neustarts
#      in atreboot.sh wird einmalig zurückgenommen
#
# Die Logik steckt in lib/openwb-runtime.sh. Bevorzugt wird die Version aus
# dem Repository (aktuell), sonst die Installationskopie in /opt/openwb-trixie.
#
# Log: journalctl -u openwb-trixie-boot.service
# Manuell: sudo /opt/openwb-trixie/boot.sh
# ============================================================================

set -Eeo pipefail

_ot_lib_found=0
for _d in "${OPENWB_TRIXIE_REPO_DIR:-}" "/home/${OPENWB_USER:-openwb}/openwb-trixie" \
    "/opt/openwb-trixie" "$(cd "$(dirname "${BASH_SOURCE[0]}")" 2>/dev/null && pwd)"; do
    if [ -n "$_d" ] && [ -f "$_d/lib/openwb-runtime.sh" ]; then
        # shellcheck source=/dev/null
        source "$_d/lib/openwb-runtime.sh"
        _ot_lib_found=1
        break
    fi
done

if [ "$_ot_lib_found" != "1" ]; then
    echo "[openwb-trixie] WARNUNG: lib/openwb-runtime.sh nicht gefunden" \
         "(geprüft: /home/openwb/openwb-trixie, /opt/openwb-trixie) - überspringe" >&2
    exit 0
fi

ot_main "$@"
