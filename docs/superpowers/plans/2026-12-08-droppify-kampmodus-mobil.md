# Droppify Kampmodus (mobil) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a håndholdt-portrett «Kampmodus»-visning inne i dagens `index.html` som styrer telefonens egen Spotify-app, holder skjermen våken, og kan installeres på Hjem-skjerm.

**Architecture:** Én ny fullskjerm-overlay (`#kampmodus`, `display:none` til `body.km-on`) gjenbruker ALL eksisterende state (`songs`, `activeId`, `playing`, `played`, `catColor`, `catOrder`) og alle avspillingsfunksjoner (`onCardPlay`, `toggleActive`, `doStop`, `playSong`). Overlayen har egne render-funksjoner som er no-ops når den er lukket, og hektes inn i de eksisterende `renderAll()`/`renderProgress()`-løkkene slik at den alltid er i synk. Ingen service worker.

**Tech Stack:** Ren statisk HTML/CSS/JS (ingen build), Spotify Web API (allerede koblet), Wake Lock API, web-manifest.

**Testing:** Appen har ikke testrammeverk, og ekte avspilling krever Spotify Premium + telefon. Hver oppgave verifiseres derfor **manuelt** (åpne `index.html` lokalt i nettleser / på telefon). Verifikasjonssteg er konkrete klikk + forventet resultat, ikke `pytest`.

---

## File Structure

- **Modify** `index.html` — all ny UI/CSS/JS legges her (appen er bevisst én fil). Innsettingspunkter:
  - `<style>` (før `</style>`, etter linje ~165): alle `.km-*`-regler.
  - `<body>` (i `.songhead .row`, ~linje 231): «▶ Kampmodus»-knapp.
  - `<body>` (rett før `<script>`, ~linje 315): hele `#kampmodus`-overlayen.
  - `<head>` (etter viewport-meta): manifest-lenke + apple-touch-icon + mobil-metatagger.
  - `<script>`: nye funksjoner + event-wiring + innhekting i `renderAll`/`renderProgress`/`loadDevices`.
- **Create** `manifest.webmanifest` — PWA-manifest (installerbar).
- **Create** `assets/icon-192.png`, `assets/icon-512.png`, `assets/icon.svg` — app-ikoner.

---

### Task 1: «▶ Kampmodus»-inngang + tom overlay (skjelett)

**Files:**
- Modify: `index.html` (`.songhead .row` ~231; før `<script>` ~315; `<style>` ~165)

- [ ] **Step 1: Legg til inngangsknappen** i `.songhead .row` (først i rekka):

```html
      <button class="primary" id="openKamp">▶ Kampmodus</button>
```

- [ ] **Step 2: Legg til overlay-markup** rett før `<script>` (etter `</footer>`):

```html
  <div id="kampmodus" aria-hidden="true">
    <header class="km-head">
      <span class="km-brand">Droppify<small>Kampmodus</small></span>
      <button class="km-exit" id="kmExit">✕ Avslutt</button>
    </header>
    <div class="km-now" id="kmNow">
      <div class="km-lbl" id="kmNowLbl">Ingenting spilles</div>
      <div class="km-nm" id="kmNowNm">Trykk en knapp for å spille</div>
      <div class="km-bar"><div class="km-fill" id="kmFill"></div></div>
      <div class="km-time" id="kmTime">0:00</div>
    </div>
    <div class="km-dev">
      <span class="km-dot" id="kmDot"></span> Lyd: <b id="kmDevName">—</b>
      <button class="km-wake" id="kmWake">Vekk Spotify</button>
    </div>
    <main class="km-main" id="kmMain"></main>
    <footer class="km-foot">
      <button class="km-tbtn km-play paused" id="kmToggle" disabled>▶ Spill</button>
      <button class="km-tbtn km-stop" id="kmStop">■ STOPP</button>
    </footer>
  </div>
```

- [ ] **Step 3: Legg til CSS** før `</style>`:

