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

1. **Mitt oppsett på tvers av enheter:** oppsettet lagres sentralt, knyttet til en **hemmelig
   kode**, og synkes **helautomatisk** (lagres ved hver endring, hentes ved tilkobling/åpning).
2. **Opptil 5 navngitte oppsett (profiler) per kode**, med en velger for å bytte aktivt oppsett.
3. **Bare Martin kan utstede gyldige koder** (signerte koder laget med et lokalt script), slik at
   en tilfeldig person med den offentlige URL-en ikke kan opprette boder i Martins Supabase.

**Bevisst utsatt (YAGNI nå, men datamodellen forberedes for det):** egen «del»-knapp (deling
fungerer allerede ved å gi bort en kode), administrasjon/oversikt over utstedte koder,
tilbakekalling av koder, konfliktvarsling ved samtidig redigering på to enheter.

## To lag med tilgang (viktig skille)

- **Lag 1 – å åpne/bruke appen lokalt:** appen ligger på offentlig GitHub Pages. Hvem som helst
  med URL-en kan åpne den og bygge cues lokalt med sin egen Spotify. Dette kan ikke låses hardt
  på en statisk, offentlig side (all JS er lesbar), og koster ingenting (deres egen Spotify, deres
  egen localStorage). Vi prøver ikke å låse dette.
- **Lag 2 – å opprette/skrive en sky-bod i Martins Supabase:** DETTE gates skikkelig på serveren.
  Det er det eneste som er verdt å beskytte (unngå fremmede rader i det delte Supabase-prosjektet).

## Valgt løsning: signert hemmelig kode

**Koden ER nøkkelen til boden**, og **koden må være signert av Martin** for å kunne opprette en
bod. Modellen er TorGunnar-aktig (koden utleder boden), men med en HMAC-signatur som bare Martin
kan lage.

### Kodeformat
- En kode er `tilfeldig-del` + `signatur`, vist gruppert for lesbarhet, f.eks. `k7m2-q9fp-x3rt`.
- **Normalisert** kode = små bokstaver, kun tegn fra et base32-alfabet (uten lett forvekslbare
  tegn), bindestreker fjernet. Fast lengde: **10 tegn tilfeldig + 6 tegn signatur = 16 tegn**.
- **Signatur:** `sig = base32(HMAC-SHA256(HEMMELIG, tilfeldig-del))[:6]`. `HEMMELIG` er en nøkkel
  bare Martin har (i det lokale scriptet og som env-variabel i Edge Function-en).

### Nøkkel og lagring
- **Bod-nøkkel:** `setup_key = SHA-256(normalisert kode)` (hex). Dette er primærnøkkelen i DB –
  selve koden lagres aldri i databasen.
- **Tilgang = å kjenne koden.** Ulike koder → helt adskilte boder. Samme kode på flere enheter →
  samme bod (det er slik kryss-enhet fungerer). Deling = gi bort koden.
- Rå kode sendes kun til Martins egen Edge Function over HTTPS (for signaturverifisering ved
  opprettelse) og lagres kun lokalt i `localStorage['droppify:code']` – **aldri i repoet**, aldri
  i databasen.

### Hvem lager koder
- **Appen kan IKKE lage koder** (den har ikke `HEMMELIG`). Appen har kun «Skriv inn kode».
- **Martin lager koder** med et lokalt stdlib-Python-script (se under) og deler dem ut – inkludert
  til seg selv for sin egen første bod.

Avviste alternativer: åpne (usignerte) koder (hvem som helst kunne opprette boder i det delte
Supabase-prosjektet); Spotify-token som lagringsnøkkel (bundet til én Spotify-konto, vanskeligere
deling); konto-id + passord i DB (passord-hashing uten gevinst over signert kode); egen-ID-tabell
med DB-skrivende script (krever Supabase-nøkkel lokalt – HMAC trenger bare en delt streng).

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
- **Per oppsett** (det som bytter når du velger profil): `songs`, `catOrder`, `catCollapsed`,
  `catWidth`, `catColor`, `playlists`.
- `setups` har **maks 5** elementer (håndheves i klient og i Edge Function).
- `activeId` peker på det aktive oppsettet; følger med på tvers av enheter.

## Edge Function `droppify`

