# Droppify – sentral lagring av oppsett (skyprofiler) – design

**Dato:** 2026-12-08
**Eier:** Martin Gjesdal (Sandnes IBK)
**Repo:** `mgjesdal79/innebandy-soundboard` (public, GitHub Pages)
**Backend:** Eksisterende Supabase-prosjekt `vkhktataxypuobrzslbi` (delt med TorGunnar/Honniscoins)

## Problem

Droppify lagrer i dag hele oppsettet (cues, kategorier, farger, spillelister, innstillinger)
kun i `localStorage` på én maskin, med manuell JSON-eksport/-import for å flytte det. Det betyr:
- Oppsettet følger ikke brukeren mellom telefon og laptop automatisk.
- Ingen måte å ha flere oppsett (f.eks. ett per lag) og bytte raskt mellom dem.

## Mål (dette prosjektet)

1. **Kode-vegg:** appen skal ikke kunne brukes uten en kode Martin har delt ut på forhånd. Uten
   gyldig kode får man ikke tilgang til noe.
2. **Mitt oppsett på tvers av enheter:** oppsettet lagres sentralt, knyttet til koden, og synkes
   **helautomatisk** (lagres ved hver endring, hentes ved åpning).
3. **Opptil 5 navngitte oppsett (profiler) per kode**, med en velger for å bytte aktivt oppsett.
4. **Bare Martin kan utstede gyldige koder** (signerte koder laget med et lokalt script).

**Bevisst utsatt (YAGNI nå, men datamodellen forberedes for det):** egen «del»-knapp (deling
fungerer ved å gi bort en kode), oversikt/tilbakekalling av utstedte koder, konfliktvarsling ved
samtidig redigering på to enheter.

## To lag med tilgang (viktig skille, ærlig om grensene)

- **Lag 1 – å åpne/bruke appen:** en **kode-vegg** i klienten krever gyldig kode før noe vises.
  På en offentlig statisk side er dette en «dørmatte»: den stopper tilfeldig bruk, men en teknisk
  person kan lese JS-en og omgå klient-veggen lokalt. Det er en akseptert grense (kan ikke låses
  hardt på en public Pages-side), og koster Martin ingenting – en slik person ville uansett bare
  kjørt sin egen lokale kopi med egne data.
- **Lag 2 – å lese/skrive en sky-bod i Martins Supabase:** DETTE er ekte gated på serveren. Edge
  Function-en avviser alle forespørsler uten en kode signert med Martins hemmelighet. Ingen kan
  opprette, lese eller skrive boder i det delte Supabase-prosjektet uten en kode fra Martin.

## Valgt løsning: signert hemmelig kode + kode-vegg

**Koden ER nøkkelen til boden**, og **koden må være signert av Martin**. Appen er låst bak en
kode-vegg; en gyldig signert kode kreves for å komme inn og for all sky-tilgang.

### Kodeformat
- En kode er `tilfeldig-del` + `signatur`, vist gruppert for lesbarhet, f.eks. `k7m2-q9fp-x3rt`.
- **Normalisert** kode = små bokstaver, kun tegn fra et base32-alfabet (uten lett forvekslbare
  tegn), bindestreker fjernet. Fast lengde: **10 tegn tilfeldig + 6 tegn signatur = 16 tegn**.
- **Signatur:** `sig = base32(HMAC-SHA256(HEMMELIG, tilfeldig-del))[:6]`. `HEMMELIG` er en nøkkel
  bare Martin har (i det lokale scriptet og som env-variabel i Edge Function-en).

### Nøkkel og lagring
- **Bod-nøkkel:** `setup_key = SHA-256(normalisert kode)` (hex) – primærnøkkel i DB. Selve koden
  lagres aldri i databasen.
- **Tilgang = å kjenne en signert kode.** Ulike koder → helt adskilte boder. Samme kode på flere
  enheter → samme bod (kryss-enhet). Deling = gi bort koden.
- Rå kode sendes kun til Martins egen Edge Function over HTTPS (for signatur-/tilgangssjekk) og
  lagres kun lokalt i `localStorage['droppify:code']` – **aldri i repoet**, aldri i databasen.

