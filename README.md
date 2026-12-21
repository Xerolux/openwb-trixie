# OpenWB Trixie Installer

Installiert OpenWB 2 auf Debian 13 „Trixie“ – mit Menü, update-sicheren Feature-Patches und optionalen Tools.

<p align="center">
  <strong>Dein Auto lädt an der Wallbox, ich an der Kaffeemaschine. Ein Stern gibt mir auch Energie! ☕</strong><br>
  <a href="https://github.com/Xerolux/openwb-trixie"><img src="https://img.shields.io/github/stars/Xerolux/openwb-trixie?style=for-the-badge&logo=github&logoColor=white&label=Stern%20geben&color=f7b52c" alt="Stern auf GitHub geben"></a>
  <a href="https://github.com/sponsors/xerolux"><img src="https://img.shields.io/badge/Sponsor%20on%20GitHub-ea4aaa?logo=githubsponsors&logoColor=white&style=for-the-badge" alt="Sponsor on GitHub"></a>
  <a href="https://www.patreon.com/c/Xerolux"><img src="https://img.shields.io/badge/Join%20on-Patreon-141518?logo=patreon&logoColor=white&style=for-the-badge" alt="Join on Patreon"></a>
  <a href="https://ko-fi.com/xerolux"><img src="https://img.shields.io/badge/Tip%20on-Ko--fi-ff5e5b?logo=ko-fi&logoColor=white&style=for-the-badge" alt="Tip on Ko-fi"></a>
  <a href="https://www.buymeacoffee.com/xerolux"><img src="https://img.shields.io/badge/Buy%20Me%20A%20Coffee-xerolux-ffdd00?logo=buy-me-a-coffee&logoColor=black&style=for-the-badge" alt="Buy Me A Coffee"></a>
  <a href="https://paypal.me/xerolux"><img src="https://img.shields.io/badge/PayPal-xerolux-0070ba?logo=paypal&logoColor=white&style=for-the-badge" alt="PayPal"></a>
  <a href="https://ts.la/sebastian564489"><img src="https://img.shields.io/badge/Tesla-Referral-cc0000?logo=tesla&logoColor=white&style=for-the-badge" alt="Tesla referral"></a>
</p>

