#!/bin/bash

ensure_native_bubbletea_menu() {
    local menu_bin="/tmp/openwb-bubbletea-menu"
    local menu_src="${LIB_DIR}/bubbletea_menu.go"

    if [ -x "$menu_bin" ]; then
        echo "$menu_bin"
        return 0
    fi

    if ! command -v go >/dev/null 2>&1; then
        return 1
    fi
    if [ ! -f "$menu_src" ]; then
        return 1
    fi

    (cd "$LIB_DIR" && timeout 20s go mod download >/tmp/openwb-bubbletea-build.log 2>&1 || true)
    (cd "$LIB_DIR" && timeout 20s go build -o "$menu_bin" "$menu_src" >>/tmp/openwb-bubbletea-build.log 2>&1 || true)

    if [ -x "$menu_bin" ]; then
        echo "$menu_bin"
        return 0
    fi
    log_warning "Bubble Tea Build fehlgeschlagen, Fallback auf whiptail/text. Log: /tmp/openwb-bubbletea-build.log"
    return 1
}

bubbletea_main_menu() {
    local menu_bin
    menu_bin="$(ensure_native_bubbletea_menu || true)"
    if [ -z "$menu_bin" ] || [ ! -x "$menu_bin" ]; then
        echo "quit"
        return
    fi
    "$menu_bin"
}

ensure_whiptail() {
    if ! test -t 0 2>/dev/null || ! test -t 1 2>/dev/null; then
        return 1
    fi
    if command -v whiptail >/dev/null 2>&1; then
        return 0
    fi
    # frisches Image: erst Paketlisten, dann installieren; schlägt es fehl -> Textmenü
    sudo DEBIAN_FRONTEND=noninteractive apt-get -q update >/dev/null 2>&1 \
        && sudo DEBIAN_FRONTEND=noninteractive apt-get -q -y install whiptail >/dev/null 2>&1
    command -v whiptail >/dev/null 2>&1
}

# Menü-Auswahl -> MODE ("install", "patches", ...)
_menu_choice_to_mode() {
    case "$1" in
        1)          echo "install" ;;
        2)          echo "patches" ;;
        3)          echo "legacy_wallbox" ;;
        4)          echo "tools" ;;
        5)          echo "status" ;;
        6)          echo "diagnose" ;;
        7)          echo "diagnose_upload" ;;
        8|q|Q)      echo "quit" ;;
        *)          echo "" ;;
    esac
}

whiptail_main_menu() {
    local sys_py sel
    sys_py=$(/usr/bin/python3 --version 2>&1 | awk '{print $2}')

    # Abbruch (ESC/Abbrechen) darf weder errexit noch den ERR-Trap auslösen

    local rc=0

    sel=$(whiptail --title "OpenWB · Debian Trixie Installer v${INSTALLER_VERSION}" \
        --cancel-button "Beenden" \
        --menu "\nWas möchtest du tun?\n\nBuild: ${BUILD_ID}" 24 78 8 \
        "1" "openWB installieren              System-Python ${sys_py}" \
        "2" "Feature-Patches verwalten" \
        "3" "Legacy Wallbox Module  !!EXPERIMENTAL!!" \
        "4" "Tools installieren" \
        "5" "Status anzeigen" \
        "6" "Diagnose-Archiv erstellen" \
        "7" "Diagnose anonymisieren + hochladen" \
        "8" "Beenden" \
        3>&1 1>&2 2>&3) || rc=$?

    [ $rc -ne 0 ] && echo "quit" && return

    _menu_choice_to_mode "$sel"
}

text_main_menu() {
    local sys_py
    sys_py=$(/usr/bin/python3 --version 2>&1 | awk '{print $2}')

    echo ""
    echo "  ┌──────────────────────────────────────────────────────────┐"
    echo "  │              Was möchtest du tun?                        │"
    echo "  ├──────────────────────────────────────────────────────────┤"
    echo "  │                                                          │"
    echo "  │   [1]  openWB installieren                               │"
    echo "  │        Debian vorbereiten, openWB inkl. eigenem venv     │"
    echo "  │        (System-Python ${sys_py}), Boot-Service, Patches          │"
    echo "  │                                                          │"
    echo "  │   [2]  Feature-Patches verwalten                         │"
    echo "  │                                                          │"
    echo "  │   [3]  Legacy Wallbox Module  !!EXPERIMENTAL!!          │"
    echo "  │        go-e / KEBA / SimpleEVSE evcc-optimiert           │"
    echo "  │                                                          │"
    echo "  │   [4]  Tools installieren (modbus-proxy u.a.)            │"
    echo "  │                                                          │"
    echo "  │   [5]  Status anzeigen                                   │"
    echo "  │                                                          │"
    echo "  │   [6]  Diagnose-Archiv erstellen                        │"
    echo "  │                                                          │"
    echo "  │   [7]  Diagnose anonymisieren + hochladen               │"
    echo "  │                                                          │"
    echo "  │   [8]  Beenden                           build:${BUILD_ID} │"
    echo "  │                                                          │"
    echo "  └──────────────────────────────────────────────────────────┘"
    echo ""

    while true; do
        local choice
        read -p "  Deine Wahl [1-8]: " -n 1 -r < /dev/tty
        echo
        choice=$(_menu_choice_to_mode "$REPLY")
        if [ -n "$choice" ]; then
            echo "$choice"
            return
        fi
        echo "  Bitte 1-8 eingeben"
    done
}