### Offline-oppførsel (viktig for kampdag i hall)
- Koden verifiseres **online kun første gang på en enhet**. Ved suksess merkes enheten som
  verifisert lokalt (`droppify:verified`).
- Senere åpninger på samme enhet slipper deg **rett inn fra lokal cache**, også uten nett – synk
  skjer i bakgrunnen når nett finnes igjen. Et nettbrudd i hallen låser deg aldri ute av ditt eget
  soundboard.
- En **helt ny enhet** må være online når koden skrives inn første gang (prepp enheten før kamp).

### Hvem lager koder
- **Appen kan IKKE lage koder** (den har ikke `HEMMELIG`). Appen har kun «Skriv inn kode».
- **Martin lager koder** med et lokalt stdlib-Python-script og deler dem ut – inkludert til seg
  selv for sin egen første bod.

Avviste alternativer: brukbar uten kode (valgt bort – Martin vil ikke at appen skal kunne brukes
uten utdelt kode); åpne (usignerte) koder; Spotify-token som lagringsnøkkel; konto-id + passord i
DB; egen-ID-tabell med DB-skrivende script (HMAC trenger bare en delt streng, ingen DB-nøkkel).

## Lokalt kode-script (`tools/lag-kode.py`)

Frittstående Python 3, kun stdlib (`secrets`, `hmac`, `hashlib`, `base64`) – samme stil som
fond-eksporten. Committes i repoet; **hemmeligheten committes ikke**.

- Leser `HEMMELIG` fra miljøvariabel `DROPPIFY_SECRET` (eller en lokal, git-ignorert fil).
- Genererer tilfeldig del (10 base32-tegn via `secrets`), regner ut 6-tegns signatur, skriver ut
  koden gruppert (`k7m2-q9fp-x3rt`) klar til å deles.
- Ingen Supabase-tilgang nødvendig – scriptet trenger kun den delte hemmeligheten.

Engangs hemmelighet lages med f.eks. `python3 -c "import secrets;print(secrets.token_hex(32))"`,
lagres lokalt (git-ignorert) og limes inn som env-variabel i Edge Function-en. `.gitignore` må
dekke hemmelighetsfila.

## Datamodell

### Supabase-tabell `droppify_setups`

| kolonne | type | notat |
|---|---|---|
| `setup_key` | `text` | primærnøkkel – `SHA-256(normalisert kode)` (hex), aldri selve koden |
| `data` | `jsonb` | hele profil-pakken (se under) |
| `updated_at` | `timestamptz` | sist lagret (LWW) |

Én rad per kode (= én «boks» med opptil 5 oppsett). RLS aktivert, **ingen** policy for
`anon`/`authenticated` (låst). Kun Edge Function med service-role-nøkkel leser/skriver.

### `data`-blobben (jsonb)

```json
{
  "version": 1,
  "clientId": "spotify-client-id",
  "cardSize": 55,
  "vol": 100,
  "activeId": "<setup-uuid>",
  "setups": [
    {
      "id": "<uuid>",
      "name": "Elite herrer",
      "songs": [ { "id": "…", "uri": "spotify:track:…", "name": "MÅL", "category": "Stopp i spillet", "startMs": 48000 } ],
      "catOrder": ["Stopp i spillet", "Straffe"],
      "catCollapsed": [],
      "catWidth": { "Straffe": "full" },
      "catColor": { "Straffe": "#e4572e" },
      "playlists": [ { "name": "Oppvarming", "uri": "spotify:playlist:…" } ]
    }
  ]
}
```

- **Boks-nivå** (deles av alle oppsett under samme kode): `clientId`, `cardSize`, `vol`.
- **Per oppsett** (bytter når du velger profil): `songs`, `catOrder`, `catCollapsed`, `catWidth`,
  `catColor`, `playlists`.
- `setups` har **maks 5** elementer (håndheves i klient og i Edge Function).
- `activeId` peker på det aktive oppsettet; følger med på tvers av enheter.