```css
  /* ---------- Kampmodus (mobil-overlay) ---------- */
  #kampmodus{ display:none;
    --km-safe-top:env(safe-area-inset-top,0px); --km-safe-bot:env(safe-area-inset-bottom,0px); }
  body.km-on{ overflow:hidden; }
  body.km-on #kampmodus{
    display:flex; flex-direction:column; position:fixed; inset:0; z-index:1000;
    background:#15150f; color:#f4f1e6;
  }
  .km-head{ flex:0 0 auto; padding:calc(10px + var(--km-safe-top)) 14px 10px;
    display:flex; align-items:center; gap:10px; border-bottom:1px solid #333; background:#17170f; }
  .km-brand{ font-weight:800; color:#ffd400; font-size:17px; letter-spacing:.3px; }
  .km-brand small{ color:#9a9684; font-weight:600; font-size:12px; margin-left:4px; }
  .km-exit{ margin-left:auto; background:#2c2c20; color:#f4f1e6; border:none; border-radius:9px;
    font-size:15px; padding:8px 12px; font-weight:700; }
  .km-now{ flex:0 0 auto; margin:12px 14px 6px; padding:12px 14px; background:#191912;
    border:2px solid #333; border-radius:12px; transition:border-color .2s, box-shadow .2s; }
  .km-now.live{ border-color:#1db954; box-shadow:0 0 0 2px rgba(29,185,84,.22); }
  .km-lbl{ font-size:11px; letter-spacing:.07em; text-transform:uppercase; color:#9a9684; }
  .km-nm{ font-size:19px; font-weight:800; color:#ffd400; margin-top:2px;
    white-space:nowrap; overflow:hidden; text-overflow:ellipsis; }
  .km-now.live .km-nm{ color:#fff; }
  .km-bar{ height:6px; background:#2a2a1e; border-radius:4px; margin-top:9px; overflow:hidden; }
  .km-fill{ height:100%; width:0%; background:#1db954; }
  .km-time{ font-size:11px; color:#9a9684; font-family:ui-monospace,monospace; margin-top:4px; }
  .km-dev{ flex:0 0 auto; margin:0 14px 2px; display:flex; align-items:center; gap:8px;
    font-size:12px; color:#9a9684; }
  .km-dot{ width:8px; height:8px; border-radius:50%; background:#1db954; }
  .km-dot.off{ background:#d32f2f; }
  .km-wake{ margin-left:auto; background:#2c2c20; color:#e9d9a0; border:none; border-radius:8px;
    font-size:11px; font-weight:700; padding:5px 9px; }
  .km-main{ flex:1 1 auto; overflow-y:auto; padding:8px 14px 14px; -webkit-overflow-scrolling:touch; }
  .km-cat{ font-size:13px; font-weight:800; letter-spacing:.04em; text-transform:uppercase;
    color:#ffd400; margin:16px 2px 8px; display:flex; align-items:center; gap:8px; }
  .km-cat:first-child{ margin-top:4px; }
  .km-cat .n{ color:#9a9684; font-weight:700; }
  .km-grid{ display:grid; grid-template-columns:1fr 1fr; gap:11px; }
  .km-cue{ min-height:82px; border:none; border-radius:14px; padding:12px; background:#2a2a1b;
    color:#f4f1e6; font-size:18px; font-weight:800; line-height:1.15; display:flex;
    flex-direction:column; align-items:center; justify-content:center; text-align:center;
    box-shadow:inset 0 0 0 1px #3a3a26; transition:transform .05s; }
  .km-cue:active{ transform:scale(.96); }
  .km-cue.on{ outline:3px solid #1db954; outline-offset:0; background:#112117; color:#fff; }
  .km-cue.played{ opacity:.5; }
  .km-cue.on.played{ opacity:1; }
  .km-cue .sub{ display:block; font-size:11px; font-weight:600; color:rgba(255,255,255,.55); margin-top:3px; }
  .km-foot{ flex:0 0 auto; display:flex; gap:11px; padding:12px 14px calc(12px + var(--km-safe-bot));
    border-top:1px solid #333; background:#17170f; }
  .km-tbtn{ flex:1; border:none; border-radius:14px; font-size:18px; font-weight:800; padding:18px 10px; }
  .km-play{ background:#1db954; color:#07230f; }
  .km-play.paused{ background:#2c2c20; color:#9a9684; }
  .km-stop{ background:#d32f2f; color:#fff; flex:0 0 42%; }
```

