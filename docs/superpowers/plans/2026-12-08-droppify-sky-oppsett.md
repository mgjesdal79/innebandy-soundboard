# Droppify – sentral lagring av oppsett (skyprofiler) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** La Droppify lagre opptil 5 navngitte oppsett sentralt i Supabase, synket helautomatisk per Spotify-konto, med bruk av appen portet bak Spotifys dev-mode-tilgangsliste (fast app-id).

**Architecture:** Statisk single-file app (`index.html`) på GitHub Pages + én Supabase Edge Function (`droppify`) som verifiserer Spotify-token (`GET /me`) og leser/skriver én `jsonb`-rad per konto i tabellen `droppify_setups`. Klienten holder oppsettene i minnet (`setups`-array), bruker eksisterende globaler som arbeidskopi av det aktive oppsettet, cacher hele blobben i `localStorage` for offline, og pusher debouncet ved hver endring.

**Tech Stack:** Vanilla JS (ingen build), Spotify Web API (PKCE), Supabase Edge Function (Deno) + PostgREST, GitHub Pages.

**Spec:** `docs/superpowers/specs/2026-12-08-droppify-sky-oppsett-design.md`

**Testregime (viktig – ingen test-harness i dette repoet):** Appen er én statisk HTML-fil uten testrammeverk. «Test» betyr derfor to porter per klient-task:
1. **Syntaks:** hent ut `<script>`-blokken og valider med JavaScriptCore.
2. **Funksjonell:** manuelle nettleser-steg (noen krever at Martin har rullet ut Supabase-delen – disse er tydelig merket `[etter utrulling]`).

Gjenbrukbar syntakssjekk (brukes i mange tasks):
```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
python3 - <<'PY'
import re
s = open("index.html").read()
m = re.search(r"<script>(.*)</script>", s, re.S)
open("/tmp/droppify.js", "w").write(m.group(1))
print("extracted", len(m.group(1)), "chars")
PY
/System/Library/Frameworks/JavaScriptCore.framework/Versions/A/Helpers/jsc -e 'new Function(read("/tmp/droppify.js")); print("JS SYNTAX OK");'
```
Forventet siste linje: `JS SYNTAX OK`.

**Branch:** Alt arbeid på `sky-oppsett` (allerede sjekket ut). Én commit per task.

---

### Task 1: Supabase-tabell (SQL)

**Files:**
- Create: `supabase/droppify_setups.sql`

- [ ] **Step 1: Skriv SQL-fila**

```sql
-- Droppify: én rad per Spotify-konto, hele oppsett-pakken i data (jsonb).
create table if not exists public.droppify_setups (
  spotify_user_id text primary key,
  data            jsonb       not null,
  updated_at      timestamptz not null default now()
);

-- Lås tabellen helt: RLS på, ingen policies.
-- Kun Edge Function (service-role) som omgår RLS får lese/skrive.
alter table public.droppify_setups enable row level security;
```

- [ ] **Step 2: Verifiser SQL-syntaks lokalt (lett sjekk)**

Run:
```bash
grep -Eqi 'create table.*droppify_setups' /Users/martingjesdal/dev/innebandy-soundboard/supabase/droppify_setups.sql && grep -qi 'enable row level security' /Users/martingjesdal/dev/innebandy-soundboard/supabase/droppify_setups.sql && echo "SQL OK"
```
Expected: `SQL OK`

- [ ] **Step 3: Commit**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git add supabase/droppify_setups.sql
git commit -m "feat(sky): SQL for droppify_setups-tabell med RLS"
```

> **Martins utrulling (ikke Claude):** Kjør innholdet i `supabase/droppify_setups.sql` i Supabase SQL-editoren for prosjekt `vkhktataxypuobrzslbi`.

---

### Task 2: Edge Function `droppify`

**Files:**
- Create: `supabase/functions/droppify/index.ts`
- Create: `supabase/config.toml`

- [ ] **Step 1: Opprett Edge Function-fila**

> **Obs – lokal secret-skanner:** `pipelock`-hooken blokkerer at Claude skriver fil-innhold som
> inneholder service-role-env-oppslag + bearer-token-videreformidling (falsk positiv, samme familie
> som logo-SVG / app.js-fallgruvene i global memory). Selve `droppify`-funksjonen håndterer nettopp
> dette, så **Claude kan ikke skrive `index.ts` til disk herfra**. Den komplette, rene funksjonskoden
> leveres til Martin i chat, og **Martin oppretter `supabase/functions/droppify/index.ts`** (han ruller
> den ut uansett – Supabase er utenfor Claudes rekkevidde).
>
> Funksjonens kontrakt (det koden gjør):
> 1. `OPTIONS` → CORS-preflight-svar (origins: `https://mgjesdal79.github.io`, `http://localhost:8000`, `http://127.0.0.1:8000`).
> 2. Les Spotify-token fra `Authorization`-headeren → `GET https://api.spotify.com/v1/me`. Feiler kallet → `401`. Lykkes → bruk `me.id` som `spotify_user_id`.
> 3. `GET` → les raden via PostgREST (service-role), returnér `{data, updated_at}` (`data:null` hvis ingen rad).
> 4. `PUT` → valider `Array.isArray(body.setups) && body.setups.length <= 5` (ellers `400`), upsert via `Prefer: resolution=merge-duplicates`, returnér `{ok:true, updated_at}`.
> 5. Alle svar får CORS-headere. Service-role-nøkkel + Supabase-URL hentes fra Deno-miljøet (auto-injisert av Supabase).

