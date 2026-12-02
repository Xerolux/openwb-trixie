#!/bin/bash
# ============================================================================
# Patch: Secondary-Wallbox auch auf Beta/master mit updaten
# ============================================================================
# Id: force-secondary-update
# Name: Sekundäre Wallbox immer updaten
# Desc: openWB schickt das Update an eine Secondary-Wallbox nur, wenn diese den
#       Zweig "Release" meldet. Dieser Patch erlaubt zusätzlich "Beta" und
#       "master" (Test). Die Secondary wird dann beim Update-Knopf der Primary
#       auf den HEAD ihres eigenen Zweigs gehoben und startet neu.
# File: packages/helpermodules/command.py
# ============================================================================

PATCH_ID="force-secondary-update"
PATCH_NAME="Sekundäre Wallbox immer updaten"
PATCH_DESC="Secondary-Wallbox auch auf Beta/master automatisch mit updaten"
PATCH_FILE="packages/helpermodules/command.py"

# So sieht die Original-Bedingung aus (systemUpdate(), ca. Zeile 995):
#     if (
#         cp.chargepoint.chargepoint_module.config.type == 'external_openwb' and
#         cp.chargepoint.chargepoint_module.config.configuration.duo_num == 0 and
#         cp.chargepoint.data.get.current_branch == "Release"
#     ):
# Ersetzt wird NUR der Vergleich - alles andere (und damit die Syntax) bleibt.
MARKER_ORIGINAL='cp.chargepoint.data.get.current_branch == "Release"'
MARKER_PATCHED='# openwb-trixie-patch: force-secondary-update'
REPLACEMENT='cp.chargepoint.data.get.current_branch in ("Release", "Beta", "master")  # openwb-trixie-patch: force-secondary-update'

# Python für den Syntax-Check (nicht das openWB-venv, das existiert evtl. gerade nicht)
PATCH_PYTHON="${OPENWB_SYSTEM_PYTHON:-/usr/bin/python3}"

patch_meta() {
    echo "id:   $PATCH_ID"
    echo "name: $PATCH_NAME"
    echo "desc: $PATCH_DESC"
    echo "file: $PATCH_FILE"
}

_patch_target() {
    echo "${OPENWB_DIR:-/var/www/html/openWB}/$PATCH_FILE"
}

# Datei muss syntaktisch gültiges Python bleiben
_patch_syntax_ok() {
    "$PATCH_PYTHON" - "$1" <<'PY'
import ast
import sys
try:
    with open(sys.argv[1], encoding="utf-8") as f:
        ast.parse(f.read())
except (SyntaxError, OSError):
    sys.exit(1)
PY
}

patch_check() {
    local target
    target=$(_patch_target)
    if [ ! -f "$target" ]; then
        return 1
    fi
    grep -qF "$MARKER_PATCHED" "$target" 2>/dev/null
}

patch_apply() {
    local target count
    target=$(_patch_target)
    if [ ! -f "$target" ]; then
        echo "  FEHLER: $target nicht gefunden"
        return 1
    fi

    if patch_check; then
        echo "  Bereits gepatcht: $PATCH_NAME"
        return 0
    fi

    count=$(grep -cF "$MARKER_ORIGINAL" "$target" 2>/dev/null || true)
    if [ "$count" != "1" ]; then
        echo "  WARNUNG: Original-Stelle ${count}x gefunden (erwartet 1x) - openWB-Code geändert?"
        echo "  Suche nach: $MARKER_ORIGINAL"
        return 1
    fi

    # Einrückung der Zeile bleibt erhalten, nur der Vergleich wird ersetzt
    sudo sed -i -E \
        "s|^([[:space:]]*)cp\.chargepoint\.data\.get\.current_branch == \"Release\"[[:space:]]*\$|\1${REPLACEMENT}|" \
        "$target"

    if ! patch_check; then
        echo "  FEHLER: Patch konnte nicht angewendet werden"
        return 1
    fi
    if ! _patch_syntax_ok "$target"; then
        echo "  FEHLER: gepatchte Datei ist syntaktisch ungültig - Patch wird zurückgenommen"
        patch_revert
        return 1
    fi

    echo "  OK: $PATCH_NAME angewendet (Release, Beta, master)"
    return 0
}

patch_revert() {
    local target
    target=$(_patch_target)
    if [ ! -f "$target" ]; then
        return 0
    fi

    if ! patch_check; then
        echo "  Patch nicht aktiv: $PATCH_NAME"
        return 0
    fi

    # Die Zeile mit unserem Marker wird komplett durch die Original-Bedingung ersetzt
    sudo sed -i -E \
        "s|^([[:space:]]*).*[[:space:]]${MARKER_PATCHED}[[:space:]]*\$|\1${MARKER_ORIGINAL}|" \
        "$target"

    if patch_check; then
        echo "  FEHLER beim Revert"
        return 1
    fi
    if ! _patch_syntax_ok "$target"; then
        echo "  WARNUNG: Datei nach Revert syntaktisch ungültig - mit Git wiederherstellen:"
        echo "  git -C ${OPENWB_DIR:-/var/www/html/openWB} checkout -- $PATCH_FILE"
        return 1
    fi

    echo "  Revert OK: $PATCH_NAME"
    return 0
}

if [[ "${BASH_SOURCE[0]}" != "${0}" ]]; then
    true
else
    patch_meta
fi