- [ ] **Step 4: Verifiser manuelt (statisk)** — midlertidig: åpne DevTools-konsoll på `index.html` og kjør `document.body.classList.add('km-on')`.
Forventet: Fullskjerm mørk overlay med gul «Droppify Kampmodus»-topp, «Ingenting spilles»-kort, enhets-chip, tomt midtfelt, og bunn-transport (grønn «▶ Spill» + rød «■ STOPP»). Kjør `document.body.classList.remove('km-on')` → overlayen forsvinner, vanlig visning uendret. (Knappene gjør ingenting ennå — det kommer i Task 3.)

- [ ] **Step 5: Commit**

```bash
git add index.html
git commit -m "feat(kampmodus): overlay-skjelett + inngangsknapp"
```

---

### Task 2: Render cues inn i kampmodus (gjenbruk kategorier/farge/spilt-status)

**Files:**
- Modify: `index.html` (`<script>`, ny funksjon i render-seksjonen ~etter `renderSongs`)

- [ ] **Step 1: Legg til render-funksjonene** (plasser rett etter `renderSongs()`-funksjonen, før `toggleCat`):

```js
function renderKampDevice() {
  const sel = $("deviceSel");
  const opt = sel.options[sel.selectedIndex];
  const has = !!(opt && opt.value);
  $("kmDevName").textContent = has ? opt.textContent.trim().replace(/\s*\(aktiv\)$/, "") : "Ingen enhet";
  $("kmDot").classList.toggle("off", !has);
}
function renderKampTransport() {
  const s = songs.find(x => x.id === activeId);
  const t = $("kmToggle");
  t.textContent = playing ? "⏸ Pause" : "▶ Spill";
  t.className = "km-tbtn km-play" + (playing ? "" : " paused");
  t.disabled = !s;
}
function renderKampmodus() {
  if (!document.body.classList.contains("km-on")) return;
  const groups = {};
  songs.forEach(s => { const c = (s.category || "").trim(); (groups[c] = groups[c] || []).push(s); });
  const order = orderedCats(groups);
  $("kmMain").innerHTML = order.map(c => {
    const col = catColor[c];
    const style = col ? ` style="box-shadow:inset 0 0 0 2px ${esc(col)}"` : "";
    const cues = groups[c].map(s => {
      const active = s.id === activeId;
      const wasPlayed = played.has(s.id);
      const cls = "km-cue" + (active ? " on" : "") + (wasPlayed ? " played" : "");
      return `<button class="${cls}" data-id="${s.id}"${style}>${esc(s.name)}<span class="sub">fra ${fmtMs(s.startMs)}</span></button>`;
    }).join("");
    return `<div class="km-cat">${esc(c || "Uten kategori")} <span class="n">· ${groups[c].length}</span></div><div class="km-grid">${cues}</div>`;
  }).join("") || `<p class="km-lbl" style="margin:20px 14px">Ingen sanger ennå. Legg dem til i vanlig visning.</p>`;
  renderKampTransport();
  renderKampDevice();
}
```

- [ ] **Step 2: Hekt renderKampmodus inn i renderAll** — i `renderAll()`, endre siste linje fra:

```js
  renderTransport(); renderSongs();
}
```

til:

```js
  renderTransport(); renderSongs(); renderKampmodus();
}
```

- [ ] **Step 3: Verifiser manuelt (statisk)** — åpne `index.html`, kjør i konsollen `document.body.classList.add('km-on'); renderKampmodus();`.
Forventet: Midtfeltet viser kategori-overskrifter (f.eks. «ANNET · 1») med 2-kolonners rutenett av store knapper; standard-sangen «Wake Me Up» vises som en cue med «fra 0:00». Legg en kategorifarge på en kategori i vanlig visning → cuen får farget ramme. Rydd opp: `document.body.classList.remove('km-on')`.

- [ ] **Step 4: Commit**

```bash
git add index.html
git commit -m "feat(kampmodus): render cues med kategori, farge og spilt-status"
```

---

### Task 3: Åpne/lukke + knytt knapper til eksisterende avspilling

**Files:**
- Modify: `index.html` (`<script>`, ny åpne/lukk-funksjon + event-wiring i `// ---------- Events ----------`)

- [ ] **Step 1: Legg til åpne/lukk-funksjonene** (plasser rett over `// ---------- Events ----------`):