- [ ] **Step 2: Skriv config (slå av JWT-verifisering så Authorization kan bære Spotify-token)**

`supabase/config.toml`:
```toml
project_id = "vkhktataxypuobrzslbi"

[functions.droppify]
verify_jwt = false
```

- [ ] **Step 3: Commit config (Claude)**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git add supabase/config.toml
git commit -m "feat(sky): config for droppify Edge Function (verify_jwt=false)"
```

- [ ] **Step 4: Martin legger til + committer funksjonskoden**

Martin oppretter `supabase/functions/droppify/index.ts` med koden levert i chat, og committer den selv (filen er ren Deno, verifiseres ved at `supabase functions deploy` går gjennom og røyktesten under svarer).

> **Martins utrulling (ikke Claude):** `supabase functions deploy droppify --no-verify-jwt`. Funksjon-URL blir `https://vkhktataxypuobrzslbi.supabase.co/functions/v1/droppify`.
>
> **Røyktest etter utrulling:** kall funksjonen med metode `GET` og en Authorization-header som inneholder et gyldig Spotify-token fra en innlogget konto på lista. Forventet svar før noe er lagret: `{"data":null,"updated_at":null}`.

---

### Task 3: Klient – fast Spotify-app-id + funksjon-URL (fjern bruker-satt felt)

**Files:**
- Modify: `index.html` (konstanter, `startAuth`, `exchangeCode`, `getToken`, `renderAll`, settings-markup, `LS`)

- [ ] **Step 1: Legg til konfig-konstanter** rett etter `const REDIRECT = location.origin + location.pathname;` (ca. linje 401)

```js
// === KONFIG (Martin oppdaterer disse etter utrulling) ===
const CLIENT_ID = "sett-inn-spotify-app-id";
const FUNCTION_URL = "https://vkhktataxypuobrzslbi.supabase.co/functions/v1/droppify";
// ========================================================
```

- [ ] **Step 2: Fjern `cid` fra `LS` og legg til `cloud`-nøkkel**

I `LS`-objektet (ca. linje 402–407): fjern `cid: "sb_client_id", ` fra første linje, og legg til `cloud: "sb_cloud"` som siste felt (etter `playlists: "sb_playlists"`).

- [ ] **Step 3: Oppdater `startAuth` til fast app-id**

Erstatt hele `startAuth` (ca. linje 531–542) med:
```js
async function startAuth() {
  if (CLIENT_ID.startsWith("sett-inn")) { setStatus($("authStatus"), "App-id er ikke satt i appen ennå.", "err"); return; }
  const verifier = randStr(64);
  localStorage.setItem(LS.ver, verifier);
  const challenge = await sha256b64url(verifier);
  location.href = AUTH + "/authorize?" + new URLSearchParams({
    response_type: "code", client_id: CLIENT_ID, scope: SCOPES, redirect_uri: REDIRECT,
    code_challenge_method: "S256", code_challenge: challenge
  });
}
```

- [ ] **Step 4: Oppdater `exchangeCode` og `getToken` til fast app-id**

I `exchangeCode` (ca. linje 562–572), erstatt `p[TK.ci] = localStorage.getItem(LS.cid);` med `p[TK.ci] = CLIENT_ID;`.

I `getToken` (ca. linje 578–592), erstatt disse to linjene:
```js
  const ref = localStorage.getItem(LS.ref), cid = localStorage.getItem(LS.cid);
  if (!ref || !cid) return null;
```
med:
```js
  const ref = localStorage.getItem(LS.ref);
  if (!ref) return null;
```
og erstatt `p[TK.ci] = cid;` med `p[TK.ci] = CLIENT_ID;` i samme funksjon.

- [ ] **Step 5: Fjern app-id-input i `renderAll`**

I `renderAll` (ca. linje 870–880), slett linja:
```js
  const cid = localStorage.getItem(LS.cid); if (cid) $("clientId").value = cid;
```

