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

1. **Mitt oppsett på tvers av enheter:** oppsettet lagres sentralt, knyttet til brukerens
   Spotify-konto-id, og synkes **helautomatisk** (lagres ved hver endring, hentes ved
   tilkobling/åpning).
2. **Opptil 5 navngitte oppsett (profiler) per konto**, med en velger for å bytte aktivt oppsett.

**Bevisst utsatt (YAGNI nå, men datamodellen forberedes for det):** deling av oppsett med andre
kontoer, administrasjon av flere brukere, konfliktvarsling ved samtidig redigering på to enheter.

## Valgt løsning

**Supabase-tabell + Edge Function som verifiserer Spotify-tokenet.** Klienten sender sitt
Spotify-access-token til funksjonen; funksjonen spør Spotify «hvem er dette?» (`GET /v1/me`),
og leser/skriver kun raden til den verifiserte konto-id-en. Databasen er lukket (RLS på, ingen
anon-tilgang) – kun Edge Function-en (service role) rører den. Dette hindrer at noen kan skrive
til et annet oppsett enn sitt eget, og gir et rent utvidelsespunkt for deling senere.

Avviste alternativer: anon-skriv rett på konto-id (uten verifisering → hvem som helst kunne
overskrive andres oppsett når deling kommer); egen ny backend (mer oppsett, ingen gevinst).

## Datamodell

### Supabase-tabell `droppify_setups`

| kolonne | type | notat |
|---|---|---|
| `spotify_user_id` | `text` | primærnøkkel – verifisert Spotify-konto-id |
| `data` | `jsonb` | hele profil-pakken (se under) |
| `updated_at` | `timestamptz` | sist lagret (LWW) |

Én rad per konto. RLS aktivert, **ingen** policy for `anon`/`authenticated` (låst). Kun Edge
Function med service-role-nøkkel leser/skriver.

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

- **Konto-nivå** (deles av alle oppsett): `clientId`, `cardSize`, `vol`. (Samme Spotify-app og
  samme skjerm-/volumpreferanser uansett oppsett.)
- **Per oppsett** (det som bytter når du velger profil): `songs`, `catOrder`, `catCollapsed`,
  `catWidth`, `catColor`, `playlists`.
- `setups` har **maks 5** elementer (håndheves i klient og i Edge Function).
- `activeId` peker på det aktive oppsettet; følger med på tvers av enheter.

## Edge Function `droppify`

Én funksjon, metodestyrt. CORS tillatt for Pages-origin (`https://mgjesdal79.github.io`) og
`http://localhost:*` for lokal testing. Svarer på `OPTIONS` (preflight).

**Auth (alle kall):** leser `Authorization: Bearer <spotify_access_token>` fra klienten, kaller
`GET https://api.spotify.com/v1/me`. Feiler det (401/ugyldig) → funksjonen svarer `401` og gjør
ingenting mot databasen. Ellers brukes `me.id` som `spotify_user_id`.

- **`GET`** → `SELECT data, updated_at FROM droppify_setups WHERE spotify_user_id = <id>`.
  Returnerer `{ data: <blob|null>, updated_at }`. `null` = ingen sky-data ennå.
- **`PUT`** (body = hele `data`-blobben) → validerer: `Array.isArray(setups)` og
  `setups.length <= 5`; ellers `400`. `upsert` på `spotify_user_id` med ny `data` og
  `updated_at = now()`. Returnerer `{ ok: true, updated_at }`.

Funksjonen bruker `SUPABASE_SERVICE_ROLE_KEY` (allerede tilgjengelig som env i Edge Functions).
Ingen hemmeligheter i klienten/repoet utover det offentlige: klienten sender bare sitt eget
Spotify-token (som den allerede har) til funksjonens URL.

## Klient-integrasjon (`index.html`)

### Tilstand
- Nye globaler: `spotifyUserId` (fra `GET /me` etter innlogging), `setups` (array),
  `activeSetupId`, `cloudUpdatedAt`.
- De eksisterende globalene (`songs`, `catOrder`, `catCollapsed`, `catWidth`, `catColor`,
  `playlists`) er **arbeidskopien av det aktive oppsettet**. Ved bytte: skriv gjeldende globaler
  tilbake i aktivt `setups`-element, last inn målets verdier i globalene, `renderAll()`.
- Ny `localStorage`-nøkkel `sb_cloud` cacher hele blobben (offline-fallback + rask oppstart).

