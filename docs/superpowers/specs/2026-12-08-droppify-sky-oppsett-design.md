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

I tillegg: appen ligger på en offentlig URL, og Martin vil at **bare folk han har invitert skal
kunne bruke verktøyet i det hele tatt** – ikke bare beskytte dataene.

## Mål (dette prosjektet)

1. **Bare inviterte kan bruke appen:** en fremmed som finner URL-en skal ikke få brukt verktøyet.
2. **Mitt oppsett på tvers av enheter:** oppsettet lagres sentralt, knyttet til brukerens
   Spotify-konto-id, og synkes **helautomatisk** (lagres ved hver endring, hentes ved åpning).
3. **Opptil 5 navngitte oppsett (profiler) per konto**, med en velger for å bytte aktivt oppsett.

**Bevisst utsatt (YAGNI nå):** deling av oppsett mellom kontoer, konfliktvarsling ved samtidig
redigering på to enheter, versjonshistorikk.

## Tilgangsmodell: Spotify sin egen tilgangsliste (dev mode)

Droppify er en fjernkontroll for Spotify og helt verdiløs uten Spotify-tilkobling. Det utnytter vi
som porten – **uten** å gjøre repoet privat eller flytte hosting:

- Appen bruker **Martins faste Spotify Client ID** (ikke lenger et felt der brukeren limer inn sin
  egen). Client ID er ikke hemmelig i PKCE, så den kan trygt ligge i åpen kildekode.
- Spotify-appen står i **Development Mode**. I den modusen kan **bare Spotify-kontoer Martin har
  lagt til** (navn + e-post i Spotify Developer-dashbordet, fanen «User Management») fullføre
  innlogging. Grensen er **maks 5 brukere** (bekreftet i dashbordet) – og Martin selv bruker én av
  dem, altså **Martin + 4 andre**.
- En fremmed som åpner URL-en og trykker «Koble til Spotify» blir **avvist av Spotify** →
  appen får aldri et token → tomt, ubrukelig skall. «Invitere» = Martin legger Spotify-kontoen
  deres inn i dashbordet (én gang per person).

**Ærlige grenser (akseptert):**
- Dev mode er taket på **5 brukere** (Martin + 4). Protection *avhenger av å bli værende i dev
  mode* – vi søker **ikke** om «Extended Quota Mode» (det ville åpnet for alle Spotify-brukere).
- Åpen kildekode betyr at noen i teorien kan ta koden, registrere sin *egen* Spotify-app og bygge
  en egen kopi. Men da bruker de sin egen app med sin egen liste og sine egne data – det rører
  verken Martins URL, hans liste eller hans data, og koster ham ingenting.

## Valgt løsning (sky-lagring)

**Supabase-tabell + Edge Function som verifiserer Spotify-tokenet.** Klienten sender sitt
Spotify-access-token til funksjonen; funksjonen spør Spotify «hvem er dette?» (`GET /v1/me`) og
leser/skriver kun raden til den verifiserte konto-id-en. Databasen er lukket (RLS på, ingen
anon-tilgang) – kun Edge Function-en (service role) rører den.

Ingen egne koder/passord/vegg: Spotify-innloggingen (som allerede er porten, se over) *er* også
identiteten for lagringen. Dette ble valgt etter at Spotify-lista løste «hvem kan bruke appen» –
da ga et eget kode-system ingen ekstra gevinst, bare vedlikehold.

Avviste alternativer: signerte HMAC-koder + kode-vegg (unødvendig når Spotify-lista allerede
gater bruk; mer å vedlikeholde); privat repo + server-levert app (dyrere/tyngre, ikke nødvendig);
anon-skriv rett på konto-id uten verifisering (hvem som helst kunne overskrevet andres oppsett).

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

- **Konto-nivå** (deles av alle oppsett): `cardSize`, `vol`. (Client ID er nå en fast konstant i
  appen, ikke lenger lagret per konto.)
- **Per oppsett** (bytter når du velger profil): `songs`, `catOrder`, `catCollapsed`, `catWidth`,
  `catColor`, `playlists`.
- `setups` har **maks 5** elementer (håndheves i klient og i Edge Function).
- `activeId` peker på det aktive oppsettet; følger med på tvers av enheter.

## Edge Function `droppify`

Én funksjon, metodestyrt. CORS tillatt for Pages-origin (`https://mgjesdal79.github.io`) og
`http://localhost:*`. Svarer på `OPTIONS` (preflight). Bruker `SUPABASE_SERVICE_ROLE_KEY` (env).

**Auth (alle kall):** leser `Authorization: Bearer <spotify_access_token>`, kaller
`GET https://api.spotify.com/v1/me`. Feiler det (401/ugyldig) → funksjonen svarer `401` og gjør
ingenting mot DB. Ellers brukes `me.id` som `spotify_user_id`.

- **`GET`** → `SELECT data, updated_at WHERE spotify_user_id = <id>`. Returnerer
  `{ data: <blob|null>, updated_at }`. `null` = ingen sky-data ennå.
- **`PUT`** (body = hele `data`-blobben) → validerer `Array.isArray(setups)` og
  `setups.length <= 5` (ellers `400`); `upsert` på `spotify_user_id`; returnerer
  `{ ok: true, updated_at }`.

Funksjonen stoler aldri på en konto-id fra klienten – den utledes alltid fra et gyldig
Spotify-token. Umulig å skrive til andres oppsett.

## Klient-integrasjon (`index.html`)

### Fast Client ID
- Erstatt dagens «lim inn din egen Client ID»-felt med en **fast konstant** `CLIENT_ID` (Martins
  Spotify-app). Fjern UI og lagring av bruker-satt clientId. (Evt. migrering: ignorer gammel
  lagret clientId.)