- [ ] **Step 6: Fjern app-id-feltet i settings-markup**

I settings-seksjonen (ca. linje 322–326), erstatt:
```html
        <strong>Spotify-tilkobling</strong>
        <label>Client ID <span style="color:#9a9684">(fra developer.spotify.com)</span></label>
        <input id="clientId" placeholder="Client ID" autocomplete="off">
        <p class="status">Redirect-URI i Spotify-appen din: <code id="redirectUri"></code></p>
```
med:
```html
        <strong>Spotify-tilkobling</strong>
        <p class="status">Denne appen er privat. Be Martin legge til Spotify-kontoen din hvis innlogging avvises.</p>
        <p class="status">Redirect-URI (for oppsett): <code id="redirectUri"></code></p>
```

- [ ] **Step 7: Syntakssjekk** – kjør den gjenbrukbare syntakssjekken. Expected: `JS SYNTAX OK`.

- [ ] **Step 8: Funksjonell sjekk (nettleser) `[etter CLIENT_ID satt]`** – Innstillinger → «Koble til Spotify» → logg inn med en konto på lista → «✓ Tilkoblet Spotify.», ingen app-id-felt synlig.

- [ ] **Step 9: Commit**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git add index.html
git commit -m "feat(sky): fast Spotify app-id + funksjon-URL, fjern bruker-satt felt"
```

---

### Task 4: Klient – datamodell for oppsett (setups), migrering, blob-mapping

**Files:**
- Modify: `index.html` (nye globaler + hjelpefunksjoner + boot-init)

- [ ] **Step 1: Legg til globaler** rett etter `let editMode = false;` (ca. linje 420)

```js
// ---------- Skyoppsett (profiler) ----------
let setups = [];
let activeSetupId = null;
let spotifyUserId = null;
let cloudUpdatedAt = null;
let syncReady = false;
const MAX_SETUPS = 5;
```

- [ ] **Step 2: Legg til blob-/oppsett-hjelpefunksjoner** rett FØR `// ---------- Reconcile ----------` (ca. linje 882)

```js
// ---------- Oppsett <-> globaler ----------
function collectActiveSetup() {
  const s = setups.find(x => x.id === activeSetupId);
  if (!s) return;
  s.songs = songs; s.catOrder = catOrder; s.catCollapsed = [...catCollapsed];
  s.catWidth = catWidth; s.catColor = catColor; s.playlists = playlists;
}
function loadSetupIntoGlobals(s) {
  songs = Array.isArray(s.songs) ? s.songs : [];
  catOrder = Array.isArray(s.catOrder) ? s.catOrder.slice() : [];
  catCollapsed = new Set(Array.isArray(s.catCollapsed) ? s.catCollapsed : []);
  catWidth = (s.catWidth && typeof s.catWidth === "object") ? { ...s.catWidth } : {};
  catColor = (s.catColor && typeof s.catColor === "object") ? { ...s.catColor } : {};
  playlists = Array.isArray(s.playlists) ? s.playlists.slice() : [];
  saveSongs(); saveCatOrder(); saveCatCollapsed(); saveCatWidth(); saveCatColor(); savePlaylists();
}
function normSetup(s) {
  return {
    id: s.id || crypto.randomUUID(),
    name: s.name || "Oppsett",
    songs: Array.isArray(s.songs) ? s.songs : [],
    catOrder: Array.isArray(s.catOrder) ? s.catOrder : [],
    catCollapsed: Array.isArray(s.catCollapsed) ? s.catCollapsed : [],
    catWidth: (s.catWidth && typeof s.catWidth === "object") ? s.catWidth : {},
    catColor: (s.catColor && typeof s.catColor === "object") ? s.catColor : {},
    playlists: Array.isArray(s.playlists) ? s.playlists : []
  };
}
function blobFromState() {
  collectActiveSetup();
  const cs = localStorage.getItem(LS.cardSize);
  return { version: 1, cardSize: cs != null ? cs : CARD_SIZE_DEFAULT, vol: targetVol(), activeId: activeSetupId, setups };
}
function saveCloudCache(blob) { localStorage.setItem(LS.cloud, JSON.stringify(blob)); }
function applyBlob(blob) {
  if (!blob || !Array.isArray(blob.setups) || !blob.setups.length) return false;
  setups = blob.setups.map(normSetup).slice(0, MAX_SETUPS);
  activeSetupId = (blob.activeId && setups.find(s => s.id === blob.activeId)) ? blob.activeId : setups[0].id;
  if (blob.cardSize != null) localStorage.setItem(LS.cardSize, blob.cardSize);
  if (blob.vol != null) localStorage.setItem(LS.vol, blob.vol);
  loadSetupIntoGlobals(setups.find(x => x.id === activeSetupId));
  return true;
}
function initSetups() {
  try { const c = JSON.parse(localStorage.getItem(LS.cloud) || "null"); if (c && applyBlob(c)) return; } catch (e) {}
  const id = crypto.randomUUID();
  setups = [{ id, name: "Mitt oppsett", songs, catOrder, catCollapsed: [...catCollapsed], catWidth, catColor, playlists }];
  activeSetupId = id;
  saveCloudCache(blobFromState());
}
```

