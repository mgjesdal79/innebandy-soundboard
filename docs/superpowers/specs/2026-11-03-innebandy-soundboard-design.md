# Innebandy-soundboard – design

**Dato:** 2026-11-03
**Eier:** Martin Gjesdal (Sandnes IBK)
**Repo (planlagt):** `mgjesdal79/innebandy-soundboard` (public, GitHub Pages)

## Problem

Under elitekamper spilles høyenergi-musikk ved stopp i spillet, og egne låter ved faste
situasjoner (straffe, utvisning). To problemer med dagens oppsett:

1. **Feil startpunkt:** musikken starter fra begynnelsen av låta, ikke der energien tar seg
   opp («droppet»). De har ingen måte å starte midt i låta.
2. **Treg utløsning:** å finne rett låt i spillelister tar for lang tid når det haster.

Alt kjøres på Spotify. Et lokalt WAV-oppsett er vurdert og avvist (ufleksibelt, mister
katalogen). Rettigheter antas å være på plass og er utenfor scope.

## Løsning (kort)

En statisk nettside («soundboard») som fjernstyrer den lokalt installerte Spotify-appen via
Spotify Web API. Hver knapp («cue») = {Spotify-låt + startpunkt i ms}. Ett klikk →
`PUT /v1/me/player/play` med `uris` + `position_ms` → låta spilles umiddelbart fra droppet på
valgt enhet (Spotify-desktopappen i hallen).

## Avklarte forutsetninger

- **Spotify-konto:** Premium (kreves for Web API-avspillingsstyring).
- **Betjening:** Spotify-appen OG soundboardet på **samme laptop** i hallen; personen klikker
  knapper på skjermen.
- **Hosting:** GitHub Pages (HTTPS → smidigst OAuth; åpnes på hvilken som helst laptop).
- **Startpunkt settes manuelt** (tast `m:ss`, parses til ms). Ingen live-fangst i v1.
- **Kategorivisning:** alle kategorier synlige samtidig på én skjerm (ingen faner).

## Stack

- Ren statisk side: HTML + CSS + JS, ingen build-steg.
- GitHub Pages, serverer fra `main` (root). Oppdateres live ~1 min etter push.
- Ingen backend. All state i `localStorage` + eksport/import av JSON-fil.
- Mønster som `dommerbetaling`/`torgunnar`: `index.html` (markup), `styles.css`, `app.js`,
  evt. `vendor/` for tredjepartskode.

## Autentisering (Spotify OAuth)

- **Flyt:** Authorization Code + PKCE (ingen client secret → trygt i public repo).
- **Scopes:** `user-modify-playback-state`, `user-read-playback-state`.
- **Engangs-oppsett (bruker):** registrer en gratis app i Spotify Developer Dashboard, sett
  redirect-URI = Pages-URL-en, lim Client ID inn i soundboardets innstillinger (lagres i
  `localStorage`). Client ID er ikke hemmelig i PKCE.
- **Token-levetid:** access-token varer 1 time → appen holder seg innlogget hele kampen ved å
  auto-fornye via refresh-token. Ved feilet refresh: be om ny innlogging.

## Hovedskjerm (under kamp)

- **Kategoriseksjoner** vist under hverandre, alle synlige samtidig. Hver seksjon har overskrift
  (kategorinavn) og sine cue-knapper. Rekkefølge på kategorier styrbar (f.eks. «Stopp i spillet»
  øverst/størst siden den brukes mest).
- **Cue-knapp:** stor, viser **hurtignavnet** (kort tekst, lesbart på et split-sekund), evt.
  farge for visuell gruppering. Klikk = spill låta fra `startMs` umiddelbart.
- **STOPP:** stor, rød, fremtredende – kutter musikken når spillet settes i gang igjen
  (`PUT /v1/me/player/pause`, evt. med posisjonsnullstilling ved neste play uansett).
