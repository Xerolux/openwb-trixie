#!/bin/bash
# ============================================================================
# Test der Legacy-Wallbox-Patch-Skripte (patches/08, 09, 10)
# ============================================================================
# Simuliert eine openWB-Installation in einem Sandkasten und prüft:
#   - frische Installation
#   - Bestandsinstallation mit VERALTETEN Dateien (alter Marker angehängt) wird
#     als veraltet erkannt und aktualisiert (damit Fixes wie #14 ankommen)
#   - Bestandsinstallation mit aktuellen Dateien wird nicht unnötig neu kopiert
#   - Revert
#   - fehlendes Repo -> Fehlermeldung statt Absturz
#
#   bash tests/legacy_patch_test.sh
# ============================================================================
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# Stand VOR dem Fix von Issue #14 (letzter main-Commit davor) als "veraltete" Version;
# fest per Commit, damit der Test auch nach dem Merge auf main gültig bleibt.
OLD_REF=c671d0fc8fcff6089dcc690e418755bc85c6270b
WORK="$(mktemp -d /tmp/openwb-patch-test.XXXXXX)"
# sudo im Sandkasten auf identity mappen
mkdir -p "$WORK/bin"
printf '#!/bin/bash\nexec "$@"\n' > "$WORK/bin/sudo"
chmod +x "$WORK/bin/sudo"
export PATH="$WORK/bin:$PATH"
export OPENWB_DIR="$WORK/openwb" REPO_DIR="$REPO_DIR"
trap 'rm -rf "$WORK"' EXIT

pass=0; fail=0
ok()   { pass=$((pass+1)); echo "  PASS: $*"; }
bad()  { fail=$((fail+1)); echo "  FAIL: $*"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1  [$2]"; fi; }

for p in 08-legacy-wallbox-goe.sh 09-legacy-wallbox-keba.sh 10-legacy-wallbox-simpleevse.sh; do
    echo "### $p"
    # shellcheck source=/dev/null
    source "$REPO_DIR/patches/$p"
    DST="$OPENWB_DIR/packages/modules/chargepoints/$PATCH_MODULE"
    SRC_DIR="$REPO_DIR/openwb_legacy_wallboxes_evcc_optimized/packages/modules/chargepoints/$PATCH_MODULE"

    check "Repo über REPO_DIR gefunden" '_patch_dirs'
    check "nicht installiert: patch_check != 0" '! patch_check'
    out=$(patch_apply); check "patch_apply (frisch)" '[[ "$out" == *"OK:"* ]] && patch_check'
    check "alle .py-Dateien kopiert, kein Marker angehängt" 'for f in "$SRC_DIR"/*.py; do cmp -s "$f" "$DST/$(basename "$f")" || exit 1; done; ! grep -rq "$PATCH_MARKER" "$DST"'
    out=$(patch_apply); check "erneut: 'Bereits installiert'" '[[ "$out" == *"Bereits installiert"* ]]'

    # Bestand mit ALTEN Dateien (aus main) + altem Marker, wie frühere Versionen es hinterlassen haben
    mkdir -p "$DST"
    git -C "$REPO_DIR" show "$OLD_REF:openwb_legacy_wallboxes_evcc_optimized/packages/modules/chargepoints/$PATCH_MODULE/config.py" > "$DST/config.py" 2>/dev/null \
        || printf 'old\n' > "$DST/config.py"
    echo "$PATCH_MARKER" >> "$DST/chargepoint_module.py"
    check "veraltete Datei erkannt: patch_check != 0" '! patch_check'
    check "_patch_outdated_files nennt config.py" '[[ "$(_patch_outdated_files)" == *config.py* ]]'
    out=$(patch_apply); check "patch_apply aktualisiert" '[[ "$out" == *"Aktualisiert"* ]] && patch_check'
    check "altem Marker entfernt" '! grep -q "$PATCH_MARKER" "$DST/chargepoint_module.py"'

    # aktueller Stand + alter Marker (vom früheren patch_apply): gilt als aktuell, kein Neukopieren
    echo "$PATCH_MARKER" >> "$DST/chargepoint_module.py"
    before=$(stat -c %Y "$DST/config.py")
    check "aktueller Stand + alter Marker: patch_check" 'patch_check'
    out=$(patch_apply); check "kein Neukopieren nötig" '[[ "$out" == *"Bereits installiert"* ]]'

    out=$(patch_revert); check "patch_revert" '[[ "$out" == *"Revert OK"* ]] && [ ! -d "$DST" ]'
    check "danach: patch_check != 0" '! patch_check'
done

echo "### fehlendes Repo"
# Skript ohne daneben liegendes Repo laden; auf echten openWB-Boxen greift der
# Fallback /home/openwb/openwb-trixie, dann ist der Fall dort nicht prüfbar.
mkdir -p "$WORK/elsewhere"
cp "$REPO_DIR/patches/08-legacy-wallbox-goe.sh" "$WORK/elsewhere/"
if [ -d /home/openwb/openwb-trixie/openwb_legacy_wallboxes_evcc_optimized ]; then
    echo "  INFO: /home/openwb/openwb-trixie existiert hier - Fall übersprungen"
else
    run_without_repo() {
        (cd /tmp && REPO_DIR=/nonexistent PATCHES_SRC_DIR=/nonexistent bash -c '
            OPENWB_DIR="'"$WORK"'/openwb" source "'"$WORK"'/elsewhere/08-legacy-wallbox-goe.sh"; '"$1")
    }
    if out=$(run_without_repo _patch_dirs); then rc=0; else rc=$?; fi
    check "_patch_dirs ohne Repo: rc 1" '[ $rc = 1 ]'
    if out=$(run_without_repo patch_apply); then rc=0; else rc=$?; fi
    check "patch_apply ohne Repo: Fehlermeldung, rc 1" '[ $rc = 1 ] && [[ "$out" == *FEHLER* ]]'
fi

echo
echo "### Ergebnis: $pass PASS, $fail FAIL"
[ "$fail" = 0 ]