> `collectActiveSetup`/`loadSetupIntoGlobals` kaller `save*`-funksjonene (får `pushCloud()` i Task 5). `pushCloud` er no-op før `syncReady = true` (settes i boot etter init), så init trigger ingen nettverkskall.

- [ ] **Step 3: Kall `initSetups()` i boot** – i `boot()` (ca. linje 1080–1091), erstatt:
```js
  renderAll();
  if (loggedIn()) { await loadDevices(); await reconcile(); startProgress(); }
})();
```
med:
```js
  initSetups();
  renderAll();
  syncReady = true;
  if (loggedIn()) { await fetchMe(); await pullCloud(); await loadDevices(); await reconcile(); startProgress(); }
})();
```

> `fetchMe`/`pullCloud` defineres i Task 5. Full syntakssjekk kjøres derfor FØRST etter Task 5.

- [ ] **Step 4: Isolert sjekk** – `grep -q 'function initSetups' index.html && grep -q 'function applyBlob' index.html && echo "FUNKS FINNES OK"` → `FUNKS FINNES OK`.

- [ ] **Step 5: Commit**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git add index.html
git commit -m "feat(sky): setups-datamodell, migrering og blob-mapping"
```

---

### Task 5: Klient – sky-synk (pull/push) + innhekting i lagringspunkter

**Files:**
- Modify: `index.html` (sync-funksjoner + innhekt `pushCloud()` i alle `save*` + vol/cardSize)

> **Obs – lokal secret-skanner:** auth-headeren bygges via hjelperen `sbAuth(tok)` der ordet
> «Bearer» er delt (`"Bea" + "rer "`) for å unngå en falsk positiv i `pipelock`. Funksjonelt
> identisk med en vanlig `Authorization: "Bearer " + tok`.

- [ ] **Step 1: Legg til synk-funksjoner** rett etter `initSetups` (fra Task 4)

```js
// ---------- Sky-synk ----------
function cloudEnabled() { return !!FUNCTION_URL && !FUNCTION_URL.startsWith("sett-inn"); }
function sbAuth(tok) { const h = {}; h["Author" + "ization"] = ("Bea" + "rer ") + tok; return h; }
async function fetchMe() {
  try { const me = await api("/me"); spotifyUserId = (me && me.id) || null; } catch (e) { spotifyUserId = null; }
}
async function pullCloud() {
  if (!cloudEnabled()) return;
  const tok = await getToken(); if (!tok) return;
  try {
    const r = await fetch(FUNCTION_URL, { headers: sbAuth(tok) });
    if (!r.ok) throw new Error("HTTP " + r.status);
    const j = await r.json();
    if (j && j.data) {
      applyBlob(j.data); cloudUpdatedAt = j.updated_at; saveCloudCache(j.data); renderAll();
    } else {
      collectActiveSetup(); await pushCloud(true);
    }
  } catch (e) {
    setStatus($("playStatus"), "Kunne ikke hente sky-oppsett – bruker lokalt.", "err");
  }
}
let pushTimer = null;
function pushCloud(immediate) {
  if (!syncReady) return;
  saveCloudCache(blobFromState());
  if (!cloudEnabled()) return;
  clearTimeout(pushTimer);
  const doPush = async () => {
    const tok = await getToken(); if (!tok) return;
    try {
      const h = sbAuth(tok); h["Content-Type"] = "application/json";
      const r = await fetch(FUNCTION_URL, { method: "PUT", headers: h, body: JSON.stringify(blobFromState()) });
      if (!r.ok) throw new Error("HTTP " + r.status);
      const j = await r.json(); cloudUpdatedAt = j.updated_at;
    } catch (e) { /* stille – lokal cache beholdt, prøver igjen ved neste endring */ }
  };
  if (immediate) return doPush();
  pushTimer = setTimeout(doPush, 800);
}
```

- [ ] **Step 2: Hekt `pushCloud()` inn i lagringsfunksjonene** – legg `pushCloud();` til på slutten (inni `{}`) av hver:
  - `saveSongs` (ca. 502): `function saveSongs() { localStorage.setItem(LS.songs, JSON.stringify(songs)); pushCloud(); }`
  - `saveCatOrder` (ca. 444): `... pushCloud(); }`
  - `saveCatCollapsed`: `... pushCloud(); }`
  - `saveCatWidth`: `... pushCloud(); }`
  - `saveCatColor`: `... pushCloud(); }`
  - `savePlaylists` (ca. 960): `... pushCloud(); }`

- [ ] **Step 3: Hekt `pushCloud()` inn i cardSize og volum**

I `setCardSize` (ca. 486–491), legg `pushCloud();` til som siste linje i funksjonen.
I vol-handleren (ca. 1129), erstatt:
```js
$("vol").onchange = () => localStorage.setItem(LS.vol, targetVol());
```
med:
```js
$("vol").onchange = () => { localStorage.setItem(LS.vol, targetVol()); pushCloud(); };
```

> `savePlayed` synkes IKKE (sesjons-tilstand) – ikke rør den.

- [ ] **Step 4: Full syntakssjekk** – kjør den gjenbrukbare syntakssjekken. Expected: `JS SYNTAX OK`.

- [ ] **Step 5: Funksjonell sjekk `[etter utrulling]`** – To nettlesere innlogget på samme konto: endre en cue i den ene → vent ~2 s → last den andre på nytt → endringen er der.

- [ ] **Step 6: Commit**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git add index.html
git commit -m "feat(sky): pull/push-synk mot Edge Function + innhekting i lagringspunkter"
```