Én funksjon, metodestyrt. CORS tillatt for Pages-origin (`https://mgjesdal79.github.io`) og
`http://localhost:*` for lokal testing. Svarer på `OPTIONS` (preflight). Env: `INVITE_SECRET`
(= `HEMMELIG`) og `SUPABASE_SERVICE_ROLE_KEY` (allerede tilgjengelig).

**Auth/flyt:** klienten sender den normaliserte koden i headeren `x-droppify-code`. Funksjonen
re-normaliserer defensivt, regner ut `setup_key = SHA-256(kode)`, og signaturen fra kodens
tilfeldige del.

- **`GET`** → `SELECT data, updated_at WHERE setup_key = <key>`. Returnerer
  `{ data: <blob|null>, updated_at }`. `null` = ingen bod for denne koden ennå. (Ingen
  signaturkrav – en ukjent kode gir bare `null`, ingen lekkasje.)
- **`PUT`** (body = hele `data`-blobben) → validerer `Array.isArray(setups)` og
  `setups.length <= 5` (ellers `400`). Deretter:
  - Finnes boden allerede (`setup_key` i tabellen)? → vanlig `upsert` (lagring). Ingen
    signaturkrav (boden ble lovlig opprettet en gang).
  - Finnes den IKKE (opprettelse)? → **verifiser signaturen**: `HMAC-SHA256(INVITE_SECRET,
    tilfeldig-del)[:6] == signatur-del`. Ugyldig → `403` (og ingenting skrives). Gyldig → `insert`.
  - Suksess → `{ ok: true, updated_at }`.

Dette gater nøyaktig Lag 2: en usignert/oppdiktet kode gir en ny `setup_key` → havner i
opprettelses-grenen → signatursjekk feiler → `403`. En gyldig signert kode kan opprette én bod;
samme kode på flere enheter treffer en eksisterende bod og slipper rett inn.

## Klient-integrasjon (`index.html`)

### Hemmelig kode
- Ny `localStorage`-nøkkel `droppify:code` (rå kode, kun lokalt). Skal **aldri** inn i repoet.
- Hjelpefunksjoner: `normCode(s)` (små bokstaver + kun base32-alfabetet, 16 tegn). Klienten
  genererer **ikke** koder og regner **ikke** signatur (den har ikke hemmeligheten).
- **Sky-sync er opt-in:** uten kode fungerer appen 100 % lokalt som i dag. Med gyldig kode slås
  helautomatisk sync på.

### Tilstand
- Nye globaler: `cloudCode` (rå kode, eller `null`), `setups` (array), `activeSetupId`,
  `cloudUpdatedAt`.
- De eksisterende globalene (`songs`, `catOrder`, `catCollapsed`, `catWidth`, `catColor`,
  `playlists`) er **arbeidskopien av det aktive oppsettet**. Ved bytte: skriv gjeldende globaler
  tilbake i aktivt `setups`-element, last inn målets verdier i globalene, `renderAll()`.
- Ny `localStorage`-nøkkel `sb_cloud` cacher hele blobben (offline-fallback + rask oppstart).

### Flyt
- **Ved sett kode / åpning med lagret kode:** `pullCloud()` med `x-droppify-code`.
- **`pullCloud()`:** `GET` mot Edge Function. Har skyen data → erstatt lokal blobb, last aktivt
  oppsett, render. Har skyen `null` (førstegang for koden) → migrer dagens lokale oppsett til
  `setups[0]` («Mitt oppsett»), `pushCloud()` (som nå oppretter boden – krever gyldig signatur).
  Får `pushCloud()` `403` → vis «Ugyldig kode», behold lokalt, ikke lagre koden.
- **`pushCloud()` (debouncet ~800 ms):** kalles etter hver endring som i dag skriver til
  `localStorage` (ny/endret/slettet cue, kategori-endringer, farge, bredde, rekkefølge,
  spilleliste-endring, kortstørrelse, volum, bytte av aktivt oppsett). Sender hele blobben via
  `PUT`. LWW: siste lagring vinner. No-op uten `cloudCode`.
- **Uten nett / ingen kode:** alt fungerer mot `localStorage` som i dag. JSON-eksport/-import
  beholdes som backup, oppdatert til flere oppsett: eksport skriver hele blobben; import godtar
  både nytt format og dagens flate ettoppsett-fil (sistnevnte legges inn som ett nytt oppsett).