- Spotify-redirect-URI (Pages-URL + localhost) registreres i Spotify-dashbordet.

### Tilstand
- Nye globaler: `spotifyUserId` (fra `GET /me` etter innlogging), `setups` (array),
  `activeSetupId`, `cloudUpdatedAt`.
- Eksisterende globaler (`songs`, `catOrder`, `catCollapsed`, `catWidth`, `catColor`,
  `playlists`) er **arbeidskopien av det aktive oppsettet**. Ved bytte: skriv gjeldende globaler
  tilbake i aktivt `setups`-element, last målets verdier, `renderAll()`.
- `localStorage`-nøkkel `sb_cloud` cacher hele blobben (offline-fallback + rask oppstart).

### Flyt
- **Ved tilkobling:** etter `exchangeCode`/token → `GET /me` → lagre `spotifyUserId` → `pullCloud()`.
- **`pullCloud()`:** `GET` mot Edge Function. Har skyen data → erstatt lokal blobb, last aktivt
  oppsett, render. Har skyen `null` (førstegang) → migrer dagens lokale oppsett til `setups[0]`
  («Mitt oppsett»), `pushCloud()`.
- **`pushCloud()` (debouncet ~800 ms):** kalles etter hver endring som i dag skriver til
  `localStorage` (ny/endret/slettet cue, kategori-/farge-/bredde-/rekkefølge-endring,
  spilleliste-endring, kortstørrelse, volum, bytte av aktivt oppsett). Sender hele blobben via
  `PUT`. LWW: siste lagring vinner. No-op uten `spotifyUserId`.
- **Uten nett / ikke tilkoblet:** alt fungerer mot `sb_cloud`/`localStorage` som i dag;
  `pushCloud` forsøkes ved neste endring/åpning med nett. JSON-eksport/-import beholdes som backup,
  oppdatert til flere oppsett (eksport = hele blobben; import godtar både nytt format og dagens
  flate ettoppsett-fil, sistnevnte som ett nytt oppsett).

### Profil-UI
- **Vanlig visning:** kompakt rad øverst (ved `.songhead`): `Oppsett: [nedtrekk ▾]` +
  **＋ Nytt**, **✎ Gi nytt navn**, **⧉ Dupliser**, **🗑 Slett**. «＋ Nytt» deaktivert (med
  forklaring) ved 5.
- **Kampmodus:** topplinja viser aktivt oppsettnavn; trykk på navnet åpner samme nedtrekk for
  rask bytting før kampstart.
- Sletting av siste gjenværende oppsett ikke tillatt (minst ett må finnes).

### Migrering
Førstegangsbruk (sky = `null`): dagens `localStorage`-oppsett pakkes til `setups[0]` («Mitt
oppsett») og blir aktivt. Ingen data går tapt. Allerede-tilkoblede brukere får sitt eksisterende
lokale oppsett løftet opp i skyen ved første `pullCloud` som gir `null`.

## Brukerens engangsjobb (Martin)

Claude skriver all kode (klient + Edge Function + SQL) og håndterer GitHub-flyten. Resten må
Martin gjøre selv (Claude har ikke tilgang til Spotify-dashbordet eller Supabase-dashbordet/CLI-en):
1. **Spotify-dashbord:** registrer/åpne appen, hent **Client ID**, legg inn redirect-URI-ene,
   hold appen i **Development Mode**, og legg til Spotify-kontoene (navn + e-post) som skal få
   bruke appen (maks 5 inkl. deg selv).
2. Legg Client ID inn som konstant i `index.html` (Claude forbereder plassen).
3. **Supabase:** kjør tabell-SQL (`droppify_setups` + RLS) i SQL-editoren.
4. Deploy Edge Function `droppify`; legg funksjon-URL-en inn som konstant i `index.html`.

## Feilhåndtering

- **Spotify avviser innlogging (ikke på lista):** vis en vennlig melding («Denne appen er privat –
  be Martin legge til Spotify-kontoen din»). Ikke en app-feil.
- **Sky utilgjengelig / funksjon feiler:** diskré status («Kunne ikke synke – bruker lokalt
  oppsett»), fortsett lokalt. Ikke blokker avspilling/redigering.
- **401 fra funksjon (token utløpt):** fornye Spotify-token (eksisterende auto-refresh), prøv én
  gang til; ellers lokal fallback.
- **Maks 5 overskredet:** «＋ Nytt» deaktivert i UI; funksjonen avviser `>5` som 400 (vern).
- **Samtidig redigering på to enheter:** LWW (siste lagring vinner).

## Sikkerhet / personvern

- **Bruk av appen** gates av Spotify Development Mode-lista (bare inviterte kontoer kan logge inn).
- **Sky-dataene** gates av Spotify-token-verifisering i Edge Function-en (umulig å lese/skrive
  andres oppsett). DB låst med RLS; kun service-role-funksjonen rører den.
- Lagret data er lite følsom (låtnavn, Spotify-URI-er, startpunkt). Ingen Spotify-tokens lagres i
  databasen. Client ID er ikke hemmelig i PKCE.

## Bevisst utelatt (YAGNI)

- Egne koder/passord/kode-vegg (Spotify-lista + token-verifisering dekker behovet).
- Privat repo / server-levert app (ikke nødvendig når Spotify-lista gater bruk).
- Deling mellom kontoer; versjonshistorikk/angre; sanntidssynk mellom to åpne enheter; >5 oppsett;
  Extended Quota Mode (ville fjernet bruks-porten).
