# legacy – veraltet, bitte nicht mehr verwenden

Diese Skripte stammen aus der Zeit, bevor openWB sein eigenes Python-venv
mitbrachte (Dezember 2025). Sie legen ein eigenes venv unter `/opt/openwb-venv`
an oder kompilieren Python 3.9 – beides kollidiert heute mit openWB
(`runs/run_python.sh`, `.venvs/env.XXXXXXXX`):

| Datei | Zweck (früher) | Problem heute |
|-------|----------------|---------------|
| `setup_venv.sh`, `requirements.txt` | eigenes venv `/opt/openwb-venv` | zweites venv neben dem von openWB, ohne RPi.GPIO-Wheel für 64-bit Pi |
| `install_trixie_direct.sh` | Neuinstallation mit `/opt/openwb-venv` | schreibt Unit-Dateien auf `/opt/openwb-venv` um |
| `install_python3.9.sh` | kompiliert Python 3.9.25 | openWB läuft auf dem System-Python (Debian 13: 3.13) |
| `install_complete.sh` | Bookworm → Trixie mit Python 3.9 / venv | wie oben |

Die Dateien bleiben nur zur Dokumentation und werden nicht mehr gepflegt.
Einziger Einstieg ist jetzt [`../install.sh`](../install.sh).

Wer noch eine Installation aus dieser Zeit hat: der Boot-Service der aktuellen
Version stellt die openWB-Dateien automatisch wieder her (siehe README,
Abschnitt „Umstieg von einer älteren Installer-Version").
