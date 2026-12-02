#!/bin/bash
# ============================================================================
# Test der Code-Patches gegen echte openWB-Dateien
# ============================================================================
#   patches/01-force-secondary-update.sh   -> packages/helpermodules/command.py
#   patches/02-no-reboot-on-update.sh      -> runs/update_self.sh
#
# Die openWB-Dateien werden von GitHub geladen (master) oder aus einem lokalen
# openWB-Checkout genommen: OPENWB_CORE_DIR=/pfad/zu/openWB (mit packages/ und runs/).
#
#   bash tests/patches_test.sh
# ============================================================================
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
WORK="$(mktemp -d /tmp/openwb-patch-test.XXXXXX)"
# sudo im Sandkasten auf identity mappen
mkdir -p "$WORK/bin"
printf '#!/bin/bash\nexec "$@"\n' > "$WORK/bin/sudo"
chmod +x "$WORK/bin/sudo"
export PATH="$WORK/bin:$PATH"
export OPENWB_DIR="$WORK/openwb"
trap 'rm -rf "$WORK"' EXIT
BASE_URL="https://raw.githubusercontent.com/openWB/core/master"
PYTHON="${OPENWB_SYSTEM_PYTHON:-/usr/bin/python3}"

fetch() {  # fetch <pfad im openWB-Repo> <zieldatei>
    mkdir -p "$(dirname "$2")"
    if [ -n "${OPENWB_CORE_DIR:-}" ]; then
        cp "${OPENWB_CORE_DIR%/}/$1" "$2"
    else
        curl -fsSL --max-time 30 "$BASE_URL/$1" -o "$2"
    fi
}

pass=0; fail=0
ok()   { pass=$((pass+1)); echo "  PASS: $*"; }
bad()  { fail=$((fail+1)); echo "  FAIL: $*"; }
check(){ if eval "$2"; then ok "$1"; else bad "$1  [$2]"; fi; }

# ---------------------------------------------------------------------------
echo "### 01-force-secondary-update (packages/helpermodules/command.py)"
C="$OPENWB_DIR/packages/helpermodules/command.py"
fetch packages/helpermodules/command.py "$C"
cp "$C" "$WORK/command.py.orig"
# shellcheck source=/dev/null
source "$REPO_DIR/patches/01-force-secondary-update.sh"
ORIG='cp.chargepoint.data.get.current_branch == "Release"'
MARK='# openwb-trixie-patch: force-secondary-update'
check "Original-Zeile im aktuellen openWB genau 1x" '[ "$(grep -cF "$ORIG" "$C")" = "1" ]'
check "ungepatcht: patch_check != 0" '! patch_check'
patch_apply >/dev/null; check "patch_apply" 'patch_check'
check "Bedingung ersetzt" 'grep -qF "current_branch in (\"Release\", \"Beta\", \"master\")  $MARK" "$C" && ! grep -qF "$ORIG" "$C"'
check "gültiges Python" '"$PYTHON" -c "import ast,sys; ast.parse(open(sys.argv[1]).read())" "$C"'
out=$(patch_apply); check "erneut: 'Bereits gepatcht'" '[[ "$out" == *"Bereits gepatcht"* ]]'
check "keine Sicherungsdateien im openWB-Baum" '[ -z "$(find "$OPENWB_DIR" -name "*.pre-*")" ]'
patch_revert >/dev/null; check "patch_revert" '! patch_check'
check "nach Revert identisch mit Original" 'cmp -s "$C" "$WORK/command.py.orig"'
# openWB hat die Stelle geändert -> Patch muss ablehnen, nichts korrumpieren
sed -i "s/cp.chargepoint.data.get.current_branch == \"Release\"/SOMETHING_ELSE == \"Release\"/" "$C"
if out=$(patch_apply); then rc=0; else rc=$?; fi
check "geänderter Code: rc 1 + WARNUNG, Datei unverändert" '[ $rc = 1 ] && [[ "$out" == *WARNUNG* ]] && grep -q SOMETHING_ELSE "$C" && ! patch_check'

# ---------------------------------------------------------------------------
echo "### 02-no-reboot-on-update (runs/update_self.sh)"
U="$OPENWB_DIR/runs/update_self.sh"
fetch runs/update_self.sh "$U"
cp "$U" "$WORK/update_self.sh.orig"
# shellcheck source=/dev/null
source "$REPO_DIR/patches/02-no-reboot-on-update.sh"
check "Original-Zeile im aktuellen openWB genau 1x" '[ "$(grep -cE "^[[:space:]]*sudo reboot now &[[:space:]]*$" "$U")" = "1" ]'
check "ungepatcht: patch_check != 0" '! patch_check'
patch_apply >/dev/null; rc=$?; check "patch_apply" '[ $rc = 0 ] && patch_check'
check "gültiges Shell-Skript" 'bash -n "$U"'
check "kein reboot mehr" '! grep -qE "^[[:space:]]*sudo reboot now" "$U"'
check "Marker + 2 Neustarts direkt nacheinander" 'grep -A2 -F "# openwb-trixie-patch: no-reboot-on-update" "$U" | sed -n "2p;3p" | grep -qE "systemctl restart openwb(-simpleAPI)?$"'
check "keine Sicherungsdateien im openWB-Baum" '[ -z "$(find "$OPENWB_DIR" -name "*.pre-*")" ]'
out=$(patch_apply); check "erneut: 'Bereits gepatcht'" '[[ "$out" == *"Bereits gepatcht"* ]]'
echo "  --- gepatchter Block ---"; grep -n -B4 -A3 -F "# openwb-trixie-patch: no-reboot-on-update" "$U" | sed 's/^/  | /'
# simuliertes openWB-Update an anderer Stelle: Revert darf nur unseren Block anfassen
sed -i 's/^echo "#### running update ####"/echo "#### running update (geaendert) ####"/' "$U"
patch_revert >/dev/null; rc=$?; check "patch_revert" '[ $rc = 0 ] && ! patch_check'
check "nach Revert identisch bis auf die fremde Änderung" 'diff <(sed "s/ (geaendert)//" "$U") "$WORK/update_self.sh.orig" >/dev/null'
check "gültiges Shell-Skript" 'bash -n "$U"'
# Marker ohne die beiden Neustart-Zeilen -> Revert muss ablehnen, Datei unverändert
patch_apply >/dev/null
sed -i '/sudo systemctl restart openwb-simpleAPI/d' "$U"
cp "$U" "$WORK/update_self.sh.broken"
if out=$(patch_revert); then rc=0; else rc=$?; fi
check "Revert bei verändertem Block: rc 1, Datei unverändert" '[ $rc = 1 ] && cmp -s "$U" "$WORK/update_self.sh.broken" && [[ "$out" == *FEHLER* ]]'
# Original-Zeile fehlt -> apply muss ablehnen
cp "$WORK/update_self.sh.orig" "$U"
sed -i 's/sudo reboot now &/echo "kein reboot"/' "$U"
cp "$U" "$WORK/update_self.sh.noreboot"
if out=$(patch_apply); then rc=0; else rc=$?; fi
check "ohne Original-Zeile: rc 1 + WARNUNG, Datei unverändert" '[ $rc = 1 ] && [[ "$out" == *WARNUNG* ]] && cmp -s "$U" "$WORK/update_self.sh.noreboot"'

echo
echo "### Ergebnis: $pass PASS, $fail FAIL"
[ "$fail" = 0 ]