```js
// ---------- Kampmodus åpne/lukk ----------
function openKampmodus() {
  document.body.classList.add("km-on");
  $("kampmodus").setAttribute("aria-hidden", "false");
  if (loggedIn()) { startProgress(); loadDevices(); }
  renderKampmodus();
  acquireWakeLock();
}
function closeKampmodus() {
  document.body.classList.remove("km-on");
  $("kampmodus").setAttribute("aria-hidden", "true");
  releaseWakeLock();
}
```

- [ ] **Step 2: Legg til event-wiring** i `// ---------- Events ----------`-blokken (f.eks. rett etter `$("bigStop").onclick = doStop;`):

```js
$("openKamp").onclick = openKampmodus;
$("kmExit").onclick = closeKampmodus;
$("kmToggle").onclick = toggleActive;
$("kmStop").onclick = doStop;
$("kmMain").addEventListener("click", (e) => {
  const b = e.target.closest(".km-cue"); if (!b) return;
  onCardPlay(b.dataset.id);
});
```

> Merk: `acquireWakeLock`/`releaseWakeLock` defineres i Task 5 og `wakeSpotify`/`$("kmWake")` i Task 6. Fram til da vil `openKampmodus` kaste på `acquireWakeLock()`. For å kunne teste Task 3 isolert: legg midlertidig `function acquireWakeLock(){} function releaseWakeLock(){}` øverst i script-blokka og fjern dem igjen i Task 5. (Hvis du kjører Task 3→6 i strekk uten å teste imellom, kan du hoppe over stubbene.)

- [ ] **Step 3: Verifiser manuelt (statisk)** — åpne `index.html`. Klikk «▶ Kampmodus».
Forventet: Overlay åpnes. Klikk ✕ Avslutt → tilbake til vanlig visning. Åpne igjen; klikk en cue → cuen får grønn ramme og «▶ Spill» blir «⏸ Pause» (selve lyden krever Spotify, Task 4; her sjekker vi kun at UI-state oppdateres / at `playStatus` i vanlig visning viser forsøket). STOPP → cue-rammen forsvinner.

- [ ] **Step 4: Commit**

```bash
git add index.html
git commit -m "feat(kampmodus): åpne/lukk og koble cue/transport til avspilling"
```

---

### Task 4: Fremdrift i «Nå spiller»-kortet + telefon-foretrukket enhet

**Files:**
- Modify: `index.html` (`<script>`: ny `renderKampProgress`, innhekting i `renderProgress`, endret `loadDevices`)

- [ ] **Step 1: Legg til `renderKampProgress`** (plasser rett etter `renderProgress()`):

```js
function renderKampProgress() {
  if (!document.body.classList.contains("km-on")) return;
  const now = $("kmNow"), nm = $("kmNowNm"), lbl = $("kmNowLbl"), fill = $("kmFill"), tm = $("kmTime");
  const s = songs.find(x => x.id === activeId);
  const live = (!!s || !!prog.name) && prog.playing;
  now.classList.toggle("live", live);
  if (!s && !prog.name) {
    lbl.textContent = "Ingenting spilles";
    nm.textContent = "Trykk en knapp for å spille";
    fill.style.width = "0%"; tm.textContent = "0:00";
    return;
  }
  lbl.textContent = prog.playing ? "● Nå spiller" : "⏸ Pauset";
  nm.textContent = s ? s.name : (prog.name || "—");
  if (prog.dur) {
    let cur = prog.ms + (prog.playing ? Date.now() - prog.at : 0);
    if (cur > prog.dur) cur = prog.dur;
    fill.style.width = (cur / prog.dur * 100).toFixed(1) + "%";
    tm.textContent = fmtClock(cur) + " / " + fmtClock(prog.dur);
  } else { fill.style.width = "0%"; tm.textContent = ""; }
}
```

- [ ] **Step 2: Hekt den inn i `renderProgress`** — legg til som siste linje inne i `renderProgress()` (rett før den avsluttende `}`):

```js
  renderKampProgress();
```

- [ ] **Step 3: Gjør `loadDevices` telefon-foretrukket + oppdater chip** — erstatt hele `loadDevices()` med:

