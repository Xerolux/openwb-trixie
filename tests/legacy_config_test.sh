#!/bin/bash
# ============================================================================
# Regressionstest für die Legacy-Wallbox-Module (Issue #14)
# ============================================================================
# openWB instanziiert ein Ladepunktmodul so (helpermodules/subdata.py):
#     config = dataclass_from_dict(mod.chargepoint_descriptor.configuration_factory, payload)
# und beim Anlegen eines Ladepunkts (helpermodules/command.py):
#     asdict(module.chargepoint_descriptor.configuration_factory())
# Dieser Test führt genau diese Aufrufe mit openWBs echten Funktionen aus.
#
# Die drei benötigten openWB-Dateien werden von GitHub geladen, alternativ per
# OPENWB_CORE_DIR=/pfad/zu/openWB/packages aus einem Checkout genommen.
#
#   bash tests/legacy_config_test.sh
# ============================================================================
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SRC="$REPO_DIR/openwb_legacy_wallboxes_evcc_optimized/packages/modules/chargepoints"
WORK="$(mktemp -d /tmp/openwb-legacy-test.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
BASE_URL="https://raw.githubusercontent.com/openWB/core/master/packages"

fetch() {  # fetch <pfad unter packages> <zieldatei>
    local src="$1" dst="$2"
    mkdir -p "$(dirname "$dst")"
    if [ -n "${OPENWB_CORE_DIR:-}" ]; then
        cp "${OPENWB_CORE_DIR%/}/$src" "$dst"
    else
        curl -fsSL --max-time 30 "$BASE_URL/$src" -o "$dst"
    fi
}

# minimale Paketstruktur mit den echten openWB-Dateien
cd "$WORK"
mkdir -p control/chargepoint modules/common modules/chargepoints dataclass_utils
touch control/__init__.py control/chargepoint/__init__.py modules/__init__.py \
    modules/common/__init__.py modules/chargepoints/__init__.py dataclass_utils/__init__.py
fetch dataclass_utils/_dataclass_from_dict.py dataclass_utils/_dataclass_from_dict.py
fetch dataclass_utils/_dataclass_asdict.py dataclass_utils/_dataclass_asdict.py
fetch modules/common/abstract_chargepoint.py modules/common/abstract_chargepoint.py
fetch control/chargepoint/charging_type.py control/chargepoint/charging_type.py

# Legacymodule aus dem Repo (nur config.py und __init__.py werden importiert)
for m in legacy_goe_evcc legacy_keba_evcc legacy_simpleevse_evcc; do
    mkdir -p "modules/chargepoints/$m"
    cp "$SRC/$m/__init__.py" "$SRC/$m/config.py" "modules/chargepoints/$m/"
done
# die Version VOR dem Fix, um den gemeldeten Fehler zu reproduzieren. Fest per Commit
# referenziert (letzter Stand von main vor dem Fix), damit das auch nach dem Merge
# auf main gültig bleibt; in einem flachen Clone ohne diesen Commit wird übersprungen.
OLD_REF=c671d0fc8fcff6089dcc690e418755bc85c6270b
mkdir -p modules/chargepoints/legacy_goe_evcc_old
touch modules/chargepoints/legacy_goe_evcc_old/__init__.py
if git -C "$REPO_DIR" cat-file -e "$OLD_REF:openwb_legacy_wallboxes_evcc_optimized/packages/modules/chargepoints/legacy_goe_evcc/config.py" 2>/dev/null; then
    git -C "$REPO_DIR" show "$OLD_REF:openwb_legacy_wallboxes_evcc_optimized/packages/modules/chargepoints/legacy_goe_evcc/config.py" \
        > modules/chargepoints/legacy_goe_evcc_old/config.py
    if grep -q "configuration: LegacyGoEEvccConfiguration" modules/chargepoints/legacy_goe_evcc_old/config.py; then
        HAVE_OLD=0   # Referenz enthält den Fix bereits
    else
        HAVE_OLD=1
        sed -i 's/legacy_goe_evcc/legacy_goe_evcc_old/' modules/chargepoints/legacy_goe_evcc_old/config.py
    fi
else
    HAVE_OLD=0
fi

PYTHON="${OPENWB_SYSTEM_PYTHON:-/usr/bin/python3}"
HAVE_OLD="$HAVE_OLD" OLD_REF="$OLD_REF" "$PYTHON" - <<'PY'
import importlib
import os
import sys

from dataclass_utils._dataclass_asdict import asdict
from dataclass_utils._dataclass_from_dict import dataclass_from_dict

failures = 0


def check(cond, label):
    global failures
    print(("  PASS: " if cond else "  FAIL: ") + label)
    if not cond:
        failures += 1