- **Pause/Fortsett:** mindre sekundærknapp (fortsetter der den slapp).
- **Enhetsvelger** (øverst/innstillinger): `GET /v1/me/player/devices` → velg Spotify-
  desktopappen én gang; alle kommandoer sendes dit (`device_id`), unngår «spilte på telefonen».

## Kategorier (brukerstyrte)

- Fritt opprettede kategorier (ikke hardkodet): f.eks. `Stopp i spillet`, `Straffe`,
  `Utvisning`, `Annet`. Legg til / endre navn / slett / omorganiser fritt.
- En cue tilhører én kategori (nedtrekksmeny ved redigering). Start gjerne med én samle-«Annet»
  og splitt opp senere ved å flytte cues – ingen ombygging nødvendig.

## Cue-redigering

- Legg til / rediger / slett cue. Felter:
  - **hurtignavn** (påkrevd) – teksten på knappen.
  - **notat** (valgfritt) – lengre beskrivelse / full låttittel, vises kun i redigering.
  - **Spotify-URI/-lenke** (påkrevd) – lim inn «Share → Copy Spotify URI» eller vanlig lenke;
    appen plukker ut track-ID-en.
  - **startpunkt** `m:ss` (påkrevd) – parses til `startMs`.
  - **kategori** (nedtrekk) og **farge** (valgfritt).
- **Eksport/import** av hele oppsettet som JSON-fil → flyttbart mellom laptoper, backup, deling
  i klubben (løser at `localStorage` ikke følger maskinen).

## Datamodell (`localStorage` + JSON-fil)

```json
{
  "clientId": "…",
  "deviceId": "…",
  "categories": [ { "id": "…", "name": "Stopp i spillet", "order": 0 } ],
  "cues": [
    {
      "id": "…",
      "categoryId": "…",
      "label": "MÅL",
      "note": "Full låttittel – valgfritt",
      "uri": "spotify:track:…",
      "startMs": 48000,
      "color": "#da291c",
      "order": 0
    }
  ]
}
```

## Feilhåndtering

- **Ingen aktiv enhet / enhet forsvunnet:** tydelig melding «Åpne Spotify på laptopen og velg
  enhet», med knapp for å re-hente enhetslista.
- **Token utløpt:** auto-refresh; hvis det feiler → be om ny innlogging.
- **Ikke Premium:** forklarende melding (Web API-styring krever Premium).
- **Ugyldig URI / startpunkt:** valideres i redigering (rød ramme + melding), blokkerer lagring.
- **Nettverksfeil ved play:** kort toast «Kunne ikke spille – prøv igjen».

## Ytelse / forventninger

- Web API går via Spotifys skyer → ~0,2–0,5 s latens fra klikk til lyd. Akseptabelt og langt
  raskere enn å lete i spillelister. Maskinen trenger internett (uansett nødvendig).

## Reserveplan

Hvis fjernstyring av desktopappen (enhetsmålretting) viser seg ustabilt i praksis: bytt til
**Spotify Web Playback SDK**, der nettleserfanen selv blir Spotify-enheten og spiller lyden
direkte. Samme `play`-endepunkt og `position_ms`, bare et annet `device_id`. Tyngre (DRM/EME),
derfor ikke valgt i v1.

## Bevisst utelatt (YAGNI, kan komme senere)

- Live-fangst av startpunkt («sett start her» fra nåværende avspillingsposisjon).
- Fade-out / fade-in.
- Auto-stopp etter X sekunder.
- Volumstyring fra soundboardet.
- Faner per kategori (valgt bort til fordel for alt-synlig).

## Repo-oppsett

- `index.html`, `styles.css`, `app.js`, evt. `vendor/`.
- Sandnes IBK-profil på stil (gjenbruk gjerne mørk/gul-profilen fra `dommerbetaling`).
- GitHub Pages fra `main` (root).

---

# Mobil / Kampmodus (tillegg 2026-12-08)

> Status: **design godkjent** (mobil-mockup `prototype-mobil.html` vist og akseptert).
> Neste: implementasjonsplan → bygg inn i ekte Droppify.

