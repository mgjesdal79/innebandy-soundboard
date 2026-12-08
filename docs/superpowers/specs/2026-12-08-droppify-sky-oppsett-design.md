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
   kode** brukeren selv velger, og synkes **helautomatisk** (lagres ved hver endring, hentes ved
   tilkobling/åpning).
2. **Opptil 5 navngitte oppsett (profiler) per kode**, med en velger for å bytte aktivt oppsett.

**Bevisst utsatt (YAGNI nå, men datamodellen forberedes for det):** deling av oppsett med andre
(faller naturlig ut av kode-modellen – gi bort koden = del boksen), administrasjon av flere
brukere, konfliktvarsling ved samtidig redigering på to enheter.

## Valgt løsning: hemmelig kode à la TorGunnar

**Koden ER nøkkelen.** Brukeren lager én hemmelig kode. Koden utleder hvilken lagringsrad som
er «din», og bare den som kjenner koden får tak i det oppsettet. Dette er samme modell som
TorGunnar (`rom = 'tgc-' + kode`), men her hashes koden til en ugjennomtrengelig nøkkel.

- **Normalisering:** koden gjøres om til små bokstaver, kun `a-z0-9` beholdes (bindestrek,
  mellomrom og store/små bokstaver spiller ingen rolle, akkurat som TorGunnar).
- **Nøkkel:** `setup_key = SHA-256(normalisert kode)` (hex). Hashen regnes ut **på klienten** med
  Web Crypto (`crypto.subtle.digest`) og er det eneste som sendes til skyen – **rå kode forlater
  aldri enheten** (lagres kun i `localStorage`).
- **Tilgang = å kjenne koden.** Ulike personer har ulike koder → helt adskilte bokser. Deling
  senere = gi bort koden din (da deler dere samme boks med alle 5 oppsett).
- **Ingen Spotify-konto-binding:** Spotify-innloggingen brukes fortsatt til avspilling, men
  **ikke** som lagringsnøkkel. Du kan bytte Spotify-konto og beholde oppsettet så lenge du kan
  koden.

For å unngå gjettbare bokser **foreslår appen en sterk tilfeldig kode** (f.eks. `k7m2-q9fp-x3rt`)
ved «Lag ny kode», og krever minst 8 normaliserte tegn ved manuell inntasting.

Avviste alternativer: Spotify-token-verifisering (mer robust teknisk, men bundet til én
Spotify-konto, vanskeligere deling, mindre forståelig for eier); konto-id + eget passord (to
ting å huske + passord-hashing i DB uten reell gevinst over kode-modellen); egen ny backend.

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

- **Boks-nivå** (deles av alle oppsett under samme kode): `clientId`, `cardSize`, `vol`. (Samme
  Spotify-app og samme skjerm-/volumpreferanser uansett oppsett.)
- **Per oppsett** (det som bytter når du velger profil): `songs`, `catOrder`, `catCollapsed`,
  `catWidth`, `catColor`, `playlists`.
- `setups` har **maks 5** elementer (håndheves i klient og i Edge Function).
- `activeId` peker på det aktive oppsettet; følger med på tvers av enheter.

## Edge Function `droppify`

Én funksjon, metodestyrt. CORS tillatt for Pages-origin (`https://mgjesdal79.github.io`) og
`http://localhost:*` for lokal testing. Svarer på `OPTIONS` (preflight).

**Auth (alle kall):** leser nøkkelen fra headeren `x-droppify-key: <sha256-hex>`. Validerer at
den er et plausibelt hex-format (64 hex-tegn); ellers `400`. Det finnes ingen annen verifisering
– å kjenne koden (og dermed kunne regne ut nøkkelen) **er** tilgangen. Dette er bevisst (samme
tillitsmodell som TorGunnar; dataene er lite følsomme).

- **`GET`** → `SELECT data, updated_at FROM droppify_setups WHERE setup_key = <key>`.
  Returnerer `{ data: <blob|null>, updated_at }`. `null` = ingen sky-data ennå for denne koden.
- **`PUT`** (body = hele `data`-blobben) → validerer: `Array.isArray(setups)` og
  `setups.length <= 5`; ellers `400`. `upsert` på `setup_key` med ny `data` og
  `updated_at = now()`. Returnerer `{ ok: true, updated_at }`.

Funksjonen bruker `SUPABASE_SERVICE_ROLE_KEY` (allerede tilgjengelig som env i Edge Functions).
Ingen hemmeligheter i klienten/repoet: klienten sender bare den hash-utledede nøkkelen.

## Klient-integrasjon (`index.html`)

### Hemmelig kode (lås/oppsett)
- Ny `localStorage`-nøkkel `droppify:code` (rå kode, kun lokalt). Koden skal **aldri** inn i
  repoet.
- Hjelpefunksjoner: `normCode(s)` (små bokstaver + kun `a-z0-9`), `codeKey(code)` →
  `SHA-256`-hex via `crypto.subtle.digest`, `suggestCode()` (sterk tilfeldig `xxxx-xxxx-xxxx`).