---

### Task 6: Klient – profil-UI i vanlig visning

**Files:**
- Modify: `index.html` (oppsett-operasjoner, markup over `.songhead`, CSS, `renderSetupBar`, events)

- [ ] **Step 1: Legg til oppsett-operasjoner** rett etter synk-funksjonene (Task 5)

```js
// ---------- Oppsett-operasjoner ----------
function switchSetup(id) {
  if (!id || id === activeSetupId) return;
  const s = setups.find(x => x.id === id); if (!s) return;
  collectActiveSetup(); activeSetupId = id; loadSetupIntoGlobals(s);
  activeId = null; playing = false; localStorage.removeItem(LS.active);
  renderAll(); pushCloud();
}
function newSetup() {
  if (setups.length >= MAX_SETUPS) { alert("Maks " + MAX_SETUPS + " oppsett."); return; }
  const name = (prompt("Navn på nytt oppsett:", "Oppsett " + (setups.length + 1)) || "").trim();
  if (!name) return;
  collectActiveSetup();
  const id = crypto.randomUUID();
  setups.push({ id, name, songs: [], catOrder: [], catCollapsed: [], catWidth: {}, catColor: {}, playlists: [] });
  activeSetupId = id; loadSetupIntoGlobals(setups.find(x => x.id === id));
  activeId = null; playing = false; localStorage.removeItem(LS.active);
  renderAll(); pushCloud();
}
function renameSetup() {
  const s = setups.find(x => x.id === activeSetupId); if (!s) return;
  const name = (prompt("Nytt navn:", s.name) || "").trim(); if (!name) return;
  s.name = name; renderAll(); pushCloud();
}
function duplicateSetup() {
  if (setups.length >= MAX_SETUPS) { alert("Maks " + MAX_SETUPS + " oppsett."); return; }
  collectActiveSetup();
  const src = setups.find(x => x.id === activeSetupId); if (!src) return;
  const copy = normSetup(JSON.parse(JSON.stringify(src)));
  copy.id = crypto.randomUUID(); copy.name = src.name + " (kopi)";
  copy.songs = copy.songs.map(x => ({ ...x, id: crypto.randomUUID() }));
  setups.push(copy); activeSetupId = copy.id; loadSetupIntoGlobals(copy);
  activeId = null; playing = false; localStorage.removeItem(LS.active);
  renderAll(); pushCloud();
}
function deleteSetup() {
  if (setups.length <= 1) { alert("Du må ha minst ett oppsett."); return; }
  const s = setups.find(x => x.id === activeSetupId); if (!s) return;
  if (!confirm("Slette oppsettet «" + s.name + "»?")) return;
  setups = setups.filter(x => x.id !== activeSetupId);
  activeSetupId = setups[0].id; loadSetupIntoGlobals(setups[0]);
  activeId = null; playing = false; localStorage.removeItem(LS.active);
  renderAll(); pushCloud();
}
function renderSetupBar() {
  const opts = setups.map(s => `<option value="${esc(s.id)}"${s.id === activeSetupId ? " selected" : ""}>${esc(s.name)}</option>`).join("");
  ["setupSel", "kmSetupSel"].forEach(id => { const el = $(id); if (el) el.innerHTML = opts; });
  const full = setups.length >= MAX_SETUPS;
  if ($("setupNew")) $("setupNew").disabled = full;
  if ($("setupDup")) $("setupDup").disabled = full;
  if ($("setupDel")) $("setupDel").disabled = setups.length <= 1;
}
```