```js
async function loadDevices() {
  const sel = $("deviceSel");
  try {
    const j = await api("/me/player/devices");
    const devs = (j && j.devices) || [];
    if (!devs.length) { sel.innerHTML = "<option value=''>— ingen enheter funnet —</option>"; renderKampDevice(); return; }
    const saved = localStorage.getItem(LS.dev);
    let pick = (saved && devs.find(d => d.id === saved)) ? saved : null;
    if (!pick) { const act = devs.find(d => d.is_active); if (act) pick = act.id; }
    if (!pick) { const ph = devs.find(d => d.type === "Smartphone"); pick = ph ? ph.id : devs[0].id; }
    sel.innerHTML = devs.map(d =>
      `<option value="${d.id}" ${d.id === pick ? "selected" : ""}>${esc(d.name)} ${d.is_active ? "(aktiv)" : ""}</option>`).join("");
    localStorage.setItem(LS.dev, sel.value);
    renderKampDevice();
  } catch (e) { setStatus($("playStatus"), "Klarte ikke hente enheter: " + e.message, "err"); }
}
```

- [ ] **Step 4: Verifiser manuelt (krever Spotify)** — på en maskin med Spotify åpen og Client ID satt: koble til, åpne Kampmodus, trykk en cue.
Forventet: «Nå spiller»-kortet blir grønt, viser sangnavn, fremdriftsstrek beveger seg, tid teller `m:ss / m:ss`. Enhets-chip viser enhetsnavnet med grønn prikk. STOPP → kortet går tilbake til «Ingenting spilles».
(Uten Spotify: verifiser i det minste at `renderKampProgress()` ikke kaster, og at chip viser «Ingen enhet» med rød prikk.)

- [ ] **Step 5: Commit**

```bash
git add index.html
git commit -m "feat(kampmodus): fremdrift i nå-spiller-kort + telefon-foretrukket enhet"
```

---

### Task 5: Wake Lock (hold skjermen våken)

**Files:**
- Modify: `index.html` (`<script>`: nye funksjoner + `visibilitychange`-lytter)

- [ ] **Step 1: Legg til Wake Lock-funksjonene** (plasser rett over `openKampmodus`; fjern evt. midlertidige stubs fra Task 3):

```js
// ---------- Wake Lock (hold skjermen våken i kampmodus) ----------
let wakeLock = null;
async function acquireWakeLock() {
  try {
    if ("wakeLock" in navigator) {
      wakeLock = await navigator.wakeLock.request("screen");
      wakeLock.addEventListener("release", () => { wakeLock = null; });
    }
  } catch (e) { /* ignorer – skjerm kan slukne, ikke kritisk */ }
}
function releaseWakeLock() {
  try { if (wakeLock) { wakeLock.release(); wakeLock = null; } } catch (e) {}
}
document.addEventListener("visibilitychange", () => {
  if (document.visibilityState === "visible" && document.body.classList.contains("km-on") && !wakeLock) {
    acquireWakeLock();
  }
});
```

- [ ] **Step 2: Verifiser manuelt (telefon/desktop)** — åpne Kampmodus. På støttet nettleser skal skjermen holdes våken. Verifiser at ingen feil kastes i konsollen ved åpne/lukk, og at `navigator.wakeLock && wakeLock` er satt mens kampmodus er åpen (sjekk i konsoll: `wakeLock !== null`). Lukk → `wakeLock === null`.

- [ ] **Step 3: Commit**

```bash
git add index.html
git commit -m "feat(kampmodus): Wake Lock mens kampmodus er åpen"
```

---

### Task 6: «Vekk Spotify» (gjenopprett tapt enhet)

**Files:**
- Modify: `index.html` (`<script>`: ny `wakeSpotify` + event-wiring)

- [ ] **Step 1: Legg til `wakeSpotify`** (plasser rett etter `loadDevices()`):

```js
async function wakeSpotify() {
  setStatus($("playStatus"), "Vekker Spotify …", "ok");
  try {
    await loadDevices();
    const d = dev();
    if (!d) { setStatus($("playStatus"), "Fant ingen enhet. Åpne Spotify-appen på telefonen og spill av noe kort.", "err"); renderKampDevice(); return; }
    await api("/me/player", "PUT", { device_ids: [d], play: false });
    setStatus($("playStatus"), "✓ Forsøkte å vekke Spotify på valgt enhet. Prøv en cue igjen.", "ok");
  } catch (e) {
    setStatus($("playStatus"), "Klarte ikke vekke Spotify: " + e.message, "err");
  }
  renderKampDevice();
}
```

