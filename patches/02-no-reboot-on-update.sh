#!/bin/bash
# ============================================================================
# Patch: Kein Reboot nach Update
# ============================================================================
# Id: no-reboot-on-update
# Name: Kein Reboot nach Update
# Desc: Ersetzt 'sudo reboot now &' in update_self.sh durch einen Neustart der
#       openWB-Services. Spart Wartezeit, besonders bei Multi-Wallbox-Setups.
# File: runs/update_self.sh
#
# openWB setzt update_self.sh bei jedem Update zurück; der Patch wird vom
# Boot-Service vor openwb2 reappliziert. Sicherungen im openWB-Verzeichnis sind
# deshalb nicht nötig (Git hat das Original) und würden sich bei jedem Update
# ansammeln.
# ============================================================================

PATCH_ID="no-reboot-on-update"
PATCH_NAME="Kein Reboot nach Update"
PATCH_DESC="Ersetzt reboot durch Service-Neustart (schneller, kein Warten)"
PATCH_FILE="runs/update_self.sh"

# Original-Zeile in update_self.sh (am Ende von Abschnitt "5. rebooting system")
MARKER_ORIGINAL='sudo reboot now &'
# Diese drei Zeilen ersetzen die Original-Zeile - als Block, Einrückung bleibt erhalten
MARKER_PATCHED='# openwb-trixie-patch: no-reboot-on-update'
RESTART_LINES=(
    "sudo systemctl restart openwb2"
    "sudo systemctl restart openwb-simpleAPI"
)

patch_meta() {
    echo "id:   $PATCH_ID"
    echo "name: $PATCH_NAME"
    echo "desc: $PATCH_DESC"
    echo "file: $PATCH_FILE"
}

_patch_target() {
    echo "${OPENWB_DIR:-/var/www/html/openWB}/$PATCH_FILE"
}

# update_self.sh ist ein Shell-Skript: nach apply/revert muss es syntaktisch gültig bleiben
_patch_syntax_ok() {
    bash -n "$1" 2>/dev/null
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

    # Die Original-Zeile ist tab-eingerückt; wörtlich vergleichen (keine Regex-Sonderzeichen enthalten)
    count=$(grep -cE '^[[:space:]]*sudo reboot now &[[:space:]]*$' "$target" 2>/dev/null || true)
    if [ "$count" != "1" ]; then
        echo "  WARNUNG: Original-Zeile ${count}x gefunden (erwartet 1x) - openWB-Code geändert?"
        echo "  Suche nach: $MARKER_ORIGINAL"
        return 1
    fi

    # Einrückung der Original-Zeile wird für alle drei neuen Zeilen übernommen
    sudo sed -i -E \
        "s|^([[:space:]]*)sudo reboot now &[[:space:]]*$|\1${MARKER_PATCHED}\n\1${RESTART_LINES[0]}\n\1${RESTART_LINES[1]}|" \
        "$target"

    if ! patch_check || ! _patch_syntax_ok "$target"; then
        echo "  FEHLER: Patch ergibt kein gültiges Skript - wird zurückgenommen"
        patch_revert
        return 1
    fi

    echo "  OK: $PATCH_NAME angewendet (reboot -> Service-Neustart)"
    return 0
}

patch_revert() {
    local target tmp
    target=$(_patch_target)
    if [ ! -f "$target" ]; then
        return 0
    fi

    if ! patch_check; then
        echo "  Patch nicht aktiv: $PATCH_NAME"
        return 0
    fi

    # Nur die drei eingefügten Zeilen (Marker + Neustarts) werden wieder durch die
    # Original-Zeile ersetzt - nichts anderes in der Datei wird angefasst.
    tmp=$(mktemp) || return 1
    if ! awk -v m="$MARKER_PATCHED" -v r1="${RESTART_LINES[0]}" -v r2="${RESTART_LINES[1]}" -v orig="$MARKER_ORIGINAL" '
        index($0, m) > 0 {
            line = $0
            match(line, /^[ \t]*/)
            ind = substr(line, 1, RLENGTH)
            if ((getline l1) <= 0 || (getline l2) <= 0) { bad = 1; print line; print l1; exit }
            l1n = l1; sub(/^[ \t]+/, "", l1n); sub(/[ \t]+$/, "", l1n)
            l2n = l2; sub(/^[ \t]+/, "", l2n); sub(/[ \t]+$/, "", l2n)
            if (l1n != r1 || l2n != r2) { bad = 1; print line; print l1; print l2; next }
            print ind orig
            next
        }
        { print }
        END { exit bad }
    ' "$target" > "$tmp"; then
        rm -f "$tmp"
        echo "  FEHLER beim Revert: eingefügte Zeilen nicht wie erwartet - Datei unverändert"
        echo "  ggf. mit Git wiederherstellen: git -C ${OPENWB_DIR:-/var/www/html/openWB} checkout -- $PATCH_FILE"
        return 1
    fi
    sudo cp "$tmp" "$target"
    rm -f "$tmp"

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