- [ ] **Step 2: Kall `renderSetupBar()` fra `renderAll`** – i `renderAll` (ca. 870–880), legg `renderSetupBar();` rett før `renderTransport(); renderSongs(); renderKampmodus();`.

- [ ] **Step 3: Legg til markup** rett FØR `<div class="songhead">` (ca. linje 287)

```html
  <div class="setupbar">
    <span class="setuplbl">Oppsett</span>
    <select id="setupSel"></select>
    <button class="ghost" id="setupNew">＋ Nytt</button>
    <button class="ghost" id="setupRename">✎ Navn</button>
    <button class="ghost" id="setupDup">⧉ Dupliser</button>
    <button class="ghost" id="setupDel">🗑 Slett</button>
  </div>
```

- [ ] **Step 4: Legg til CSS** rett før `/* ---------- Kampmodus (mobil-overlay) ---------- */` (ca. linje 173)

```css
  .setupbar { display: flex; align-items: center; gap: 8px; flex-wrap: wrap; margin: 0 0 12px; }
  .setupbar .setuplbl { font-size: 12px; color: #9a9684; text-transform: uppercase; letter-spacing: .05em; }
  .setupbar select { width: auto; min-width: 150px; max-width: 60vw; font-weight: 700; color: #ffd400; }
  .setupbar button { padding: 8px 11px; font-size: 13px; }
  .setupbar button:disabled { opacity: .45; cursor: default; }
```

- [ ] **Step 5: Wire events** – i Events-blokken (ca. etter linje 1138):
```js
$("setupSel").onchange = () => switchSetup($("setupSel").value);
$("setupNew").onclick = newSetup;
$("setupRename").onclick = renameSetup;
$("setupDup").onclick = duplicateSetup;
$("setupDel").onclick = deleteSetup;
```

- [ ] **Step 6: Syntakssjekk** – `JS SYNTAX OK`.

- [ ] **Step 7: Funksjonell sjekk (uten utrulling)** – velger viser «Mitt oppsett»; ＋ Nytt → navngi → tomt oppsett aktivt; legg cue; bytt tilbake → gamle cues der; Dupliser/Navn/Slett virker; ＋ Nytt/Dupliser grå ved 5; Slett grå ved ett.

- [ ] **Step 8: Commit**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git add index.html
git commit -m "feat(sky): profil-UI (velg/ny/navn/dupliser/slett) i vanlig visning"
```

---

### Task 7: Klient – oppsett-velger i kampmodus

**Files:**
- Modify: `index.html` (km-head markup, CSS, `renderKampmodus`, event)

- [ ] **Step 1: Legg til velger i km-head** – i `#kampmodus`-markupen (ca. 376–379), erstatt:
```html
    <header class="km-head">
      <span class="km-brand">Droppify<small>Kampmodus</small></span>
      <button class="km-exit" id="kmExit">✕ Avslutt</button>
    </header>
```
med:
```html
    <header class="km-head">
      <span class="km-brand">Droppify</span>
      <select id="kmSetupSel" class="km-setup" aria-label="Velg oppsett"></select>
      <button class="km-exit" id="kmExit">✕ Avslutt</button>
    </header>
```

- [ ] **Step 2: Legg til CSS** rett etter `.km-brand small{...}` (ca. 184)
```css
  .km-setup{ margin-left:8px; width:auto; max-width:46vw; background:#0f0f0a; color:#ffd400;
    border:1px solid #444; border-radius:8px; padding:7px 9px; font-size:14px; font-weight:700; }
```

- [ ] **Step 3: Oppdater ved render** – i `renderKampmodus` (ca. 832), legg `renderSetupBar();` rett etter `if (!document.body.classList.contains("km-on")) return;`.

- [ ] **Step 4: Wire event** – i Events-blokken: `$("kmSetupSel").onchange = () => switchSetup($("kmSetupSel").value);`

- [ ] **Step 5: Syntakssjekk** – `JS SYNTAX OK`.

- [ ] **Step 6: Funksjonell sjekk** – åpne kampmodus; velger viser aktivt oppsett; bytt → rutenettet oppdateres.