- [ ] **Step 2: Legg til event-wiring** i Events-blokka (ved siden av de andre `km`-lytterne):

```js
$("kmWake").onclick = wakeSpotify;
```

- [ ] **Step 3: Verifiser manuelt (krever Spotify)** — pause avspilling lenge nok til at telefonens Spotify faller av Connect (eller lukk Spotify-appen), åpne Kampmodus, trykk «Vekk Spotify».
Forventet: Enhetslista hentes på nytt, playback forsøkes overført til valgt enhet, status viser «Forsøkte å vekke …». En påfølgende cue spiller på telefonen. (Uten Spotify: verifiser at knappen gir «Fant ingen enhet …»-melding uten å kaste.)

- [ ] **Step 4: Commit**

```bash
git add index.html
git commit -m "feat(kampmodus): «Vekk Spotify» gjenoppretter tapt enhet"
```

---

### Task 7: Installerbar (manifest + apple-touch-icon + metatagger)

**Files:**
- Create: `manifest.webmanifest`, `assets/icon.svg`, `assets/icon-192.png`, `assets/icon-512.png`
- Modify: `index.html` (`<head>`)

- [ ] **Step 1: Lag ikon-SVG** `assets/icon.svg` (samme motiv som header-logoen, på mørk bakgrunn):

```svg
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 512 512" width="512" height="512">
  <rect width="512" height="512" rx="96" fill="#15150f"/>
  <g transform="translate(96 96) scale(6.666)">
    <path d="M4 43 L4 12 Q4 7 9 7 L39 7 Q44 7 44 12 L44 43" fill="none" stroke="#ffd400" stroke-width="3" stroke-linecap="round"/>
    <g stroke="#ffd400" stroke-width="1.4" opacity=".5">
      <line x1="14" y1="8" x2="14" y2="43"/><line x1="24" y1="8" x2="24" y2="43"/><line x1="34" y1="8" x2="34" y2="43"/>
      <line x1="5" y1="15" x2="43" y2="15"/><line x1="5" y1="25" x2="43" y2="25"/><line x1="5" y1="35" x2="43" y2="35"/>
    </g>
    <circle cx="24" cy="25" r="11" fill="#ffd400" stroke="#15150f" stroke-width="1.8"/>
    <path d="M20 19 L20 31 L30 25 Z" fill="#15150f"/>
  </g>
</svg>
```

- [ ] **Step 2: Rasteriser til PNG** (192 og 512 px). Prøv i rekkefølge til én lykkes:

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard/assets
# a) rsvg-convert (hvis installert)
rsvg-convert -w 512 -h 512 icon.svg -o icon-512.png && rsvg-convert -w 192 -h 192 icon.svg -o icon-192.png || \
# b) macOS qlmanage
( qlmanage -t -s 512 -o . icon.svg && mv icon.svg.png icon-512.png && qlmanage -t -s 192 -o . icon.svg && mv icon.svg.png icon-192.png ) || \
# c) Python Pillow + cairosvg hvis tilgjengelig
python3 -c "import cairosvg; cairosvg.svg2png(url='icon.svg', write_to='icon-512.png', output_width=512, output_height=512); cairosvg.svg2png(url='icon.svg', write_to='icon-192.png', output_width=192, output_height=192)"
```

Verifiser at begge PNG-ene finnes: `ls -la icon-192.png icon-512.png`.

- [ ] **Step 3: Lag manifest** `manifest.webmanifest`:

```json
{
  "name": "Droppify – Sandnes IBK",
  "short_name": "Droppify",
  "description": "Musikk rett til droppet – soundboard for Sandnes IBK.",
  "start_url": "./index.html",
  "scope": "./",
  "display": "standalone",
  "orientation": "portrait",
  "background_color": "#15150f",
  "theme_color": "#15150f",
  "icons": [
    { "src": "assets/icon-192.png", "sizes": "192x192", "type": "image/png" },
    { "src": "assets/icon-512.png", "sizes": "512x512", "type": "image/png" },
    { "src": "assets/icon-512.png", "sizes": "512x512", "type": "image/png", "purpose": "maskable" }
  ]
}
```

- [ ] **Step 4: Legg til metatagger i `<head>`** (etter `<meta name="viewport" ...>`; viewport skal ha `viewport-fit=cover`):

```html
  <link rel="manifest" href="manifest.webmanifest">
  <meta name="theme-color" content="#15150f">
  <meta name="apple-mobile-web-app-capable" content="yes">
  <meta name="apple-mobile-web-app-status-bar-style" content="black-translucent">
  <meta name="apple-mobile-web-app-title" content="Droppify">
  <link rel="apple-touch-icon" href="assets/icon-192.png">