- **Sky-sync er opt-in:** uten kode fungerer appen 100 % lokalt som i dag. Med kode slås
  helautomatisk sync på.

### Tilstand
- Nye globaler: `cloudKey` (hash av gjeldende kode, eller `null`), `setups` (array),
  `activeSetupId`, `cloudUpdatedAt`.
- De eksisterende globalene (`songs`, `catOrder`, `catCollapsed`, `catWidth`, `catColor`,
  `playlists`) er **arbeidskopien av det aktive oppsettet**. Ved bytte: skriv gjeldende globaler
  tilbake i aktivt `setups`-element, last inn målets verdier i globalene, `renderAll()`.
- Ny `localStorage`-nøkkel `sb_cloud` cacher hele blobben (offline-fallback + rask oppstart).

### Flyt
- **Ved sett kode / åpning med lagret kode:** regn ut `cloudKey = codeKey(code)`, så `pullCloud()`.
- **`pullCloud()`:** `GET` mot Edge Function med `x-droppify-key`. Har skyen data → erstatt lokal
  blobb, last aktivt oppsett, render. Har skyen `null` (førstegang for koden) → migrer dagens
  lokale oppsett til `setups[0]` («Mitt oppsett»), `pushCloud()`.
- **`pushCloud()` (debouncet ~800 ms):** kalles etter hver endring som i dag skriver til
  `localStorage` (ny/endret/slettet cue, kategori-endringer, farge, bredde, rekkefølge,
  spilleliste-endring, kortstørrelse, volum, bytte av aktivt oppsett). Sender hele blobben via
  `PUT`. LWW: siste lagring vinner. No-op uten `cloudKey`.
- **Uten nett / ingen kode:** alt fungerer mot `localStorage` som i dag. JSON-eksport/-import
  beholdes som backup, men oppdateres til flere oppsett: eksport skriver hele blobben (alle
  oppsettene + aktivt valg), import godtar både det nye formatet og dagens flate ettoppsett-fil
  (sistnevnte legges inn som ett nytt oppsett).

### Kode-UI
- **Vanlig visning:** en diskré «Sky-sync»-rad/knapp. Uten kode: «Slå på sky-sync» → liten
  dialog med to valg: *Lag ny kode* (viser en sterk foreslått kode + «husk å lagre den» +
  Kopier) eller *Jeg har en kode* (inntastingsfelt). Med kode: viser status («Synker ✓») +
  «Bytt / fjern kode».
- Ikke en hard låseskjerm foran hele appen (til forskjell fra TorGunnar) – Droppifys data er
  ikke sensitiv, og lokal bruk uten kode skal fortsatt virke.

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

Claude skriver all kode (klient + Edge Function + SQL) og håndterer GitHub-flyten. Selve
utrullingen i Supabase må Martin kjøre (Claude har ikke tilgang til Supabase-dashbordet/CLI-en):
1. Kjør tabell-SQL (opprett `droppify_setups` + RLS) i Supabase SQL-editor.
2. Deploy Edge Function `droppify` (via dashboard eller `supabase functions deploy droppify`).
3. Verifiser funksjon-URL og legg den inn som konstant i `index.html`.
4. Velg/lag en hemmelig kode i appen (lagres lokalt, aldri i repoet).

## Feilhåndtering

- **Sky utilgjengelig / funksjon feiler:** vis diskré status («Kunne ikke synke – bruker lokalt
  oppsett»), fortsett mot `localStorage`. Ikke blokker avspilling eller redigering.
- **Maks 5 overskredet:** «＋ Nytt» deaktivert i UI; funksjonen avviser også `>5` som 400 (vern).
- **Samtidig redigering på to enheter:** LWW (siste lagring vinner). Akseptert for énbruker nå;
  konfliktvarsling er utsatt.
- **Feil kode:** en annen kode gir bare en annen (tom) boks – ingen feilmelding, ingen lekkasje.
  Fersk/feil kode arver ingenting fra en tidligere kode.

## Sikkerhet / personvern

- Databasen er låst (RLS, ingen anon-policy); kun Edge Function med service-role rører den.
- Tilgang = å kjenne koden. Koden lagres kun lokalt (`localStorage['droppify:code']`) og
  **aldri** i repoet (public). Kun hashen (`setup_key`) sendes/lagres – rå kode er aldri i DB
  eller i nettverkstrafikk.
- Sterk foreslått kode + min. lengde gjør boksen praktisk ugjettbar.
- Lagret data er lite følsom (låtnavn, Spotify-URI-er, startpunkt, Client ID – sistnevnte er ikke
  hemmelig i PKCE). Ingen Spotify-tokens lagres i databasen.

## Bevisst utelatt (YAGNI)

- Egen delings-/kopieringsfunksjon i UI (deling fungerer allerede ved å gi bort koden; en
  «del»-knapp kan komme senere).
- Egen kode per enkelt-oppsett (valgt bort: én kode dekker alle 5, enklere å huske).
- Versjonshistorikk / angre.
- Sanntidssynk mellom to åpne enheter samtidig.
- Mer enn 5 oppsett.