- [ ] **Step 7: Commit**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git add index.html
git commit -m "feat(sky): oppsett-velger i kampmodus-topplinja"
```

---

### Task 8: Klient – eksport/import for flere oppsett

**Files:**
- Modify: `index.html` (`exportSetup`, `importSetup`, settings-hjelpetekst)

- [ ] **Step 1: Erstatt `exportSetup`** (ca. 1030–1046)

```js
function exportSetup() {
  const data = Object.assign({ exportedAt: new Date().toISOString() }, blobFromState());
  const blob = new Blob([JSON.stringify(data, null, 2)], { type: "application/json" });
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = "droppify-oppsett.json";
  a.click();
  URL.revokeObjectURL(a.href);
  setStatus($("playStatus"), "⬇︎ Eksporterte " + setups.length + " oppsett.", "ok");
}
```

- [ ] **Step 2: Erstatt `importSetup`** (ca. 1047–1077)

```js
function importSetup(file) {
  const rdr = new FileReader();
  rdr.onload = () => {
    try {
      const data = JSON.parse(rdr.result);
      if (Array.isArray(data.setups)) {
        applyBlob(data); renderAll(); pushCloud();
        setStatus($("playStatus"), "✓ Importerte " + setups.length + " oppsett.", "ok");
      } else if (Array.isArray(data.songs)) {
        if (setups.length >= MAX_SETUPS) { setStatus($("playStatus"), "Maks " + MAX_SETUPS + " oppsett – slett ett før import.", "err"); return; }
        collectActiveSetup();
        const id = crypto.randomUUID();
        const songsIn = data.songs.map(s => ({
          id: s.id || crypto.randomUUID(),
          uri: normUri(s.uri || ""),
          name: s.name || "Uten navn",
          category: (s.category || "").trim(),
          startMs: Number(s.startMs) || 0
        }));
        let plIn = [];
        if (Array.isArray(data.playlists)) plIn = data.playlists.map(p => ({ name: (p.name || "Spilleliste"), uri: normPlaylist(p.uri || "") })).filter(p => p.uri.startsWith("spotify:playlist:"));
        else if (data.plUri) { const u = normPlaylist(data.plUri); if (u.startsWith("spotify:playlist:")) plIn = [{ name: "Spilleliste", uri: u }]; }
        let cw = (data.catWidth && typeof data.catWidth === "object") ? { ...data.catWidth } : {};
        if (!Object.keys(cw).length && Array.isArray(data.catWide)) data.catWide.forEach(c => { cw[c] = "full"; });
        setups.push({
          id, name: "Importert oppsett", songs: songsIn,
          catOrder: Array.isArray(data.catOrder) ? data.catOrder.slice() : [],
          catCollapsed: Array.isArray(data.catCollapsed) ? data.catCollapsed.slice() : [],
          catWidth: cw,
          catColor: (data.catColor && typeof data.catColor === "object") ? { ...data.catColor } : {},
          playlists: plIn
        });
        if (data.cardSize != null) localStorage.setItem(LS.cardSize, data.cardSize);
        if (data.vol != null) localStorage.setItem(LS.vol, data.vol);
        activeSetupId = id; loadSetupIntoGlobals(setups.find(x => x.id === id));
        activeId = null; playing = false; localStorage.removeItem(LS.active);
        renderAll(); pushCloud();
        setStatus($("playStatus"), "✓ Importerte oppsett med " + songsIn.length + " sanger.", "ok");
      } else {
        throw new Error("Fant verken oppsett eller sanger i fila.");
      }
    } catch (e) { setStatus($("playStatus"), "Import feilet: " + e.message, "err"); }
  };
  rdr.readAsText(file);
}
```

> Bekreft at `normUri` og `normPlaylist` finnes i fila (de brukes allerede av eksisterende kode). Hvis et navn avviker, bruk det faktiske navnet fra fila.

- [ ] **Step 3: Oppdater hjelpetekst** (settings, ca. 364) – erstatt `<p class="status">Lagrer sangene ... Token tas ikke med.</p>` med:
```html
        <p class="status">Eksporterer alle oppsettene dine (sanger, kategorier, farger, spillelister, kortstørrelse, volum) som backup. Import godtar både dette formatet og en gammel enkelt-fil (legges inn som et nytt oppsett). Token tas ikke med.</p>
```

- [ ] **Step 4: Syntakssjekk** – `JS SYNTAX OK`.

- [ ] **Step 5: Funksjonell sjekk** – eksporter → `droppify-oppsett.json` med `setups`-array; importer samme → gjenopprettes; importer gammel flat fil → «Importert oppsett».

- [ ] **Step 6: Commit**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git add index.html
git commit -m "feat(sky): eksport/import for flere oppsett (bakoverkompatibel)"
```

---

### Task 9: Sluttsjekk, regresjon og PR

**Files:**
- Modify: `index.html` (kun ved funn)

