from typing import Optional
from modules.common.abstract_chargepoint import SetupChargepoint

class LegacyKebaEvccConfiguration:
    def __init__(self,
                 ip_address: Optional[str] = None,
                 timeout: float = 1.5,
                 min_current: int = 6,
                 max_current: int = 32,
                 rfid_tag: Optional[str] = None,
                 enable_display: bool = True):
        self.ip_address = ip_address
        self.timeout = timeout
        self.min_current = min_current
        self.max_current = max_current
        self.rfid_tag = rfid_tag
        self.enable_display = enable_display

class LegacyKebaEvcc(SetupChargepoint[LegacyKebaEvccConfiguration]):
    def __init__(self,
                 name: str = "KEBA UDP Legacy evcc-optimiert",
                 type: str = "legacy_keba_evcc",
                 id: int = 0,
                 configuration: LegacyKebaEvccConfiguration = None) -> None:
        # Zur Typ-Annotation siehe legacy_goe_evcc/config.py (Issue #14):
        # dataclass_from_dict() wandelt das verschachtelte Dict nur mit Annotation um.
        if isinstance(configuration, dict):
            configuration = LegacyKebaEvccConfiguration(**configuration)
        super().__init__(name, type, id, configuration or LegacyKebaEvccConfiguration())