## Mål / bruksscenario
**Telefonen er hovedenheten i hallen**, holdt i hånden (portrett). Telefonen kobles til
anlegget og kjører alt; Droppify (i nettleser/på Hjem-skjerm) styrer **telefonens EGEN
Spotify-app** via Web API-enhetsmålretting. Fordeler: én dings + én kabel, telefonen tar med
eget 4G/5G (ikke avhengig av hall-wifi).

## Arkitektur-valg
**Approach A:** en egen **kampmodus-visning inni dagens `index.html`** (ikke egen fil, ikke
full PWA-omskriving). Deler cues, config og OAuth med den vanlige visningen. Redigering av
cues skjer fortsatt i vanlig visning; kampmodus er ren utløsning.

## Kampmodus-skjerm (håndholdt portrett)
Fra topp til bunn (se `prototype-mobil.html`):
1. **Topplinje:** «Droppify · Kampmodus» + **✕ Avslutt** (tilbake til vanlig visning).
2. **Nå spiller-kort:** låtnavn + fremdriftsstrek + tid; grønn ramme/glød når noe spilles.
3. **Enhets-chip:** «Lyd: Denne telefonen» + **Vekk Spotify**-knapp (når enheten detter av).
4. **Cue-område (scroll):** kategori-overskrifter + **2-kolonners rutenett med store knapper**
   (min-høyde ~82px, stor fet tekst, valgfri farge; undertekst «fra m:ss»). Aktiv cue får grønn
   ramme.
5. **Fast footer (tommelsone):** stor **Spill/Pause** + stor rød **STOPP**.
6. `safe-area-inset-*` topp/bunn for notch/hjemindikator.

## Spotify-styring (telefonens egen app)
- Enhetsvelger defaulter til telefonens egen Spotify (`GET /v1/me/player/devices`, velg
  `type:"Smartphone"`/denne enheten). Lagre valgt `device_id`.
- **«Enhet forsvant»-håndtering** (iOS kan suspendere Spotify i bakgrunnen når pauset):
  oppdag «no active device» → **Vekk Spotify**: forsøk `PUT /v1/me/player` (transfer playback
  til telefonens device_id) og/eller deep-link `spotify:` for å åpne appen et øyeblikk.
- Cue-klikk: `PUT /v1/me/player/play` med `uris` + `position_ms` mot lagret `device_id`
  (uendret fra v1-spec). Latens ~0,2–0,5 s (samme sky-rute, blir IKKE raskere av at det er
  samme telefon).

## Mobil-essensielt
- **Wake Lock API** (`navigator.wakeLock`) mens kampmodus er aktiv; re-acquire ved
  `visibilitychange`; release ved Avslutt.
- **Installerbar / «Legg til på Hjem-skjerm»:** web-manifest + `apple-touch-icon` +
  `apple-mobile-web-app-capable=yes` + `theme-color` + `viewport-fit=cover`. **Ingen service
  worker** i denne runden (styring krever uansett nett; SW har skall-cache-felle – YAGNI nå).

## Praktiske forutsetninger (dokumenteres i appen + README)
- **Kablet lyd ut** (USB-C/Lightning→jack i mikser) – ikke Bluetooth (latens/paring).
- **Ikke forstyrr** på (unngå at anrop/varsler dukker musikken), men behold data/wifi.
- Spotify **Premium**, Spotify-appen åpen/aktiv på telefonen.

## Responsivitet / forhold til desktop
- Desktop beholder dagens fler-kolonne admin-/redigeringsvisning uendret.
- Kampmodus er tilgjengelig begge steder, men layouten er optimalisert for portrett telefon.
- Inngang: tydelig **«▶ Kampmodus»**-knapp i vanlig visning.

## YAGNI (ikke i denne runden)
- Service worker / offline-skall.
- Bluetooth-lyd som anbefalt vei.
- Egen landskaps-/nettbrett-layout (kan komme senere).