## Edge Function `droppify`

Én funksjon, metodestyrt. CORS tillatt for Pages-origin (`https://mgjesdal79.github.io`) og
`http://localhost:*`. Svarer på `OPTIONS` (preflight). Env: `INVITE_SECRET` (= `HEMMELIG`) og
`SUPABASE_SERVICE_ROLE_KEY` (allerede tilgjengelig).

**Auth (alle kall):** klienten sender den normaliserte koden i headeren `x-droppify-code`.
Funksjonen re-normaliserer, splitter i tilfeldig del + signatur, og **verifiserer signaturen**:
`HMAC-SHA256(INVITE_SECRET, tilfeldig-del)[:6] == signatur`. Ugyldig → `403`, ingenting skjer mot
DB. Gyldig → regn ut `setup_key = SHA-256(kode)` og fortsett.

- **`GET`** (brukes til kode-verifisering + henting) → `SELECT data, updated_at WHERE setup_key =
  <key>`. Returnerer `{ data: <blob|null>, updated_at }`. `null` = gyldig kode, men ingen bod ennå.
- **`PUT`** (body = hele `data`-blobben) → validerer `Array.isArray(setups)` og
  `setups.length <= 5` (ellers `400`); `upsert` på `setup_key`; returnerer `{ ok: true, updated_at }`.

Slik gates alt: en usignert/oppdiktet kode gir `403` på både GET og PUT → kommer verken inn i
appen (veggen slipper ikke) eller til Supabase.

## Klient-integrasjon (`index.html`)

### Kode-vegg
- Ny `localStorage`: `droppify:code` (rå kode), `droppify:verified` (enhet verifisert én gang).
- **Ved oppstart:**
  - Har enheten verifisert kode (`droppify:code` + `droppify:verified`) → **inn med én gang** fra
    lokal cache (`sb_cloud`); `pullCloud()` i bakgrunnen hvis nett.
  - Ellers → vis **kode-vegg** (fullskjerm): ett felt «Skriv inn kode» (den du fikk fra Martin).
    Ved innsending kalles Edge Function (`GET`): `403` → «Ugyldig kode», bli på veggen. `200` →
    lagre `droppify:code` + `droppify:verified`, last returnert data (eller migrer lokalt hvis
    `null`), gå inn i appen.
- Ingen «lag kode»-knapp i appen. Klienten genererer ikke koder og regner ikke signatur.
- «Bytt / fjern kode» i innstillinger → tømmer koden + verifisert-flagget → tilbake til veggen.

### Tilstand
- Nye globaler: `cloudCode` (rå kode), `setups` (array), `activeSetupId`, `cloudUpdatedAt`.
- Eksisterende globaler (`songs`, `catOrder`, `catCollapsed`, `catWidth`, `catColor`,
  `playlists`) er **arbeidskopien av det aktive oppsettet**. Ved bytte: skriv gjeldende globaler
  tilbake i aktivt `setups`-element, last målets verdier, `renderAll()`.
- `localStorage`-nøkkel `sb_cloud` cacher hele blobben (offline-drift + rask oppstart).

### Flyt
- **Etter vellykket vegg-innslag:** `pullCloud()` kjørt. Har skyen data → bruk den. Har skyen
  `null` (førstegang for koden) → migrer dagens lokale oppsett til `setups[0]` («Mitt oppsett»),
  `pushCloud()`.
- **`pushCloud()` (debouncet ~800 ms):** kalles etter hver endring som i dag skriver til
  `localStorage` (ny/endret/slettet cue, kategori-/farge-/bredde-/rekkefølge-endring,
  spilleliste-endring, kortstørrelse, volum, bytte av aktivt oppsett). Sender hele blobben via
  `PUT`. LWW: siste lagring vinner.
- **Offline (verifisert enhet):** appen kjører fullt mot `sb_cloud`/`localStorage`; `pushCloud`
  køer/forsøkes når nett er tilbake (enkel «siste-skriv-vinner»-resync ved neste endring/åpning).
