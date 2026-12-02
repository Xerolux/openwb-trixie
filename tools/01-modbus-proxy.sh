#!/bin/bash
# ============================================================================
# Tool: modbus-proxy
# ============================================================================
# Id: modbus-proxy
# Name: Modbus TCP Proxy
# Desc: Proxy fuer Modbus TCP Geraete. Erlaubt mehreren Clients auf ein
#       Geraet zuzugreifen. Installiert als systemd-Service.
#
# Das Tool bekommt ein EIGENES venv unter /opt/openwb-tools/venvs/. Das
# openWB-venv (.venvs/env.XXXXXXXX) eignet sich dafür nicht: es wird bei
# jedem openWB-Update neu gebaut, und in das System-Python darf pip auf
# Debian Trixie nicht installieren (PEP 668).
# ============================================================================

TOOL_ID="modbus-proxy"
TOOL_NAME="Modbus TCP Proxy"
TOOL_DESC="Modbus TCP Proxy — mehrere Clients auf ein Geraet"
TOOL_VERSION="0.8.0"

TOOL_CONF="/etc/modbus-proxy/config.yaml"
TOOL_SERVICE="/etc/systemd/system/modbus-proxy.service"
TOOL_PYTHON="${OPENWB_SYSTEM_PYTHON:-/usr/bin/python3}"
TOOL_VENV="/opt/openwb-tools/venvs/$TOOL_ID"

tool_meta() {
    echo "id:   $TOOL_ID"
    echo "name: $TOOL_NAME"
    echo "desc: $TOOL_DESC"
    echo "ver:  $TOOL_VERSION"
}

tool_check() {
    [ -x "$TOOL_VENV/bin/modbus-proxy" ] || command -v modbus-proxy >/dev/null 2>&1
}

tool_apply() {
    local bin=""
    if tool_check; then
        echo "  Bereits installiert: $TOOL_NAME"
        return 0
    fi

    # System-Python auf Debian Trixie kann ohne python3-venv keine venvs bauen
    if ! "$TOOL_PYTHON" -m venv --help >/dev/null 2>&1; then
        echo "  Installiere python3-venv..."
        sudo DEBIAN_FRONTEND=noninteractive apt-get install -y python3-venv || {
            echo "  FEHLER: python3-venv konnte nicht installiert werden"
            return 1
        }
    fi

    echo "  Installiere $TOOL_NAME v$TOOL_VERSION im eigenen venv ($TOOL_VENV)..."
    sudo mkdir -p "$(dirname "$TOOL_VENV")"
    if ! sudo "$TOOL_PYTHON" -m venv "$TOOL_VENV" || \
        ! sudo "$TOOL_VENV/bin/python" -m pip install --disable-pip-version-check -q "modbus-proxy==$TOOL_VERSION"; then
        echo "  FEHLER: $TOOL_NAME konnte nicht installiert werden"
        sudo rm -rf "$TOOL_VENV"
        return 1
    fi
    bin="$TOOL_VENV/bin/modbus-proxy"

    if [ -z "$bin" ] || [ ! -x "$bin" ]; then
        echo "  FEHLER: modbus-proxy Binary nicht gefunden nach der Installation"
        return 1
    fi

    # Beispiel-Config erstellen
    sudo mkdir -p /etc/modbus-proxy
    if [ ! -f "$TOOL_CONF" ]; then
        sudo tee "$TOOL_CONF" > /dev/null << 'EOF'
devices:
  - modbus:
      url: 192.168.178.1:502
      timeout: 10
    listen:
      bind: 0.0.0.0:9000
EOF
    fi

    # systemd Service
    sudo tee "$TOOL_SERVICE" > /dev/null << EOF
[Unit]
Description=Modbus TCP Proxy
After=network.target

[Service]
Type=simple
Restart=on-failure
RestartSec=5
ExecStart=$bin -c $TOOL_CONF

[Install]
WantedBy=multi-user.target
EOF

    sudo systemctl daemon-reload
    sudo systemctl enable modbus-proxy 2>/dev/null || true
    sudo systemctl restart modbus-proxy 2>/dev/null || true

    if tool_check; then
        echo "  OK: $TOOL_NAME v$TOOL_VERSION installiert"
        echo "       Config: $TOOL_CONF"
        echo "       Service: modbus-proxy.service"
        echo "       Status: $(systemctl is-active modbus-proxy 2>/dev/null || echo 'nicht gestartet — Config anpassen!')"
        return 0
    else
        echo "  FEHLER: Installation konnte nicht verifiziert werden"
        return 1
    fi
}

tool_revert() {
    if ! tool_check && [ ! -f "$TOOL_SERVICE" ]; then
        echo "  Nicht installiert: $TOOL_NAME"
        return 0
    fi

    sudo systemctl stop modbus-proxy 2>/dev/null || true
    sudo systemctl disable modbus-proxy 2>/dev/null || true
    sudo rm -f "$TOOL_SERVICE"
    sudo rm -rf "$TOOL_VENV"
    sudo systemctl daemon-reload

    echo "  Revert OK: $TOOL_NAME entfernt (Config in /etc/modbus-proxy/ behalten)"
}

if [[ "${BASH_SOURCE[0]}" != "${0}" ]]; then
    true
else
    tool_meta
fi
