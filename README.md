# Stickerbrücke

iPhone-App, die Sticker aus TikTok nach WhatsApp und in andere Apps bringt. Ab iOS 17.

> **Stand 26.12.2026:** Quellcode fertig, noch nie auf einem Mac übersetzt und nicht mit echtem TikTok oder WhatsApp getestet. Beim ersten Build können Fehler auftauchen.

## So benutzt du die App

1. Schick in der TikTok-App deine Favoriten in einen Chat, am besten an ein eigenes Zweitkonto.
2. Öffne in Stickerbrücke den Reiter **TikTok**, melde dich an und öffne diesen Chat.
3. Tippe auf **Chat durchsuchen**. Die App scrollt nach oben und sammelt die Sticker.
4. Importiere die Auswahl, markiere sie unter **Sticker** und tippe auf **Zu WhatsApp**.

Andere Apps bekommen über **Andere App** ein GIF (bewegt) oder PNG (fest). Sticker lassen sich auch aus Fotos, Dateien und der Zwischenablage hinzufügen.

## App ohne Mac bauen

1. Auf GitHub ein neues, leeres Repository `stickerbruecke` anlegen. Öffentlich, dann kosten die Mac-Builds nichts.
2. Im Projektordner ausführen:

   ```powershell
   git init -b main
   git add .
   git commit -m "Stickerbrücke 1.0"
   git remote add origin https://github.com/<dein-name>/stickerbruecke.git
   git push -u origin main
   ```

3. Im Repository unter **Actions** den Lauf „App bauen“ abwarten.
4. Unten auf der Seite des Laufs **Stickerbruecke** herunterladen und entpacken. Darin liegt `Stickerbruecke.ipa`.

## Auf das iPhone bringen (Windows)

1. iTunes und iCloud von der Apple-Webseite installieren, nicht aus dem Microsoft Store.
2. Sideloadly von `sideloadly.io` installieren. Blockiert die eigene App-Control-Richtlinie das Programm, den Installationsordner mit `Add-ACPathRule "<Ordner>"` freigeben.
3. iPhone per USB verbinden und dem Computer vertrauen.
4. `Stickerbruecke.ipa` in Sideloadly ziehen, Apple-Konto eintragen, **Start**. Am besten ein eigenes Apple-Konto nur dafür nehmen, weil Sideloadly das Passwort verlangt.
5. iPhone: **Einstellungen > Datenschutz & Sicherheit > Entwicklermodus** einschalten und neu starten.
6. iPhone: **Einstellungen > Allgemein > VPN & Geräteverwaltung** öffnen und dem Apple-Konto vertrauen.

Mit kostenlosem Apple-Konto läuft die App 7 Tage, dann Schritt 4 wiederholen. Sticker und Anmeldung bleiben dabei erhalten, solange die App nicht gelöscht wird. Pakete, die schon in WhatsApp sind, bleiben dort.

## Grenzen

| Thema | Grenze |
|---|---|
| TikTok-Favoriten | Kein direkter Zugriff möglich, daher der Umweg über einen Chat |
| Anmeldung | Google und Apple sperren die Anmeldung in eingebetteten Browsern. Telefonnummer oder E-Mail nehmen |
| WhatsApp-Pakete | 3 bis 30 Sticker, feste und bewegte getrennt. Die App teilt automatisch auf |
| Größe | 512 x 512 Pixel, fest bis 100 KB, bewegt bis 500 KB und 10 Sekunden. Die App rechnet um |
| TikTok-Regeln | Automatisches Auslesen kann gegen die Nutzungsbedingungen verstoßen. Nur für eigene Zwecke, am besten mit dem Zweitkonto anmelden |
| Dauerhaftigkeit | Ändert TikTok die Webseite, findet die Suche eventuell nichts mehr. Dann hilft „Antippen“ (Handsymbol) |

## Aufbau

| Datei | Aufgabe |
|---|---|
| `Stickerbruecke/sammler.js` | Findet Sticker auf der TikTok-Seite |
| `Stickerbruecke/TikTokSammler.swift` | Webansicht, Anmeldung, Download |
| `Stickerbruecke/Bibliothek.swift` | Speichert Sticker, erkennt Doppelte |
| `Stickerbruecke/Bildfolge.swift` | Liest WebP, GIF, PNG, JPEG und MP4, schreibt GIF und PNG |
| `Pakete/WebPKern` | Schreibt WebP-Sticker unter dem Größenlimit (C, nutzt libwebp) |
| `Stickerbruecke/WhatsApp.swift` | Übergabe an WhatsApp nach der [offiziellen Schnittstelle](https://github.com/WhatsApp/stickers/tree/main/iOS) |
| `project.yml` | Projektdatei für XcodeGen |
| `.github/workflows/build.yml` | Tests und Build auf GitHub |