- JSON-eksport/-import beholdes som backup, oppdatert til flere oppsett.

### Profil-UI
- **Vanlig visning:** kompakt rad øverst (ved `.songhead`): `Oppsett: [nedtrekk ▾]` +
  **＋ Nytt**, **✎ Gi nytt navn**, **⧉ Dupliser**, **🗑 Slett**. «＋ Nytt» deaktivert (med
  forklaring) ved 5.
- **Kampmodus:** topplinja viser aktivt oppsettnavn; trykk på navnet åpner samme nedtrekk.
- Sletting av siste gjenværende oppsett ikke tillatt (minst ett må finnes).

### Migrering
Førstegangsbruk med en kode (sky = `null`): dagens `localStorage`-oppsett pakkes til `setups[0]`
(«Mitt oppsett») og blir aktivt, så `pushCloud()`. Ingen data går tapt. Martins eksisterende
lokale oppsett migreres slik ved første vegg-innslag på nåværende enhet.

## Brukerens engangsjobb (Martin)

Claude skriver all kode (klient + Edge Function + SQL + `tools/lag-kode.py`) og håndterer
GitHub-flyten. Utrullingen i Supabase må Martin kjøre selv (Claude har ikke tilgang til
dashbordet/CLI-en):
1. Lag en hemmelig nøkkel (`python3 -c "import secrets;print(secrets.token_hex(32))"`), lagre
   lokalt (git-ignorert) og lim inn som env `INVITE_SECRET` i Edge Function-en.
2. Kjør tabell-SQL (`droppify_setups` + RLS) i Supabase SQL-editor.
3. Deploy Edge Function `droppify`.
4. Legg funksjon-URL-en inn som konstant i `index.html`.
5. Kjør `DROPPIFY_SECRET=… python3 tools/lag-kode.py` → lag din egen kode, skriv den inn i appen
   (må være online første gang på hver enhet).

## Feilhåndtering

- **403 (ugyldig/usignert kode):** på veggen → «Ugyldig kode», ikke slipp inn, ikke lagre koden.
- **Nett nede ved FØRSTE kodeinntasting (ny enhet):** kan ikke verifisere → vis «Får ikke
  kontakt – koble til nett for å låse opp denne enheten første gang». (Verifiserte enheter rammes
  ikke – de går rett inn.)
- **Sky utilgjengelig etter innslag:** diskré status («Kunne ikke synke – bruker lokalt oppsett»),
  fortsett lokalt. Ikke blokker avspilling/redigering.
- **Maks 5 overskredet:** «＋ Nytt» deaktivert i UI; funksjonen avviser `>5` som 400 (vern).
- **Samtidig redigering på to enheter:** LWW (siste lagring vinner).

## Sikkerhet / personvern

- Databasen er låst (RLS, ingen anon-policy); kun Edge Function med service-role rører den.
- **All sky-tilgang (GET/PUT) krever en kode signert med `INVITE_SECRET`** som bare Martin har →
  ingen kan lese/opprette/skrive boder i det delte Supabase-prosjektet uten en kode fra Martin.
- Klient-kode-veggen stopper tilfeldig bruk; den er en dørmatte (JS lesbar), men serveren er den
  ekte låsen for alt som rører Supabase.
- Koden lagres kun lokalt, **aldri** i repoet (public). Kun hashen (`setup_key`) lagres i DB.
- `INVITE_SECRET` finnes kun i funksjonens env + Martins lokale script/fil (git-ignorert).
- Lagret data er lite følsom (låtnavn, Spotify-URI-er, startpunkt, Client ID – ikke hemmelig i
  PKCE). Ingen Spotify-tokens lagres i databasen.

## Bevisst utelatt (YAGNI)

- Egen «del»-knapp i UI (deling fungerer ved å gi bort en kode).
- Oversikt/tilbakekalling av utstedte koder (kan legges til med en kode-tabell senere).
- Egen kode per enkelt-oppsett (valgt bort: én kode dekker alle 5).
- Versjonshistorikk / angre; sanntidssynk mellom to åpne enheter; mer enn 5 oppsett.