### Flyt
- **Ved tilkobling:** etter `exchangeCode`/token, kall `GET /me` → lagre `spotifyUserId`, så
  `pullCloud()`.
- **`pullCloud()`:** `GET` mot Edge Function. Har skyen data → erstatt lokal blobb, last aktivt
  oppsett, render. Har skyen `null` (førstegang) → migrer dagens lokale oppsett til
  `setups[0]` («Mitt oppsett»), `pushCloud()`.
- **`pushCloud()` (debouncet ~800 ms):** kalles etter hver endring som i dag skriver til
  `localStorage` (ny/endret/slettet cue, kategori-endringer, farge, bredde, rekkefølge,
  spilleliste-endring, kortstørrelse, volum, bytte av aktivt oppsett). Sender hele blobben via
  `PUT`. LWW: siste lagring vinner.
- **Uten nett / ikke tilkoblet:** alt fungerer mot `localStorage` som i dag; `pushCloud` er
  no-op uten `spotifyUserId`. JSON-eksport/-import beholdes som backup, men oppdateres til å
  håndtere flere oppsett: eksport skriver hele blobben (alle oppsettene + aktivt valg), og import
  godtar både det nye formatet og dagens flate ettoppsett-fil (sistnevnte legges inn som ett nytt
  oppsett).

### Profil-UI
- **Vanlig visning:** kompakt rad øverst (ved `.songhead`): `Oppsett: [nedtrekk ▾]` +
  knappene **＋ Nytt**, **✎ Gi nytt navn**, **⧉ Dupliser**, **🗑 Slett**. «＋ Nytt» er deaktivert
  (med forklaring) når det allerede finnes 5.
- **Kampmodus:** topplinja viser aktivt oppsettnavn; trykk på navnet åpner samme nedtrekk for
  rask bytting før kampstart.
- Sletting av det siste gjenværende oppsettet er ikke tillatt (minst ett må finnes).

### Migrering
Førstegangsbruk (sky = `null`): dagens `localStorage`-oppsett pakkes til `setups[0]` med navn
«Mitt oppsett» og blir aktivt. Ingen data går tapt. Brukere uten sky-tilkobling ser ingen endring.

## Brukerens engangsjobb (Martin)

Claude skriver all kode (klient + Edge Function + SQL) og håndterer GitHub-flyten. Selve
utrullingen i Supabase må Martin kjøre (Claude har ikke tilgang til Supabase-dashbordet/CLI-en):
1. Kjør tabell-SQL (opprett `droppify_setups` + RLS) i Supabase SQL-editor.
2. Deploy Edge Function `droppify` (via dashboard eller `supabase functions deploy droppify`).
3. Verifiser funksjon-URL og legg den inn som konstant i `index.html` (eller les fra config).

## Feilhåndtering

- **Sky utilgjengelig / funksjon feiler:** vis diskré status («Kunne ikke synke – bruker lokalt
  oppsett»), fortsett mot `localStorage`. Ikke blokker avspilling eller redigering.
- **401 fra funksjon (token utløpt):** klienten fornyer Spotify-token (eksisterende auto-refresh)
  og prøver én gang til; ellers lokal fallback.
- **Maks 5 overskredet:** «＋ Nytt» deaktivert i UI; funksjonen avviser også `>5` som 400 (vern).
- **Samtidig redigering på to enheter:** LWW (siste lagring vinner). Akseptert for énbruker nå;
  konfliktvarsling er utsatt.

## Sikkerhet / personvern

- Databasen er låst (RLS, ingen anon-policy); kun Edge Function med service-role rører den.
- Funksjonen stoler aldri på en konto-id fra klienten – den utledes alltid fra et gyldig
  Spotify-token via `GET /me`. Umulig å skrive til andres oppsett.
- Lagret data er lite følsom (låtnavn, Spotify-URI-er, startpunkt, Client ID – sistnevnte er ikke
  hemmelig i PKCE). Ingen Spotify-tokens lagres i databasen.

## Bevisst utelatt (YAGNI)

- Deling av oppsett mellom kontoer (men `spotify_user_id`-nøkkelen + egen blob per konto gjør det
  enkelt å legge til en delings-/kopierings-funksjon senere).
- Versjonshistorikk / angre.
- Sanntidssynk mellom to åpne enheter samtidig.
- Mer enn 5 oppsett.