```

Kontroller samtidig at viewport-metaen inneholder `viewport-fit=cover` (legg til hvis den mangler):
`<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">`

- [ ] **Step 5: Verifiser manuelt** — kjør en lokal server (`python3 -m http.server 8080` i repo-rota) og åpne `http://localhost:8080/` i Chrome → DevTools → Application → Manifest: navn, farger og ikoner skal vises uten feil. (På telefon via Pages: Del → «Legg til på Hjem-skjerm» gir Droppify-ikon.)

- [ ] **Step 6: Commit**

```bash
git add manifest.webmanifest assets/icon.svg assets/icon-192.png assets/icon-512.png index.html
git commit -m "feat(kampmodus): installerbar PWA (manifest + ikoner + metatagger)"
```

---

### Task 8: Opprett repo, GitHub Pages, og lanser

**Files:** (ingen kodeendringer — publisering)

- [ ] **Step 1:** Opprett public repo `mgjesdal79/innebandy-soundboard`, push `main`.
- [ ] **Step 2:** Aktiver GitHub Pages (branch `main`, root). Live-URL: `https://mgjesdal79.github.io/innebandy-soundboard/`.
- [ ] **Step 3:** I Spotify Developer Dashboard: legg til redirect-URI = Pages-URL-en. (Martins engangsoppgave — jeg kan ikke gjøre den for ham.)
- [ ] **Step 4:** Verifiser på telefon: åpne Pages-URL, Innstillinger → lim inn Client ID → Koble til, åpne Kampmodus, spill en cue. «Legg til på Hjem-skjerm».

---

## Self-Review

**Spec-dekning (mot «Mobil / Kampmodus»-tillegget i specen):**
- Telefon = hovedenhet, telefonens egen Spotify: Task 4 (telefon-foretrukket `loadDevices`) + eksisterende device-targeting i `playSong`. ✓
- Approach A (kampmodus-visning inni `index.html`): Task 1–3. ✓
- Kampmodus-skjerm (topplinje/nå-spiller/enhets-chip/cue-grid/footer/safe-area): Task 1 (markup+CSS), Task 2 (cues), Task 4 (fremdrift). ✓
- «Vekk Spotify»: Task 6. ✓
- Wake Lock + re-acquire på visibilitychange: Task 5. ✓
- Installerbar (manifest, apple-touch-icon, metatagger, ingen SW): Task 7. ✓
- Inngang «▶ Kampmodus» i vanlig visning: Task 1 Step 1. ✓
- Latens/forutsetninger/YAGNI: dokumentert i spec, ingen kode. ✓

**Placeholder-skann:** Ingen TBD/TODO. All kode er konkret. Ikon-rasterisering har tre fallback-kommandoer med eksplisitt verifisering.

**Type-/navnekonsistens:** `renderKampmodus`, `renderKampTransport`, `renderKampDevice`, `renderKampProgress`, `openKampmodus`, `closeKampmodus`, `acquireWakeLock`, `releaseWakeLock`, `wakeSpotify` brukes konsistent. Element-IDer (`openKamp`, `kmExit`, `kmToggle`, `kmStop`, `kmWake`, `kmMain`, `kmNow`, `kmNowLbl`, `kmNowNm`, `kmFill`, `kmTime`, `kmDevName`, `kmDot`) matcher mellom markup (Task 1) og JS (Task 2–6). Gjenbrukte eksisterende funksjoner (`onCardPlay`, `toggleActive`, `doStop`, `orderedCats`, `fmtMs`, `fmtClock`, `esc`, `dev`, `api`, `loggedIn`, `startProgress`) er verifisert mot `index.html`.

**Avhengighetsrekkefølge:** Task 3 refererer `acquireWakeLock`/`releaseWakeLock` (Task 5) og `wakeSpotify` (Task 6) — løst med eksplisitt midlertidig-stub-note i Task 3 Step 2, eller ved å kjøre 3→6 i strekk.