# exakt das Payload, das openWB beim Konfigurieren eines Ladepunkts übergibt
def payload(type_, configuration):
    return {
        "name": "Wallbox 7", "type": type_, "ev": 0, "template": 0, "connected_phases": 3,
        "phase_1": 2, "auto_phase_switch_hw": True, "control_pilot_interruption_hw": True,
        "id": 7, "configuration": configuration, "charging_type": "AC", "visibility": True,
        "color": "#007bff",
    }


MODULES = [
    ("legacy_goe_evcc", "LegacyGoEEvcc", "LegacyGoEEvccConfiguration",
     {"ip_address": "192.168.70.14", "api_version": "auto", "timeout": 3, "min_current": 6,
      "max_current": 32, "enable_with_force_state": True, "use_amx_for_legacy": True,
      "allow_phase_switch": True}),
    ("legacy_keba_evcc", "LegacyKebaEvcc", "LegacyKebaEvccConfiguration",
     {"ip_address": "192.168.70.15", "timeout": 1.5, "min_current": 6, "max_current": 32,
      "rfid_tag": None, "enable_display": True}),
    ("legacy_simpleevse_evcc", "LegacySimpleEVSEEvcc", "LegacySimpleEVSEEvccConfiguration",
     {"ip_address": "192.168.70.16", "timeout": 4, "min_current": 6, "max_current": 16,
      "phases_configured": 3, "use_set_status": True}),
]

if os.environ.get("HAVE_OLD") == "1":
    print("### Vor dem Fix (Commit " + os.environ.get("OLD_REF", "?")[:7] + "): Fehlerbild aus Issue #14")
    old = importlib.import_module("modules.chargepoints.legacy_goe_evcc_old.config")
    cfg = dataclass_from_dict(old.LegacyGoEEvcc, payload("legacy_goe_evcc_old", MODULES[0][3]))
    check(type(cfg.configuration) is dict, "Konfiguration bleibt Dict (Ursache)")
    try:
        cfg.configuration.ip_address
        check(False, "'dict' object has no attribute 'ip_address' wird ausgelöst")
    except AttributeError as e:
        check("'dict' object has no attribute 'ip_address'" in str(e), "'dict' object has no attribute 'ip_address' wird ausgelöst")

for type_, cls, config_cls, configuration in MODULES:
    print("### " + type_)
    mod = importlib.import_module(f"modules.chargepoints.{type_}.config")
    factory = getattr(mod, cls)   # chargepoint_descriptor.configuration_factory

    # 1) Konfigurieren eines Ladepunkts (subdata.py)
    cfg = dataclass_from_dict(factory, payload(type_, configuration))
    check(type(cfg.configuration).__name__ == config_cls, f"dataclass_from_dict: configuration ist {config_cls}")
    check(cfg.configuration.ip_address == configuration["ip_address"], "ip_address als Attribut lesbar")
    check((cfg.id, cfg.name, cfg.type) == (7, "Wallbox 7", type_), "name/type/id aus dem Payload übernommen")

    # 2) unvollständige Konfiguration: fehlende Schlüssel fallen auf die Defaults
    cfg = dataclass_from_dict(factory, payload(type_, {"ip_address": "10.0.0.9"}))
    check(cfg.configuration.ip_address == "10.0.0.9" and cfg.configuration.timeout == configuration["timeout"],
          "fehlende Schlüssel -> Konstruktor-Defaults")

    # 3) Anlegen eines Ladepunkts (command.py): Defaults + asdict
    default = factory()
    check(default.configuration.ip_address is None and default.visibility is True, "configuration_factory(): Defaults")
    d = asdict(default)
    check(d["configuration"]["ip_address"] is None and d["type"] == type_, "openWB-asdict() serialisierbar")

    # 4) direkter Aufruf mit einem Dict (z.B. aus eigenem Code)
    cfg = getattr(mod, cls)(configuration=dict(configuration, ip_address="10.0.0.8"))
    check(type(cfg.configuration).__name__ == config_cls and cfg.configuration.ip_address == "10.0.0.8",
          "direkter Aufruf mit Dict wird konvertiert")

    # 5) Objekt und None bleiben, wie sie sind
    obj = getattr(mod, config_cls)(ip_address="10.0.0.7")
    check(getattr(mod, cls)(configuration=obj).configuration is obj, "vorhandenes Objekt wird unverändert übernommen")
    check(type(getattr(mod, cls)().configuration).__name__ == config_cls, "ohne configuration -> Default-Objekt")

print()
print(f"### Ergebnis: {'OK' if failures == 0 else str(failures) + ' FEHLER'}")
sys.exit(1 if failures else 0)
PY
