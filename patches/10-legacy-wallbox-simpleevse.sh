#!/bin/bash
# ============================================================================
# Patch: Legacy Wallbox - SimpleEVSE WiFi evcc-geprüft
# ============================================================================
# Id: legacy-wallbox-simpleevse
# Name: SimpleEVSE WiFi Legacy evcc-geprüft
# Desc: SimpleEVSE WiFi per HTTP-API (/getParameters, /setCurrent, /setStatus),
#       Phasenerkennung best-effort, kompatibel mit openWB 1.9 Pfaden.
# File: packages/modules/chargepoints/legacy_simpleevse_evcc/
# ============================================================================

PATCH_ID="legacy-wallbox-simpleevse"
PATCH_NAME="SimpleEVSE WiFi Legacy evcc-geprüft"
PATCH_DESC="SimpleEVSE WiFi HTTP-API, setStatus/setCurrent, best-effort Phasen"
PATCH_MODULE="legacy_simpleevse_evcc"
# Marker aus früheren Versionen (wurde an chargepoint_module.py angehängt); wird
# beim Vergleich installierter Dateien ignoriert.
PATCH_MARKER="# openwb-trixie-patch: legacy-wallbox-simpleevse"

# Die Logik ab hier ist in 08/09/10 identisch (immer alle drei ändern).
# Installation per Kopieren der .py-Dateien aus dem Repo in openWB.
# "aktiv" = jede .py-Datei aus dem Repo ist unverändert installiert. So wird eine
# geänderte Repo-Version (z.B. ein Fix in config.py) beim nächsten Apply neu
# installiert (Installer/Patch-Menü, bzw. der Boot-Service vor openwb2), statt
# wegen eines alten Markers übersprungen zu werden.

_repo_base() {
    local base
    base="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." 2>/dev/null && pwd)"
    if [ -n "$base" ] && [ -d "$base/openwb_legacy_wallboxes_evcc_optimized" ]; then
        echo "$base"
        return 0
    fi
    if [ -n "${PATCHES_SRC_DIR:-}" ] && [ -d "${PATCHES_SRC_DIR}/openwb_legacy_wallboxes_evcc_optimized" ]; then
        echo "$PATCHES_SRC_DIR"
        return 0
    fi
    if [ -n "${REPO_DIR:-}" ] && [ -d "${REPO_DIR}/openwb_legacy_wallboxes_evcc_optimized" ]; then
        echo "$REPO_DIR"
        return 0
    fi
    if [ -d "/home/openwb/openwb-trixie/openwb_legacy_wallboxes_evcc_optimized" ]; then
        echo "/home/openwb/openwb-trixie"
        return 0
    fi
    return 1
}

patch_meta() {
    echo "id:   $PATCH_ID"
    echo "name: $PATCH_NAME"
    echo "desc: $PATCH_DESC"
    echo "module: $PATCH_MODULE"
}

# setzt PATCH_SRC (Repo) und PATCH_DST (openWB); Rückgabe 1, wenn das Repo fehlt
_patch_dirs() {
    local repo
    repo=$(_repo_base) || return 1
    PATCH_SRC="$repo/openwb_legacy_wallboxes_evcc_optimized/packages/modules/chargepoints/$PATCH_MODULE"
    PATCH_DST="${OPENWB_DIR:-/var/www/html/openWB}/packages/modules/chargepoints/$PATCH_MODULE"
    [ -d "$PATCH_SRC" ]
}

# Namen der installierten Dateien, die fehlen oder von der Repo-Quelle abweichen
_patch_outdated_files() {
    local f name
    for f in "$PATCH_SRC"/*.py; do
        [ -f "$f" ] || continue
        name="$(basename "$f")"
        if [ ! -f "$PATCH_DST/$name" ]; then
            echo "$name"
            continue
        fi
        # alten Marker aus früheren Versionen vor dem Vergleich entfernen
        if ! diff -q <(grep -v -F "$PATCH_MARKER" "$PATCH_DST/$name") "$f" >/dev/null 2>&1; then
            echo "$name"
        fi
    done
}

patch_check() {
    _patch_dirs || return 1
    [ -d "$PATCH_DST" ] || return 1
    [ -z "$(_patch_outdated_files)" ]
}

patch_apply() {
    local f outdated
    if ! _patch_dirs; then
        echo "  FEHLER: Quell-Dateien fuer $PATCH_MODULE nicht gefunden (Repository openwb-trixie)"
        return 1
    fi
    if patch_check; then
        echo "  Bereits installiert: $PATCH_NAME"
        return 0
    fi
    outdated="$(_patch_outdated_files | tr '\n' ' ')"
    echo "  Installiere $PATCH_NAME nach $PATCH_DST"
    [ -d "$PATCH_DST" ] && echo "  Aktualisiert: $outdated"
    sudo mkdir -p "$PATCH_DST"
    for f in "$PATCH_SRC"/*.py; do
        [ -f "$f" ] || continue
        sudo cp "$f" "$PATCH_DST/$(basename "$f")"
    done
    if patch_check; then
        echo "  OK: $PATCH_NAME installiert ($PATCH_DST)"
        return 0
    else
        echo "  FEHLER: Installation konnte nicht verifiziert werden"
        return 1
    fi
}

patch_revert() {
    if [ -d "${OPENWB_DIR:-/var/www/html/openWB}/packages/modules/chargepoints/$PATCH_MODULE" ]; then
        sudo rm -rf "${OPENWB_DIR:-/var/www/html/openWB}/packages/modules/chargepoints/$PATCH_MODULE"
        echo "  Revert OK: $PATCH_NAME entfernt"
    else
        echo "  Revert OK: $PATCH_NAME war nicht installiert"
    fi
    return 0
}

if [[ "${BASH_SOURCE[0]}" != "${0}" ]]; then
    true
else
    patch_meta
fi