## Schnellstart

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Xerolux/openwb-trixie/main/install.sh)
```

> **Cache-Problem?** GitHub cached raw-Dateien aggressiv. Nutze den Commit-Hash:
> ```bash
> curl -fsSL "https://raw.githubusercontent.com/Xerolux/openwb-trixie/COMMIT/install.sh" -o /tmp/inst.sh && bash /tmp/inst.sh
> ```

## Schnellstart ohne Menü

```bash
bash install.sh --install              # Installation (gleich Menü-Punkt 1)
bash install.sh --install --non-interactive
bash install.sh --patches              # Feature-Patches verwalten
bash install.sh --status               | --diagnose | --diagnose-upload
bash install.sh --install --dry-run    # nur anzeigen, nichts ändern
```

`--venv` / `-v` sind alte Namen für `--install` und funktionieren weiter.

## Seit Dezember 2026: openWB bringt sein eigenes venv mit

openWB hat das Python-Thema selbst gelöst: Seit Dezember 2025 baut es beim ersten
Start (und bei jedem Update) ein eigenes venv unter `/var/www/html/openWB/.venvs/`
und startet alles über `runs/run_python.sh`. PEP 668 ist damit kein Thema mehr.

Dieser Installer legt deshalb **kein eigenes venv mehr an und kompiliert kein
Python**. Die früheren Menüpunkte „Python 3.9 kompilieren“ und „Python 3.14 + venv“
sind entfallen (`--python39` / `--python314` melden das und brechen ab). Die alten
Skripte liegen unbenutzt in [`legacy/`](legacy/).

Was bleibt, ist das Eine, das openWB auf Debian Trixie **nicht** selbst löst:

**64-bit Raspberry Pi OS.** openWB installiert seine Pakete mit
`pip install --only-binary=:all:` – nur Wheels, nichts wird kompiliert.
`RPi.GPIO==0.7.1` gibt es aber nur als Quellcode (PyPI) bzw. nur für 32-bit
(piwheels.org). Ohne Hilfe endet das in einer Endlosschleife:

```
ERROR: Could not find a version that satisfies the requirement RPi.GPIO==0.7.1
ERROR: No matching distribution found for RPi.GPIO==0.7.1
Failed to install Python dependencies
…
Cannot use the legacy Python interpreter: neither telnetlib3 nor telnetlib is available
```

Die Lösung dieses Repos: das Wheel wird **einmal lokal gebaut** (ca. 20 s auf
einem Pi 3) und über `find-links` in `/etc/pip.conf` bereitgestellt. openWB findet
es dann über seinen eigenen, unveränderten Installationsweg.

| Plattform | Python-Aufwand |
|-----------|----------------|
| x86_64 (Proxmox, PC), ARM64 ohne Pi, ARM32-Pi | nichts – openWB venv kommt direkt |
| **Raspberry Pi OS 64-bit** | `RPi.GPIO`-Wheel wird automatisch gebaut (`/opt/openwb-wheels`) |

## Menü

```
[1] openWB installieren                 System + openWB mit eigenem venv
[2] Feature-Patches verwalten
[3] Legacy Wallbox Module  (experimentell)
[4] Tools installieren
[5] Status anzeigen
[6] Diagnose-Archiv erstellen
[7] Diagnose anonymisieren + hochladen
[8] Beenden
```

## Was das Script macht (Punkt 1)

1. System aktualisieren (`apt update && upgrade`)
2. Deutsche Standards (Zeitzone, Locale, Tastatur)
3. Abhängigkeiten (git, python3-venv, Apache/PHP, Mosquitto …; auf 64-bit Pi zusätzlich `gcc`/`python3-dev` fürs Wheel)
4. Repository klonen/aktualisieren
5. GPIO konfigurieren (nur Raspberry Pi)
6. PHP konfigurieren (Upload-Limits 300M)
7. **Python-Umgebung:** auf 64-bit Pi das `RPi.GPIO`-Wheel bauen + `pip.conf` setzen
8. offiziellen openWB-Installer ausführen (klont openWB, baut das openWB-venv),
   Boot-Service installieren, aktivierte Patches anwenden, Services starten

Der offizielle Installer wird dabei nicht am Python „umgebogen“, sondern nur
unattended/idempotent gemacht (`DEBIAN_FRONTEND=noninteractive`, `groupadd`/`useradd || true`,
`ln -sfn`, openwb2-Start erst nach unseren Schritten).

## Update-resistent: der Boot-Service

openWB setzt beim Update den Quellcode mit `git checkout --force` / `reset --hard`
zurück – jede Änderung an openWB-Dateien ist danach weg. Deshalb läuft
**`openwb-trixie-boot.service` bei jedem Systemstart vor `openwb2.service`** und erledigt:

1. Alt-Installationen aufräumen (siehe unten)
2. Lokale Wheels bereitstellen – auch wenn openWB die `RPi.GPIO`-Version ändert oder ein
   Debian-Upgrade die Python-Version wechselt (dann wird neu gebaut)
3. aktivierte Feature-Patches reapplizieren
4. native `mosquitto_local`-Unit (Trixie-SysV-Problem)

> **Automatische Neustarts von openWB sind erlaubt.** openWB startet das System selbst neu,
> wenn es `config.txt`, den RAM-Disk-Eintrag in `/etc/fstab` oder seine Units geändert hat –
> sonst würde so eine Änderung erst beim nächsten manuellen Reboot greifen und es wirkt, als
> „passiert nichts“. Ältere Versionen dieses Installers hatten diese Neustarts unterdrückt;
> der Boot-Service nimmt eine vorhandene Unterdrückung einmal zurück. Wer gezielt nach einem
> openWB-Update keinen Neustart will, dafür ist der optionale Patch „Kein Reboot nach Update“ da.

```bash
journalctl -u openwb-trixie-boot.service --no-pager     # Log
sudo /opt/openwb-trixie/boot.sh                         # manuell ausführen
```

Die Logik steckt einmal in `lib/openwb-runtime.sh` – der Boot-Service, der
Post-Update-Hook und der Installer nutzen dieselben Funktionen.

## Feature-Patches

| Patch | Beschreibung | Plattform |
|-------|-------------|-----------|
| **Sekundäre Wallbox immer updaten** | openWB schickt das Update an eine Secondary-Wallbox nur, wenn sie den Zweig „Release“ meldet. Der Patch erlaubt zusätzlich „Beta“ und „master“ – die Secondary wird beim Update-Knopf der Primary auf den HEAD ihres eigenen Zweigs gehoben und startet neu. | alle |
| **Kein Reboot nach Update** | Ersetzt `reboot` durch Service-Neustart | Alle |
| **Log-Rotation** | logrotate für OpenWB Logs (3 Tage, max 10MB) | Alle |
| **Swap einrichten** | Pi: rpi-swap (zram), andere: 2GB Swap-Datei | ARM |
| **SD-Kartenschutz** | tmpfs für /var/log, noatime, journald volatile | ARM |
| **Stromspar-Modus** | WiFi/BT/HDMI aus, CPU ondemand | Raspberry Pi |
| **Pi Beta-Repos** | Aktiviert RPi Beta/Test-Repositories | Raspberry Pi |
| **Legacy Wallbox Module** | go-e / KEBA / SimpleEVSE (evcc-optimiert, experimentell) | Alle |

Patches werden über Menü-Punkt 2 verwaltet und in
`/opt/openwb-patches/enabled.conf` gespeichert. Aktivierte Patches werden **bei
jedem Start vor openwb2** reappliziert (`patch_check` → `patch_apply`); meldet ein
Patch, dass openWB den Code geändert hat, wird er übersprungen und das steht im Journal
– openWB startet dann einfach ungepatcht.

Voraussetzungen für „Sekundäre Wallbox immer updaten“ (openWB-Einstellungen auf der Primary):
„Secondary automatisch updaten“ ist aktiv (Standard), die Secondary ist als Ladepunkt vom
Typ `external_openwb` und nicht als Duo-Ladepunkt 2 eingetragen.

## Tools

| Tool | Beschreibung |
|------|--------------|
| **Modbus TCP Proxy** | Proxy für Modbus TCP Geräte, erlaubt mehreren Clients Zugriff |

Konfiguration unter `/etc/modbus-proxy/config.yaml`. Tools bekommen ein **eigenes venv**
unter `/opt/openwb-tools/venvs/<tool>` – das openWB-venv eignet sich dafür nicht
(wird bei Updates neu gebaut), und in das System-Python darf pip auf Trixie nicht
installieren.

## Umstieg von einer älteren Installer-Version

Ältere Versionen dieses Repos haben openWB auf ein eigenes venv `/opt/openwb-venv`
umgebogen (Unit-Dateien umgeschrieben, Pins aus `requirements.txt` entfernt,
`pip3`-Wrapper). Der Boot-Service erkennt das beim nächsten Start und stellt die
openWB-Dateien aus Git wieder her (Unit-Dateien wieder als Symlink auf die openWB-Vorlagen,
`requirements.txt` mit Pins). openWB baut danach sein eigenes venv.

**Bestehende Installation umstellen** (auch von jedem anderen Stand): `switch_existing_install.sh`
richtet nur Boot-Service, Hook und Patches ein – ohne die System-Schritte des Installers
(apt upgrade, Locale/Zeitzone, GPIO) und ohne Neustart:

```bash
sudo -u openwb -H bash switch_existing_install.sh                      # Boot-Service + Hook
sudo -u openwb -H bash switch_existing_install.sh force-secondary-update   # + Patches
sudo systemctl restart openwb2                                          # gepatchten Code laden
journalctl -u openwb-trixie-boot --no-pager                              # Log
```

Das alte venv bleibt erhalten und wird nur noch gemeldet – entfernen mit:

```bash
sudo rm -rf /opt/openwb-venv
```

## Unterstützte Plattformen

| Plattform | Status |
|-----------|--------|
| x86_64 (Proxmox, PC) | Funktioniert |
| ARM64 (RPi 4/5 64-bit, Pi 3 mit 64-bit Image) | Funktioniert (Wheel wird gebaut) |
| ARM32 (RPi 3/Zero 32-bit) | Funktioniert (piwheels liefert RPi.GPIO) |
| Proxmox LXC/VM | Funktioniert |

Pi-spezifische Schritte laufen automatisch nur auf echter Pi-Hardware.

## Voraussetzungen

- Frisches Debian Trixie
- SSH-Zugang
- Internetverbindung
- ~4 GB freier Speicherplatz

## Debian Trixie installieren

### Raspberry Pi

1. Raspberry Pi Imager → OS: Raspberry Pi OS (64-bit) Lite
2. Zahnrad: SSH aktivieren, Benutzer `openwb` anlegen
3. Auf SD-Karte schreiben, booten, SSH einloggen
4. Auf Trixie upgraden:
   ```bash
   sudo apt update && sudo apt upgrade -y
   sudo sed -i 's/bookworm/trixie/g' /etc/apt/sources.list /etc/apt/sources.list.d/*.list /etc/apt/sources.list.d/*.sources 2>/dev/null
   sudo apt update && sudo apt full-upgrade -y
   sudo reboot
   ```

### Direktes Image

1. Image von https://www.debian.org/devel/ laden
2. Auf SD-Karte/USB stick schreiben
3. Booten, Benutzer `openwb` anlegen

### Danach: Installer starten

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/Xerolux/openwb-trixie/main/install.sh)
```

## Wichtige Dateipfade

| Pfad | Beschreibung |
|------|-------------|
| `/var/www/html/openWB/` | openWB-Installation (`.venvs/` = openWB-eigenes venv) |
| `/opt/openwb-wheels/` | lokal gebaute Wheels (`RPi.GPIO`), nur 64-bit Pi |
| `/etc/pip.conf` | hier trägt der Installer `find-links` ein; Original in `/etc/pip.conf.openwb-trixie-backup` |
| `/opt/openwb-trixie/` | Boot-Skript + Laufzeit-Bibliothek (Kopie für den Notfall ohne Repo) |
| `/opt/openwb-patches/` | Patch-Konfiguration (`enabled.conf`) |
| `/opt/openwb-tools/` | Tool-Konfiguration (`enabled.conf`) + Tool-venvs |
| `/home/openwb/openwb-trixie/` | Repository (Patches, Tools, Bibliothek) |
| `/var/www/html/openWB/data/config/post-update.sh` | Post-Update-Hook (manueller Weg) |

## Troubleshooting

### Schnelldiagnose

```bash
sudo systemctl status openwb2 --no-pager
journalctl -u openwb2 -n 50 --no-pager
journalctl -u openwb-trixie-boot --no-pager
cat /var/www/html/openWB/ramdisk/thread_errors.log
```

### openWB startet nicht / „Cannot use the legacy Python interpreter“

Das openWB-venv konnte nicht gebaut werden. Ursache steht im openWB-Log:

```bash
grep -E "ERROR:|No matching|Python environment" /var/www/html/openWB/ramdisk/main.log
```

`No matching distribution found for RPi.GPIO` auf einem 64-bit Pi → Wheel fehlt:

```bash
sudo /opt/openwb-trixie/boot.sh     # baut es (ca. 20 s) und trägt find-links ein
sudo systemctl restart openwb2
```

### Web-Interface hängt bei „Systemstart noch nicht abgeschlossen“

```bash
sudo systemctl restart openwb2
```

### Patches prüfen

```bash
cat /opt/openwb-patches/enabled.conf
journalctl -u openwb-trixie-boot | grep -i patch
```

### venv neu erstellen lassen

openWB baut sein venv selbst neu, sobald sich `requirements*.txt` oder die
Python-Version ändern. Erzwingen:

```bash
sudo systemctl stop openwb2
sudo rm -rf /var/www/html/openWB/.venvs /var/www/html/openWB/.venv
sudo systemctl start openwb2        # atreboot.sh baut das venv (dauert einige Minuten)
```

### Post-Update-Hook manuell (ohne Reboot)

```bash
sudo bash ~/openwb-trixie/openwb_post_update_hook.sh
```

### Services neu starten

```bash
sudo systemctl restart mosquitto mosquitto_local openwb2 openwb-simpleAPI
```

## Kommandozeilen-Optionen

```
./install.sh [OPTION]

Optionen:
  --install, -i, --venv  Installation: System vorbereiten + openWB mit eigenem venv
  --patches              Feature-Patches verwalten
  --status, -s           Status anzeigen
  --diagnose, -d         Diagnose-Archiv erstellen
  --diagnose-upload      Diagnose anonymisieren + hochladen
  --non-interactive, -n  Keine Rückfragen (wählt die Installation)
  --dry-run              Install-Plan anzeigen, nichts ändern
  --help, -h             Hilfe anzeigen
```

Umgebungsvariablen:
- `DIAG_UPLOAD_CONSENT=1` erlaubt Upload im non-interactive Modus.
- `PASTE_UPLOAD_URL` setzt den primären Upload-Endpoint.
- `PASTE_UPLOAD_URL_BACKUP` optionaler Fallback-Endpoint bei Upload-Fehlern.

## Dateien im Repository

| Datei | Beschreibung |
|-------|-------------|
| `install.sh` | Haupt-Installer (Menü, System-Vorbereitung, openWB-Installation) |
| `lib/openwb-runtime.sh` | Laufzeit-Bibliothek: Wheels, Bereinigung, Patches (Boot-Service, Hook, Installer) |
| `openwb-trixie-boot.sh` | Boot-Skript (`openwb-trixie-boot.service`, läuft vor openwb2) |
| `openwb_post_update_hook.sh` | manuell nach Updates: Laufzeit-Checks + Service-Neustart |
| `switch_existing_install.sh` | bestehende openWB-Installation umstellen (Boot-Service/Hook/Patches, ohne Neuinstallation) |
| `lib/menu.sh` | whiptail/text Menülogik |
| `lib/bubbletea_menu.go` | Natives Bubble Tea Menü |
| `lib/openwb-motd.sh` | Status-Anzeige beim Login (`openwb-status`) |
| `lib/diagnostics.sh` | Diagnose erzeugen/anonymisieren/hochladen |
| `lib/preflight.sh` | Preflight-Checks vor Installation |
| `patches/` | Feature-Patches (modular, update-sicher) |
| `tools/` | Optionale Tools (modbus-proxy, etc.) |
| `update_to_trixie.sh` | apt-Quellen Bookworm → Trixie umstellen |
| `openwb_legacy_wallboxes_evcc_optimized/` | Legacy Wallbox Module (experimentell) |
| `legacy/` | veraltete Skripte (eigenes venv / Python 3.9), nicht mehr verwenden |

## Tests

Unter `tests/` liegen Sandkästen, die nichts am System verändern (gefaktes `sudo`, tempfile):
Die openWB-Dateien kommen dafür von GitHub (master) oder aus `OPENWB_CORE_DIR=/pfad/zu/openWB`.

```bash
bash tests/legacy_config_test.sh   # Legacy-Module: Konfiguration so aufbauen wie openWB (Issue #14)
bash tests/legacy_patch_test.sh    # Patch-Skripte 08–10: frisch, veraltet, aktuell, Revert
bash tests/patches_test.sh         # Patch 01 + 02 gegen echte openWB-Dateien
```

Die CI führt alle drei bei jedem Push aus.

## Hinweis / Disclaimer

Dieses Projekt ist ein **inoffizielles, Community-basiertes Projekt** und steht in **keinerlei Verbindung** zum openWB-Projekt oder dessen Entwicklern.

**openWB** und alle damit verbundenen Marken, Logos und Software sind Eigentum der jeweiligen Rechteinhaber. Alle Rechte an der openWB-Software verbleiben beim openWB-Projekt (https://github.com/snaptec/openWB).

Dieses Repository stellt lediglich einen Installer und ergaenzende Module fuer den Betrieb von openWB auf Debian Trixie bereit. Es wird **keinerlei Gewaehrleistung, Support oder Haftung** uebernommen. Die Nutzung erfolgt **ausschliesslich auf eigene Gefahr**.

**openWB Projekt:** https://github.com/openWB/core

Siehe auch [LICENSE](LICENSE) (MIT).