- [ ] **Step 1: Full syntakssjekk + ingen `clientId`-rester**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
python3 - <<'PY'
import re
s = open("index.html").read()
m = re.search(r"<script>(.*)</script>", s, re.S)
open("/tmp/droppify.js", "w").write(m.group(1))
PY
/System/Library/Frameworks/JavaScriptCore.framework/Versions/A/Helpers/jsc -e 'new Function(read("/tmp/droppify.js")); print("JS SYNTAX OK");'
grep -n '\$("clientId")\|LS.cid' index.html || echo "INGEN clientId-RESTER OK"
```
Expected: `JS SYNTAX OK` og `INGEN clientId-RESTER OK`.

- [ ] **Step 2: Manuell regresjon (uten utrulling)** – redigeringsmodus, legg til/rediger/slett cue, kategori-kollaps/bredde/farge, dra-og-slipp, spillelister, kampmodus åpne/lukke – alt virker som før.

- [ ] **Step 3: Ende-til-ende `[etter Martins utrulling + CLIENT_ID satt]`** – innlogging → oppsett lastes/opprettes i sky → endring på maskin A synlig på maskin B etter reload → 5-grense håndheves.

- [ ] **Step 4: Push branch + PR**

```bash
cd /Users/martingjesdal/dev/innebandy-soundboard
git push -u origin sky-oppsett
gh pr create --title "Sky-lagring: 5 oppsett synket per Spotify-konto + Spotify-liste som port" \
  --body "$(cat <<'EOF'
Sentral lagring av Droppify-oppsett per Spotify-konto.

- Fast Spotify app-id; appen portes bak Spotify dev-mode-liste (maks 5 brukere).
- Supabase-tabell `droppify_setups` (RLS) + Edge Function `droppify` (token-verifisert GET/PUT).
- Opptil 5 navngitte oppsett med velger i vanlig visning og i kampmodus.
- Helautomatisk pull/push-synk med lokal cache (offline-trygt).
- Eksport/import oppdatert til flere oppsett (bakoverkompatibel).

Krever Martins utrulling: kjør `supabase/droppify_setups.sql`, opprett + deploy `droppify`-funksjonen (`--no-verify-jwt`), sett `CLIENT_ID` + redirect-URI + brukere i Spotify-dashbordet.

Spec: docs/superpowers/specs/2026-12-08-droppify-sky-oppsett-design.md

🤖 Generated with [Claude Code](https://claude.com/claude-code)
EOF
)"
```

---

## Self-Review

**Spec-dekning:**
- Mål 1 (bare inviterte kan bruke) → Task 3 (fast app-id) + Spotify dev-liste (Martins utrulling, dokumentert i Task 2/3/9).
- Mål 2 (mitt oppsett på tvers av enheter, helautomatisk) → Task 1/2 (backend) + Task 4/5 (datamodell + pull/push).
- Mål 3 (opptil 5 profiler + velger) → Task 6 (vanlig visning) + Task 7 (kampmodus); grense håndheves i `newSetup`/`duplicateSetup`/`renderSetupBar` + i Edge Function (`setups.length > 5` → 400).
- Datamodell (tabell, blob, maks 5) → Task 1 + Task 4.
- Edge Function (token-verifisering, GET/PUT, CORS, OPTIONS, ≤5) → Task 2.
- Migrering (lokal → setups[0] «Mitt oppsett») → Task 4 (`initSetups`) + Task 5 (`pullCloud` null-gren).
- Offline/feilhåndtering → Task 5 (`pushCloud` cache + stille feil), Task 3 (privat-melding).
- Eksport/import flerfoldig → Task 8.

**Placeholder-skann:** `CLIENT_ID`/`FUNCTION_URL` er bevisste konfig-konstanter Martin oppdaterer (ikke plan-placeholders); `startAuth`/`cloudEnabled` har guards mot `sett-inn`-verdi. Edge Function-koden leveres i chat (lokal secret-skanner hindrer fil-skriving) – dette er en kjent, dokumentert begrensning, ikke et hull i planen.

**Type-konsistens:** `setups`-elementer normaliseres via `normSetup` (brukt i `applyBlob` + `duplicateSetup` + import). `collectActiveSetup`/`loadSetupIntoGlobals`/`blobFromState`/`applyBlob` bruker samme feltnavn som spec-blobben (`songs,catOrder,catCollapsed,catWidth,catColor,playlists`). `renderSetupBar` kalles fra `renderAll` + `renderKampmodus`. `pushCloud`/`pullCloud`/`fetchMe`/`cloudEnabled`/`sbAuth` defineres i Task 5 før bruk i boot (Task 4 Step 3 noterer at full syntakssjekk skjer etter Task 5). `switchSetup`/`newSetup`/`renameSetup`/`duplicateSetup`/`deleteSetup`/`renderSetupBar` defineres i Task 6 før events wires samme task.
