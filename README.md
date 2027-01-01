# Jachtseizoen — iPhone & Android App

Een Nederlandstalige **Jachtseizoen**-app (StukTV-stijl) die direct werkt op **zowel iPhone als Android**, plus de native SwiftUI iOS-app en een zero-dependency multiplayer-server.

---

## Optie 1 (Makkelijkst): Web App (PWA) voor iPhone & Android

**Live link (24/7 online, met echte GPS):** **https://jachtspel.onrender.com**

Geen Xcode, geen Android Studio en geen App Store nodig! Iedereen opent één linkje in Safari (iPhone) of Chrome (Android) en kan direct meedoen — zelfs **cross-play** met de native iPhone-app.

### Starten op je Mac / computer
```bash
cd server
npm start
```
De server print direct de juiste link, bijvoorbeeld:
- Lokaal: `http://localhost:8765`
- Op zelfde Wi-Fi: `http://192.168.1.42:8765`

### Gratis HTTPS voor echte GPS op straat
Telefoons staan live GPS alleen toe via `https://` (of `localhost`). Je hebt twee makkelijke opties:

1. **Snelste optie (Cloudflare Quick Tunnel — gratis, geen account):**
   ```bash
   cloudflared tunnel --url http://localhost:8765
   ```
   Deel de gegenereerde `https://...trycloudflare.com` link met alle spelers!

2. **Altijd online (Render.com — gratis via `render.yaml`):**
   Push deze map naar GitHub, maak op [Render.com](https://render.com) een *Blueprint* aan en kies deze repo. [render.yaml](render.yaml) configureert automatisch gratis HTTPS + `wss://`.

### Als app op je beginscherm zetten
- **iPhone (Safari):** open de link → tik op **Deel** → **Zet op beginscherm**.
- **Android (Chrome):** open de link → tik op menu **⋮** → **Toevoegen aan startscherm** / **App installeren**.

**Functies in de Web App:**
- Eenvoudig startscherm met één blokje: naam invullen, nieuw spel maken of spelcode invoeren (`Enter` werkt ook)
- Live multiplayer met 6-teken spelcode + **Deel link** (`?join=CODE`)
- **Meerdere losse vluchtelingen/teams** met eigen kleur, route, zoekcirkel en klikbare team-pills (`X/Y vrij`)
- Vangstoptie **✋ Tikken** (fysiek aantikken) naast vaste vangststralen (`10 m` – `250 m`)
- **Eva's regels** preset (`2u`, `2m` voorsprong, `5m` ping + random dierenopdrachten)
- Live GPS (start al in de lobby met **📍 GPS** / **⏳ Geen GPS** status) + Screen Wake Lock + trillen/geluid
- Donkere OpenStreetMap/Leaflet-kaart (met automatische offline Canvas-fallback)
- Sessie hervatten na herladen van de pagina

---

## Optie 2: Native iPhone-app (SwiftUI & MapKit)

### Op Mac bekijken zonder Xcode
```bash
cd JachtseizoenKit
swift run JachtseizoenMacPreview
```

### Op een iPhone installeren via Xcode
1. Open `Jachtseizoen.xcodeproj` in **Xcode 15+ / 16+**.
2. Selecteer target **Jachtseizoen** → **Signing & Capabilities** → kies je Apple-account bij **Team**.
3. Sluit je iPhone aan en druk op **Run (⌘R)**.
4. Vul onder **Serverinstellingen** hetzelfde serveradres in (`ws://<IP>:8765/ws` of `wss://<JOUW-DOMEIN>/ws`) voor **cross-play met Android-spelers**!

---

## Structuur

- `server/` — Zero-dependency Node.js 20+ server (zowel WebSocket multiplayer als de volledige PWA)
  - `src/server.js`, `src/gameStore.js`, `src/websocket.js`
  - `public/` — `index.html`, `styles.css`, `app.js`, `sim.js`, `sw.js`, `manifest.webmanifest`, `icon.svg`, `icon-192.png`, `icon-512.png`
  - `test/` — Node.js unit- en integratietests
- `render.yaml` — 1-klik gratis HTTPS deploy-configuratie
- `Jachtseizoen.xcodeproj` & `iOSApp/` — Native iOS SwiftUI wrapper
- `JachtseizoenKit/` — Cross-platform Swift Package (`Core`, `Network`, `UI`, `MacPreview`, `TestRunner`, `Tests`)

---

## Tests draaien

```bash
# Node.js server + PWA route tests
cd server && npm test

# Swift Package build & tests
cd ../JachtseizoenKit && swift build
swift run JachtseizoenTestRunner
swift run JachtseizoenTestRunner --server-url ws://127.0.0.1:8765/ws

# Swift Testing met alleen Command Line Tools
swift test \
  -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -F -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
  -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib
```

---

## Privacy & Spelregels

De server én de lokale simulaties filteren locatiedata strikt per speler:
- **Jagers** ontvangen **nooit** de live GPS-coördinaten van de vluchteling — uitsluitend de periodieke GPS-pings.
- De **vluchteling** ziet standaard de jagers **niet** (klassieke StukTV-regel), tenzij de spelleider *"Vluchteling ziet jagers"* inschakelt in de lobby.