### Kode-UI
- **Vanlig visning:** en diskré «Sky-sync»-rad. Uten kode: «Slå på sky-sync» → dialog med ett
  felt: *Skriv inn kode* (den du fikk fra Martins script). Ingen «lag kode»-knapp i appen. Med
  kode: status («Synker ✓») + «Bytt / fjern kode». Ugyldig kode → tydelig feilmelding.
- Ikke en hard låseskjerm foran hele appen – lokal bruk uten kode skal fortsatt virke.

### Profil-UI
- **Vanlig visning:** kompakt rad øverst (ved `.songhead`): `Oppsett: [nedtrekk ▾]` +
  knappene **＋ Nytt**, **✎ Gi nytt navn**, **⧉ Dupliser**, **🗑 Slett**. «＋ Nytt» er deaktivert
  (med forklaring) når det allerede finnes 5.
- **Kampmodus:** topplinja viser aktivt oppsettnavn; trykk på navnet åpner samme nedtrekk for
  rask bytting før kampstart.
- Sletting av det siste gjenværende oppsettet er ikke tillatt (minst ett må finnes).

### Migrering
Førstegangsbruk med en ny kode (sky = `null`): dagens `localStorage`-oppsett pakkes til
`setups[0]` med navn «Mitt oppsett» og blir aktivt. Ingen data går tapt. Brukere som aldri
setter en kode ser ingen endring.

## Brukerens engangsjobb (Martin)

Claude skriver all kode (klient + Edge Function + SQL + `tools/lag-kode.py`) og håndterer
GitHub-flyten. Selve utrullingen i Supabase må Martin kjøre (Claude har ikke tilgang til
Supabase-dashbordet/CLI-en):
1. Lag en hemmelig nøkkel (`python3 -c "import secrets;print(secrets.token_hex(32))"`), lagre
   lokalt (git-ignorert) og lim inn som env `INVITE_SECRET` i Edge Function-en.
2. Kjør tabell-SQL (opprett `droppify_setups` + RLS) i Supabase SQL-editor.
3. Deploy Edge Function `droppify` (dashboard eller `supabase functions deploy droppify`).
4. Legg funksjon-URL-en inn som konstant i `index.html`.
5. Kjør `DROPPIFY_SECRET=… python3 tools/lag-kode.py` for å lage sin egen kode, skriv den inn i
   appen (lagres lokalt, aldri i repoet).

## Feilhåndtering

- **Sky utilgjengelig / funksjon feiler:** vis diskré status («Kunne ikke synke – bruker lokalt
  oppsett»), fortsett mot `localStorage`. Ikke blokker avspilling eller redigering.
- **403 (ugyldig/usignert kode ved opprettelse):** vis «Ugyldig kode», ikke lagre koden, behold
  lokalt oppsett.
- **Maks 5 overskredet:** «＋ Nytt» deaktivert i UI; funksjonen avviser også `>5` som 400 (vern).
- **Samtidig redigering på to enheter:** LWW (siste lagring vinner). Akseptert for énbruker nå.

## Sikkerhet / personvern

- Databasen er låst (RLS, ingen anon-policy); kun Edge Function med service-role rører den.
- **Opprettelse av boder krever en kode signert med `INVITE_SECRET`** som bare Martin har →
  fremmede kan ikke lage rader i det delte Supabase-prosjektet.
- Tilgang til en bod = å kjenne koden. Koden lagres kun lokalt og **aldri** i repoet (public).
  Kun hashen (`setup_key`) lagres i DB; rå kode lagres aldri der.
- `INVITE_SECRET` finnes kun i Edge Function-ens env + Martins lokale script/fil, aldri i repoet
  (dekkes av `.gitignore`).
- Lagret data er lite følsom (låtnavn, Spotify-URI-er, startpunkt, Client ID – sistnevnte er ikke
  hemmelig i PKCE). Ingen Spotify-tokens lagres i databasen.

## Bevisst utelatt (YAGNI)

- Egen «del»-knapp i UI (deling fungerer ved å gi bort en kode).
- Oversikt/tilbakekalling av utstedte koder (kan legges til med en kode-tabell senere).
- Egen kode per enkelt-oppsett (valgt bort: én kode dekker alle 5).
- Versjonshistorikk / angre; sanntidssynk mellom to åpne enheter; mer enn 5 oppsett.
