# Steam: note tehnice

Pentru cine lucrează la cod. Lista cu ce are de făcut proprietarul e în
[`STEAM.md`](../../STEAM.md); încărcarea build-urilor, în
[`tools/steam_upload.md`](../tools/steam_upload.md).

## Integrarea

- GodotSteam **GDExtension 4.24** (Steamworks SDK 1.65), MIT, în `addons/godotsteam/`,
  numai cu bibliotecile pentru Windows x86_64, Linux x86_64 și macOS universal. La
  actualizare se păstrează aceleași trei foldere, `godotsteam.gdextension` și
  `license.md`, iar `license.md` se copiază și în `licenses/GodotSteam.txt` (testul de
  credite compară fișierele).
- `scripts/steam_manager.gd` citește App ID-ul din `steam_appid.txt`. Preseturile desktop
  îl includ în build; dacă lipsește, jocul cade pe 480 și scrie o eroare în log.
- Într-un build release cu App ID real, jocul pornit din afara Steam cere repornirea prin
  Steam (`RELAUNCH_THROUGH_STEAM`). Cu 480 sau în debug nu se întâmplă.
- Fără Steam, jocul merge mai departe cu un nume liber.
- La fiecare conexiune clientul cere un tichet cu `getAuthTicketForWebApi("queens-server")`
  și îl trimite în `hello`. `STEAM_IDENTITY` de pe server trebuie să fie egal cu
  `WEB_IDENTITY`. Pe serverul live (`queens-server`, Fly.io) secretele Steam nu sunt puse
  încă, deci toți sunt oaspeți. **Netestat cu Steam real.**

## Invitații prieteni (Rich Presence)

Fluxul de invitație:

1. Când jucătorul intră într-o cameră, `app.gd` apelează `SteamManager.set_room_presence(code, status)`, în lobby și în timpul partidei („In game”). Steam setează `connect = "+connect_room <COD>"`, iar prietenii văd **„Join game”** în lista de prieteni.
2. Când jucătorul iese din cameră, apelezi `SteamManager.clear_room_presence()`.
3. Butonul „Invită prieteni” apelează `SteamManager.open_invite_dialog(code)`. Dacă funcția întoarce `false` (fără Steam), arăți doar codul camerei.
4. Prietenul acceptă invitația:
   - dacă jocul rulează deja la el, se emite `SteamManager.room_join_requested(code)` iar `app.gd` intră în camera `code`; dacă jucătorul e deja în altă cameră sau partidă, întâi îl întreabă;
   - dacă jocul era închis, Steam îl pornește cu `+connect_room <COD>` în linia de comandă. `app.gd` apelează o singură dată, la pornire, `SteamManager.take_pending_room_code()` și intră automat în cameră dacă primește un cod nevid.
Pașii 1–4 sunt legați în `app.gd` și în lobby. Netestați încă cu două conturi Steam reale.

Pașii sunt legați în `app.gd` și în lobby. Netestați încă cu două conturi Steam reale.

## Steam Deck

Valve testează jocul singur ([cerințe](https://partner.steamgames.com/doc/steamhardware/compat),
[recomandări](https://partner.steamgames.com/doc/steamhardware/recommendations)).

- Ecranul are 1280×800. Proiectul are `canvas_items` + `expand`; viewport-ul de 1920×1080 se
  micșorează de 1,5 ori, deci textul de 22 px ajunge la ~15 px (Valve cere minimum 9,
  recomandă 12).
- Tot jocul merge din gamepad (`tests/pad_test.gd`, evenimente simulate) și tastatura Steam
  se deschide pe câmpurile de text. Netestat pe un Deck sau cu un controller real.

## Verificare locală, cu Steam deschis

1. `ALLOW_INSECURE=1 queens-gameplay/tools/export_all.sh macOS`. Fără `ALLOW_INSECURE=1`
   scriptul refuză exportul cât timp adresa serverului, App ID-ul 480 sau bundle ID-ul sunt
   provizorii.
2. Deschizi Steam și te loghezi.
3. Rulezi `build/macos/Queens.app/Contents/MacOS/Queens` din Terminal.
4. Aștepți `[SteamManager] Steam ready: <nume> (<SteamID>), app 480`. Steam arată „Spacewar”.
5. Repeți cu Steam închis: `Steam init failed ... running without Steam`, iar jocul merge.

Verificat pe macOS la 19.12.2026. Dacă rulezi imediat după pornirea Steam, poate apărea
`ConnectToGlobalUser failed`; e normal.
