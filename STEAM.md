# Queens pe Steam – checklist

Legendă: **[x]** e făcut în repo · **[ ]** rămâne de făcut · 👤 doar tu poți face pasul (cont, bani, acte, artă).

Cifrele vin din documentația Steamworks citită pe 19.12.2026. Fiecare secțiune are linkul ei. Verifică-le din nou înainte de submit, pentru că Valve le mai schimbă.

---

## 1. Cont Steamworks și App ID

- [ ] 👤 Creezi contul de partener pe <https://partner.steamgames.com>. Ai nevoie de date bancare, verificare fiscală (formular W-8BEN pentru România) și verificare de identitate. Verificarea fiscală poate dura până la 30 de zile.
- [ ] 👤 Plătești **Steam Direct fee: 100 USD pe aplicație**. Nu se returnează, dar se recuperează după ce jocul ajunge la **1.000 USD** venit brut ajustat. Sursa: [appfee](https://partner.steamgames.com/doc/gettingstarted/appfee).
- [ ] 👤 După plată primești App ID-ul real. Între plată și lansare trebuie să treacă minimum **21 de zile**. Sursa: [onboarding](https://partner.steamgames.com/doc/gettingstarted/onboarding).
- [ ] Înlocuiești `480` cu App ID-ul real într-un singur loc: `queens-gameplay/steam_appid.txt`. `SteamManager` îl citește de acolo la pornire.
  - Preset-urile din `export_presets.cfg` trebuie să aibă `include_filter="steam_appid.txt"`. Fără el, fișierul nu intră în build și jocul cade pe 480, cu eroare în log.
  - Într-un build release cu App ID real, jocul pornit din afara Steam cere repornirea prin Steam (`RELAUNCH_THROUGH_STEAM` în `scripts/steam_manager.gd`). Pune-l pe `false` pentru un build fără DRM. Cu 480 sau în debug nu se întâmplă niciodată.
  - Nu pune `steam_appid.txt` lângă executabil în depot: Steam ar sări peste repornire.
- [x] Până atunci, dezvoltarea merge cu App ID **480** (Spacewar, aplicația de test a Valve). Steam arată atunci că joci „Spacewar”, iar asta e normal.

## 2. Integrare Steam în client (GodotSteam)

- [x] GodotSteam **GDExtension 4.24** (Steamworks SDK 1.65) este în `queens-gameplay/addons/godotsteam/`. Vine din Godot Asset Library #2445 și are licență MIT. Am păstrat doar bibliotecile pentru Windows x86_64, Linux x86_64 și macOS universal (~30 MB). Pentru update, descarci din nou de pe Asset Library și păstrezi aceleași trei foldere plus `godotsteam.gdextension`.
- [x] Autoload-ul `SteamManager` (`scripts/steam_manager.gd`):
  - citește App ID-ul din `steam_appid.txt`, face `steamInitEx(app_id, false)` și apelează `run_callbacks()` în `_process`;
  - expune `player_name`, `steam_id` și `is_steam_ready`;
  - dacă Steam nu rulează, ești offline sau extensia nu s-a încărcat, jocul merge mai departe cu un nume liber („Player” + 4 cifre), pe care jucătorul îl poate schimba. Numele contului de pe calculator nu se mai trimite;
  - scriptul nu folosește identificatorul `Steam` direct, deci nu dă parse error fără extensie.
- [x] Meniul folosește `SteamManager.player_name` ca nume implicit al jucătorului.

### Invitații prieteni (Rich Presence) 

Fluxul de invitație:

1. Când jucătorul intră într-o cameră, `app.gd` apelează `SteamManager.set_room_presence(code, status)`, în lobby și în timpul partidei („In game”). Steam setează `connect = "+connect_room <COD>"`, iar prietenii văd **„Join game”** în lista de prieteni.
2. Când jucătorul iese din cameră, apelezi `SteamManager.clear_room_presence()`.
3. Butonul „Invită prieteni” apelează `SteamManager.open_invite_dialog(code)`. Dacă funcția întoarce `false` (fără Steam), arăți doar codul camerei.
4. Prietenul acceptă invitația:
   - dacă jocul rulează deja la el, se emite `SteamManager.room_join_requested(code)` iar `app.gd` intră în camera `code`; dacă jucătorul e deja în altă cameră sau partidă, întâi îl întreabă;
   - dacă jocul era închis, Steam îl pornește cu `+connect_room <COD>` în linia de comandă. `app.gd` apelează o singură dată, la pornire, `SteamManager.take_pending_room_code()` și intră automat în cameră dacă primește un cod nevid.
- [x] Pașii 1–4 sunt legați în `app.gd` și în lobby. Netestați încă cu două conturi Steam reale.
- [ ] Opțional: un fișier de localizare Rich Presence în Steamworks pentru `steam_display`. Fără el, Steam arată doar „Playing Queens”, ceea ce e OK.
- [ ] Opțional mai târziu: achievements.
- [x] Autentificarea la server: clientul cere un tichet cu `getAuthTicketForWebApi("queens-server")` la fiecare conexiune și îl trimite în `hello`. Dacă Steam nu răspunde în 3 secunde, jucătorul intră ca invitat. Netestat cu Steam real.
- [ ] 👤 Pe server setezi `STEAM_WEB_API_KEY` și `STEAM_APP_ID`. `STEAM_IDENTITY` trebuie să fie egal cu `WEB_IDENTITY` din `steam_manager.gd` (acum `queens-server`).

## 3. Export și build-uri

- [x] `queens-gameplay/export_presets.cfg` are 3 preset-uri curate:

  | Preset | Ieșire | Note |
  |---|---|---|
  | `Windows Desktop` | `build/windows/Queens.exe` | x86_64, `embed_pck=true`, fără console wrapper, icon `.ico`, versiune 0.1.0.0 |
  | `Linux` | `build/linux/Queens.x86_64` | x86_64 (Steam Deck), `embed_pck=true` |
  | `macOS` | `build/macos/Queens.app` | universal, icon `.icns`, versiune 0.1.0, semnare ad-hoc |

  - Bibliotecile GodotSteam sunt copiate automat pentru fiecare platformă, prin `[dependencies]` din `godotsteam.gdextension`.
  - Am scos preset-urile Web și căile personale `../../Desktop/...` (problema C13 din audit).
- [x] Icon-urile sunt în `queens-gameplay/export_icons/` (`icon.ico`, `icon.icns`, `icon_1024.png`). Le-am generat din `icon.svg`, care **e încă logo-ul implicit Godot**.
  - [ ] 👤 Faci un icon propriu.
  - [ ] Regenerezi icon-urile cu `queens-gameplay/tools/make_icons.sh`.
- [ ] 👤 `company_name` e pus provizoriu „Queens”, iar `bundle_identifier` e `com.games.simone`. Le schimbi după numele studioului sau al dezvoltatorului din Steamworks.
- [x] `queens-gameplay/tools/export_all.sh` face întâi `--import` și apoi `--export-release` pentru fiecare preset. Merge și cu bash 3.2 de pe macOS.
- [x] Godot **4.8.stable** e instalat (`~/Downloads/Godot.app`; mută-l în `/Applications` sau setezi `GODOT=`). Templates: e instalat doar `macos.zip` pentru 4.8.
- [ ] 👤 Instalezi toate export templates 4.8 (Editor → Manage Export Templates → Download) ca să poți exporta și Windows și Linux. Templates trebuie să aibă exact versiunea editorului. GodotSteam 4.24 cere Godot ≥ 4.4, deci merge și pe 4.8. Prima deschidere în 4.8 actualizează `config/features` din `project.godot`, ceea ce e OK.
- [x] **C7** din audit (`card.tscn` vs `Card.tscn`, crash pe Linux/Deck) e rezolvată pe `main` de rescrierea clientului.
- [x] **C9** (Wakatime și `config/icon` invalid) e rezolvată pe `main` de PR-ul de curățenie.
- [ ] macOS pentru public: semnare **Developer ID** și **notarizare**. Ai nevoie de contul Apple Developer, 99 USD/an 👤. Setările sunt `codesign/*` și `notarization/*` în preset. Fără ele, Gatekeeper poate bloca aplicația. Alternativa e să lansezi la început doar pe Windows și Linux.

## 4. Depot-uri și SteamPipe

- [x] Structura de depot-uri, fișierele `app_build.vdf` și `depot_build_*.vdf` și comanda `steamcmd` sunt în `queens-gameplay/tools/steam_upload.md`.
- [ ] 👤 Creezi 3 depot-uri în Steamworks (Windows 64-bit, Linux + SteamOS, macOS). Pentru fiecare setezi launch options și, la Linux, **Steam Linux Runtime 3.0 (sniper)**.
- [ ] 👤 Creezi un cont Steam separat de „builder” pentru upload.
- [ ] Primul upload îl pui pe un branch privat `beta`. Îl testezi prin Steam pe toate platformele și abia apoi îl muți pe `default`.

## 5. Pagina de store

Sursele sunt [assets](https://partner.steamgames.com/doc/store/assets), [library assets](https://partner.steamgames.com/doc/store/assets/libraryassets), [reguli](https://partner.steamgames.com/doc/store/assets/rules) și [trailer](https://partner.steamgames.com/doc/store/trailer). Dimensiunile vechi nu mai sunt acceptate din august 2024.

Toate asset-urile de mai jos sunt 👤 și încă nu le ai. Folderul sugerat pentru sursele de artă e `steam/` la rădăcina repo-ului.

| Asset | Dimensiune | Obligatoriu |
|---|---|---|
| Header Capsule | **920 × 430** | da |
| Small Capsule | **462 × 174** | da |
| Main Capsule | **1232 × 706** | da |
| Vertical Capsule | **748 × 896** | da |
| Page Background | 1438 × 810 | opțional |
| Screenshot-uri | minimum **1920 × 1080**, 16:9, doar gameplay, **minimum 5** | da |
| Library Capsule | **600 × 900** (cu logo, fără alt text) | da |
| Library Hero | **3840 × 1240** PNG, **fără text**, zonă sigură 860 × 380 | da |
| Library Logo | PNG transparent, **1280 lățime și/sau 720 înălțime** | da |
| Library Header | 920 × 430 | da |
| Shortcut Icon | 256 × 256 sau 512 × 512, ICO/PNG, plus ICNS pentru Mac | da |
| App Icon | **184 × 184** JPG | da |
| Trailer | până la **1920 × 1080**, 30 sau 60 fps, ≥ 5.000 Kbps, `.mp4`/`.mov`, H.264 + AAC, audio 44/48 kHz, 16:9 | recomandat |

Reguli pentru capsule:
- conțin doar artwork, numele jocului și eventual un subtitlu oficial;
- fără scoruri, premii, „-50%”, call-to-action sau trimiteri la alte produse;
- trebuie să fie potrivite pentru PG-13.

- [ ] 👤 Descriere scurtă și lungă, taguri (Card Game, Multiplayer, Online PvP, Casual), limbi, preț, rating de vârstă (chestionarul IARC din Steamworks).
- [ ] 👤 Cerințe de sistem minime pentru fiecare OS. Jocul folosește `gl_compatibility`, deci OpenGL 3.3 / GLES3, așa că cerințele sunt mici.
- [ ] Bifezi **Multi-player / Online PvP**. În descriere precizezi că jocul **cere conexiune la internet**, pentru că serverul e autoritar.
- [ ] Pagina „Coming Soon” trebuie să fie publică **cel puțin 2 săptămâni** înainte de lansare. Sursa: [coming_soon](https://partner.steamgames.com/doc/store/coming_soon).
- [ ] Trimiți pagina la review cu **minimum 7 zile lucrătoare** înainte de data dorită. Review-ul durează de obicei 3–5 zile lucrătoare. Sursa: [releasing](https://partner.steamgames.com/doc/store/releasing).

## 6. Build review și lansare

- [ ] Ordinea pașilor:
  1. Store page trimisă la review.
  2. Build încărcat, cu launch options setate.
  3. Build review, care durează 1–5 zile. Sursa: [onboarding](https://partner.steamgames.com/doc/gettingstarted/onboarding).
  4. Ambele checklist-uri din Steamworks au bifă verde.
  5. Release.
- [ ] Build-ul trimis la review trebuie să pornească și să fie jucabil. Serverul de joc trebuie să fie **online** în perioada review-ului, pentru că altfel reviewerii nu pot testa multiplayer-ul.

## 7. Cerințe pentru un joc multiplayer online

- [ ] 👤 **Server 24/7.** Serverul Go (repo separat) are nevoie de hosting stabil (Fly.io, Hetzner sau ceva similar), cu monitorizare, loguri, rate limiting și TLS (`wss://`). Clientul exportat nu trebuie să conțină adrese `localhost`.
- [ ] 👤 **Politică de confidențialitate.** Jocul trimite la server un nume de jucător, eventual SteamID-ul și IP-ul. Publici o pagină de privacy policy (ce date colectezi, cât le păstrezi, cum se șterg) și pui linkul pe store page. Este și obligație GDPR, pentru că dezvoltatorul e în UE. Steamworks cere ca jocul să respecte Steam Privacy Policy. Un EULA propriu, dacă vrei unul, se pune în **App Admin → Installation → EULA**, nu în Legal Lines.
- [ ] Mesaje clare de eroare când serverul e indisponibil („Serverul nu răspunde, încearcă din nou”), nu un ecran blocat.
- [ ] Moderarea numelor. Numele Steam vin oricum moderate de Steam. Numele locale (fără Steam) trebuie filtrate sau limitate pe server.
- [ ] Opțional: verificarea identității pe server cu `Steam.getAuthTicketForWebApi("queens-server")` în client, plus Steam Web API `ISteamUserAuth/AuthenticateUserTicket` pe server.

## 8. Steam Deck (Verified)

Sursele sunt [compat](https://partner.steamgames.com/doc/steamhardware/compat) și [recommendations](https://partner.steamgames.com/doc/steamhardware/recommendations). Valve testează jocul și îți dă o săptămână să vezi rezultatul înainte să fie publicat.

- [ ] **Rezoluție.** Ecranul Deck-ului are **1280 × 800** (16:10), iar jocul trebuie să ruleze bine la rezoluția asta. Proiectul are viewport 1920×1080 **fără stretch mode**, deci pe Deck UI-ul ar fi tăiat. Setezi în `project.godot`:
  ```ini
  [display]
  window/stretch/mode="canvas_items"
  window/stretch/aspect="expand"
  ```
  Apoi verifici layout-ul la 1280×800, inclusiv benzile de 16:10.
- [ ] **Text lizibil.** Textul nu are voie să scadă **sub 9 px** înălțime la 1280×800, iar Valve recomandă **≥ 12 px**. Viewport-ul de 1920×1080 se micșorează de 1,5 ori pe Deck, deci în editor fonturile trebuie să aibă minimum **14 px**, recomandat **≥ 18 px**.
- [ ] **Controller.** Toată funcționalitatea trebuie să fie accesibilă cu gamepad-ul, din configurația implicită. Acum `project.godot` nu are niciun `[input]` pentru controller și jocul e doar cu mouse. Ai două variante:
  - navigare cu focus pe toate butoanele și cărțile (`ui_accept`, `ui_cancel`, `ui_left`/`ui_right`…, deja mapate implicit la D-pad și A/B), plus acțiuni proprii pentru „joacă carte” și „trage carte”;
  - varianta minimă acceptată pentru „Playable”: un template Steam Input de tip „mouse + trackpad”, configurat în Steamworks. Pentru „Verified” e nevoie de suport nativ pentru controller.
- [ ] **Tastatură pe ecran.** Când jocul cere text (numele jucătorului, codul camerei), trebuie să deschidă automat tastatura Steam: `Steam.showFloatingGamepadTextInput(...)` când rulezi pe Deck (`OS.get_environment("SteamDeck") == "1"`) sau `Steam.isSteamInBigPictureMode()`. Se poate adăuga în `SteamManager` când apare UI-ul de input.
- [ ] Fără launcher separat, cu performanță stabilă de 30 fps la 800p (ușor pentru un joc de cărți), și build-ul de Linux testat pe Deck sau în Proton.
- [x] Calea case-sensitive `card.tscn` (C7) e reparată pe `main`. Rămâne de testat build-ul de Linux pe Deck sau în Proton.

## 9. Setări din `project.godot` care contează

| Setare | Acum | Ce trebuie |
|---|---|---|
| `application/config/name` | `queens-gameplay` | `Queens`. Apare în titlul ferestrei, în folderul `user://` și ca `CFBundleName` / numele executabilului din `Queens.app`. |
| `application/config/version` | `0.1.0` | aceeași valoare ca în preset-uri, la fiecare versiune |
| `application/config/icon` | `res://icon.svg` (logo Godot) | iconul propriu |
| `display/window/size/mode` | `3` (fullscreen) | OK. Mai bine `4` (exclusive fullscreen) sau `3`, plus o opțiune în Settings pentru windowed. |
| `display/window/size/viewport_*` | 1920×1080 | OK, dar e nevoie de **stretch mode** (vezi secțiunea 8). |
| `display/window/stretch/*` | lipsă | `canvas_items` + `expand` |
| `[input]` | lipsă | acțiuni pentru gamepad (vezi secțiunea 8) |
| `application/config/server_url.release` | `wss://REPLACE-ME.example/ws` | URL-ul `wss://` al serverului de producție (vezi `queens-gameplay/CONFIG.md`). `server_url` simplu rămâne pe localhost, doar pentru debug. |
| `[editor_plugins]` Wakatime | scos | – |
| `rendering/renderer` | `gl_compatibility` | OK. Merge peste tot, inclusiv pe Deck. |
| `[autoload] SteamManager` | **adăugat** | – |

Nu le-am schimbat aici, cu excepția autoload-ului, ca să nu intru în conflict cu sesiunile care rescriu `project.godot`.

## 10. Verificare locală (cu Steam deschis)

1. Instalezi Godot 4.4+ (testat cu 4.8.stable) și export templates pentru exact aceeași versiune. Le pui în `/Applications/Godot.app` sau setezi `GODOT=/cale/godot`.
2. Rulezi `queens-gameplay/tools/export_all.sh macOS`.
3. Deschizi clientul Steam și te loghezi.
4. Rulezi `build/macos/Queens.app/Contents/MacOS/Queens` din Terminal, ca să vezi logul.
5. Aștepți linia `[SteamManager] Steam ready: <numele tău> (<SteamID>), app 480`, iar Steam trebuie să arate că joci „Spacewar”.
6. Repeți cu Steam închis. Trebuie să apară `Steam init failed ... running without Steam`, iar jocul trebuie să meargă normal.

`SteamManager` citește App ID-ul din `steam_appid.txt` inclus în build și îl transmite direct la `steamInitEx`.

### Rezultatul verificării (19.12.2026, Godot 4.8.stable, macOS)

- [x] `tools/export_all.sh macOS` exportă `build/macos/Queens.app` fără erori:
  - binar universal (x86_64 + arm64), semnat ad-hoc, versiune 0.1.0, icon `icon.icns`;
  - `libgodotsteam…universal.dylib` și `libsteam_api.dylib` sunt în `Contents/Frameworks/`.
- [x] Fără Steam pornit, GodotSteam se încarcă, `steamInitEx` întoarce status 1 („Could not determine Steam client install directory”), iar logul arată `[SteamManager] … running without Steam`. Jocul pornește normal.
- [x] Fără biblioteca GodotSteam (dylib șters intenționat), Godot raportează că extensia nu s-a încărcat, logul arată `[SteamManager] GodotSteam extension not loaded …; running without Steam`, iar jocul pornește normal, fără parse error.
- [x] **Cu Steam deschis și logat:** `steamInitEx(480)` reușește, iar logul arată `[SteamManager] Steam ready: <numele Steam> (<SteamID64>), app 480`. Dacă rulezi imediat după ce pornește Steam, înainte să termine logarea, primești `ConnectToGlobalUser failed` și jocul trece pe fallback fără Steam. Asta e normal.
