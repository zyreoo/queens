# Queens – Audit 2: stare după rescriere, notă și plan spre Steam + mobil (22 dec 2026)

Starea auditată: client `main` @ `4c61a35` (`queens-gameplay/`), server Go `main` @ `fe53dd3` (`zyreoo/queens-server-go`).
Metodă: trei audituri independente (server, client, cercetare de piață în browser), cu rulări reale: `go test -race`, server pornit și sondat cu scripturi WebSocket, partide complete cu boți Godot cu 2 și 3 jucători, teste de abuz (1.500 de socket-uri de la un IP, 50 de camere create de un atacator, brute-force pe coduri de cameră, server înghețat cu SIGSTOP).

---

## 1. Nota

| Dimensiune | Notă | Pe scurt |
|---|---|---|
| Motor de joc (server) | 8/10 | Reguli corecte, fără scurgeri de informație, fără race-uri, 90–96% acoperire. Lipsește orice limită de timp. |
| Gata de lansare publică pe Steam (server) | 5/10 | Un singur script umple camerele sau conexiunile; fiecare deploy omoară toate partidele; fără timer de tur; fără boți. |
| Client (logică, rețea) | 5/10 | Fluxul complet merge cap-coadă, autoritar, verificat. URL de server hardcodat pe localhost, App ID de test, fără heartbeat, fără setări, fără controller. |
| Client pentru mobil | 2/10 | Fără preseturi Android/iOS, fără tratarea pauzei aplicației, ținte de atins prea mici, 2 minute în fundal = partida se termină pentru toți. |
| **Jocul ca produs** | **6/10 ca joc între prieteni, 3/10 ca joc „găsește un adversar online”** | Vezi secțiunea 2. |

**Este un joc bun?** Regulile de bază (familia Cabo/Cambio/Golf) au tracțiune dovedită: pe Board Game Arena, Golf a strâns 379.000 de partide în doi ani. Pe Steam **nu există** niciun joc online multiplayer din familia asta, deci nișa e liberă. Dar dovezile despre jocuri mici de cărți online sunt dure: UNO ține sub 200 de jucători simultan, aplicațiile mobile de Cabo au 16–26 de recenzii și plângeri despre așteptări lungi, iar două aplicații Cabo au dispărut din App Store. Un joc care depinde de matchmaking între străini va părea mort în ziua 3.

Modelul care funcționează (Liar's Bar, Gamble With Your Friends, Wingspan): **joc ieftin între prieteni** (4,99–7,99 USD), invitații Steam fără fricțiune, coduri de cameră, Remote Play Together, cross-play cu telefonul, **boți buni și joc solo** ca să nu fie niciodată gol, reconectare și timere solide, zero fricțiune de cont. Fără astea, nu contează cât de bun e UI-ul.

Două probleme de design găsite în audit:
- **Queen-ul (Q) nu merită niciodată aruncat**: valorează 0, deci îl păstrezi mereu în mână. Efectul special e practic mort. Trebuie regândit (ex. Q aruncat forțează următorul jucător să tragă 2 și să păstreze 1, sau lasă-l pe cel care-l aruncă să facă un schimb orb între doi adversari).
- **Lipsește „snap”-ul** (aruncatul unei cărți identice cu cea din centru, în afara rândului), care e partea cea mai distractivă din Cabo/Cambio și singurul moment de tensiune în timp real.

---

## 2. Ce s-a făcut de la auditul 1 (ce merge, verificat)

- Server Go nou, autoritar, WebSocket, protocol v2, camere 2–4 jucători cu cod, reconectare cu token (2 min), rematch, listă de camere cu push, rate limit, mesaje stricte, identitate per conexiune, RNG criptografic, shutdown curat. Teste bune.
- Client Godot rescris: `Network` pe WebSocketPeer cu backoff, `protocol.gd` ca unică sursă a numelor de mesaje, stare 100% de la server, ecrane meniu → lobby → masă → rezultat, overlay de reconectare, toate acțiunile legale posibile cu mouse-ul (drag și două click-uri), 25 de coduri de eroare cu text pentru jucător.
- UI Balatro complet (PR #12) și un stil „Pixel Classic” în lucru (PR #22, UI, nu face obiectul acestui audit).
- GodotSteam integrat, `SteamManager` tolerant la lipsa Steam, Steam init verificat în build macOS cu App ID 480, preseturi Windows/Linux/macOS, `STEAM.md`.
- Repo curățat, cheia TLS scoasă din tree (încă în istoric și în `queens-server-host`).

---

## 3. Probleme găsite acum

### Server (`queens-server-go`)
| # | Sev. | Problema | Dovadă |
|---|---|---|---|
| S-R1 | Mare | **O partidă poate dura la infinit.** `deck_empty` nu se poate atinge în joc real (max 20 cărți în mâini din 52); fără timer de tur nimic nu termină o partidă pe care nimeni n-o strigă. | 4 jucători, 200 de ture, 5 reamestecări, încă `playing`. |
| S-R2 | Mediu | Mâna celui care a strigat QUEENS se poate schimba în runda finală (Q trimis la el, J îl poate ținti). Regula clasică blochează mâna. Nedefinit, netestat. | cod `game.go:341-347, 412` |
| S-R3 | Mediu | Q nu e niciodată rentabil de aruncat (vezi sus). | design |
| S-R6 | Mic | O partidă poate porni cu un jucător „ready” dar deconectat; faza de selecție se blochează. | `manager.go:506-516` |
| S-R7 | Mic | Un `peek` (King) trimis în momentul deconectării e pierdut definitiv. | `manager.go:472-476` |
| S-C1 | Mare | **Fără limită de conexiuni** per IP sau total: 1.500 de socket-uri de la un IP în 0,8 s, toate acceptate. | test de abuz |
| S-C2 | Mare | Socket-urile care nu intră într-o cameră nu se închid niciodată (răspund la ping). | `handler.go:138-157` |
| S-C3 | Mediu | Marshal JSON și reconstruirea listei de camere sub lock-ul global, la fiecare mutare. | `manager.go:589-622` |
| S-S1 | Mare | **Oricine poate umple capacitatea de camere** (50 create de un atacator, jucătorii reali primesc `too_many_rooms`); `ping` ține camera vie. | test de abuz |
| S-S2 | Mediu | Codurile de cameră privată pot fi ghicite: ~25 încercări/s per socket, fără backoff pe `room_not_found`. | 490 încercări în 2 s |
| S-S3 | Mediu | **Rage-quit gratuit**: orice jucător dă `leave_room` și partida se termină `abandoned` pentru toți, fără câștigător. | `manager.go:340-349` |
| S-S4 | Mediu | Fără identitate, fără ban, fără filtru de nume, IP-ul nu e logat. | — |
| S-P1 | **Critic** | **Fly poate porni 2 mașini** → camera „not found” la jumătate din join-uri (stare în memorie). | `fly.toml` |
| S-P2 | Mare | Fără `[http_service.concurrency]` → Fly poate limita la ~25 de conexiuni per mașină (≈6 mese). | `fly.toml` |
| S-P3 | Mare | **Fiecare deploy/restart omoară toate partidele** (`invalid_session_token` după restart). | test |
| S-P4 | Mare | Clienții vechi nu pot fi refuzați: clientul nu trimite versiunea de build. | protocol |
| S-P5 | Mediu | Fără `/metrics`, fără contoare de erori/abandonuri. | — |
| S-F | P0 | Lipsesc: **timer de tur cu acțiune automată**, **boți** (locuri goale, preluare la deconectare, solo), **Quick Play**, kick de host, emote-uri, profiluri, ELO, spectatori. | — |

### Client (`queens-gameplay/`), fără partea vizuală
| # | Sev. | Problema | Dovadă |
|---|---|---|---|
| C-C1 | **Critic** | `server_url` = `ws://localhost:8080/ws`; un build livrat se conectează la mașina jucătorului. Fără `wss://` de producție, fără câmp în UI. | `project.godot`, `app_config.gd:24` |
| C-C2 | **Critic** | App ID 480 (Spacewar), `RELAUNCH_THROUGH_STEAM=false`. | `steam_manager.gd:36` |
| C-H1 | Mare | **Fără heartbeat**: `Protocol.ping()` nu e apelat niciodată. Server înghețat 145 s → clientul nu observă nimic, „Sending…” la infinit. | test SIGSTOP |
| C-H2 | Mare | Fără `NOTIFICATION_APPLICATION_PAUSED/RESUMED`; la revenire nu reconectează imediat. Combinat cu grace de 2 min pe server: un telefon în fundal 2 min termină partida pentru toți. | cod |
| C-H3 | Mare | Fără timer de tur / countdown (lipsește și pe server). Un jucător AFK conectat blochează masa la infinit. | — |
| C-H4 | Mare | Intențiile de joc puse în coadă offline sunt rejucate după rejoin într-o stare depășită (`wrong_step`); Space ocolește overlay-ul de conexiune. | `network.gd:247-250, 299` |
| C-H5 | Mare | Un click pe „Leave” în timpul partidei o termină pentru toți, fără confirmare. | `game_screen.gd:136` |
| C-H6 | Mare | Zero navigare cu controller/tastatură (`focus_mode = FOCUS_NONE` pe cărți, fără input map) → Steam Deck „Playable”, nu „Verified”. | cod |
| C-H7 | Mare | Fără ecran de setări: volum, fullscreen/windowed, CRT, reduce motion, viteză. | — |
| C-M1 | Mediu | Textele „+N/-N” din joc folosesc rank-ul brut (K → „-13”), scorul folosește Q=0, J/K=10: două copii ale regulilor de punctaj care nu coincid. | `game_screen.gd:671`, `result_screen.gd:501` |
| C-M2 | Mediu | Server căzut la pornire = modal blocant pe toată aplicația, cu „Quit” (interzis pe iOS). | `connection_overlay.gd:85` |
| C-M4 | Mediu | Orice eroare de server (chiar `rate_limited` pe `list_rooms`) resetează selecția, ținta de Jack și QUEENS armat. | `game_screen.gd:1224` |
| C-M5 | Mediu | Rich Presence se șterge la începutul partidei; invitația acceptată în timp ce ești în cameră e ignorată. | `lobby_screen.gd:168` |
| C-M7 | Mediu | ~30 de shadere per carte + 2 pase full-screen (CRT, fundal) fără frame cap: greu pe GPU slab / telefon. | `card.gd:143-160` |
| C-M8 | Mediu | Pe telefon (390 pt înălțime) cărțile adversarilor ajung la ~21×31 pt, textul la ~8 pt; ținta minimă pe mobil e 44 pt / 48 dp. | `opponent_seat.gd:22` |
| C-M9 | Mediu | Fără preseturi Android/iOS; bundle ID placeholder `com.games.simone`; `config/name` e și numele folderului `user://`. | `export_presets.cfg` |
| C-T | Mic | `tests/autoplay.gd` e stricat (`_pending` → `_pending_rid`, 58.000 de erori). Scenele de lab și testele intră în export. Fără CI. | rulare |

---

## 4. Ce ne-a învățat piața (cercetare în browser, 22 dec 2026)

- **Steam**: nu există niciun Cabo/Cambio/Golf online multiplayer. Doar „Cambiando” (single-player roguelike, coming soon) și colecții.
- **Mobil**: „Cabo – Multiplayer Card Game” 4,0★ din 16 recenzii; plângeri: fără bot când nu sunt jucători, matchmaking interminabil, timer care dispare, partide blocate când cineva pleacă, „AI isn't very smart”. Două aplicații Cambio/Cabo delistate. „Golf Card Game: 9 Card Golf” are 3 niveluri de AI, pass-and-play, joc asincron cu notificări.
- **BGA Golf**: 379.418 partide, ELO cu sezoane, variante (6/9 cărți, card powers). A **dezactivat închiderea rundei în variantele cu puteri** pentru că „închiderea oarbă” era prea frecventă: relevant direct pentru J orb + QUEENS.
- **SteamDB**: UNO 173 jucători acum (vârf 5.639); Liar's Bar 849 (vârf 113.798); Gamble With Your Friends 2.828; Wingspan 1.359 (încă la vârf după ani). Concluzie: Queens va avea zeci de jucători simultan, împărțiți pe fusuri orare. **Boții, camerele cu prieteni și jocul asincron sunt obligatorii.**
- **Ce omoară jocurile**: cont terț obligatoriu (Exploding Kittens 2, UNO: motivul nr. 1 al refund-urilor), ieșire automată din lobby după partidă fără rematch, DLC-uri care despart grupul, animații lente neskipabile, servere căzute.
- **Ce copiem de la Wingspan**: single-player vs boți, PvP online, pass-and-play, cross-platform, Steam Turn Notifications (asincron), Remote Play Together, Leaderboards, Cloud, Deck Verified.
- **Steam**: taxă 100 USD recuperabilă la 1.000 USD; 21 de zile de la plată până la lansare; Coming Soon minimum 2 săptămâni; Deck Verified = controller complet, tastatură on-screen, text ≥ 9 px la 1280×800 (12 px recomandat); Rich Presence cu `connect` pentru „Join Game”; Steam Playtest pentru a testa matchmaking-ul înainte de lansare; preț realist 4,99–7,99 USD.
- **Mobil**: Apple 5.1.1(v) și Google Play cer **ștergerea contului în aplicație** (inclusiv conturi guest/automate) + politică de confidențialitate + link web de ștergere; ținte 44 pt / 48 dp; `WebSocketPeer` nou la fiecare reconectare; `NOTIFICATION_APPLICATION_RESUMED` nesigur pe iOS, testează pe device.

---

## 5. Plan de lucru (4 sesiuni Opus, în paralel)

### A. Backend: durificare pentru producție (server Go)
P0: timer de tur (~30 s) și de selecție (~20 s) cu acțiune automată; plafon de lungime a partidei (`turn_limit`); limite conexiuni/IP și total, camere/IP, timeout pentru socket-uri fără cameră, închiderea camerelor cu <2 jucători după 10 min, backoff pe `room_not_found`; `ping` nu mai contează ca activitate; Fly: o singură mașină, `concurrency`, `kill_timeout`, drain pe SIGTERM; snapshot al camerelor (SQLite pe volum) ca să supraviețuiască restartului; `hello` de la client cu `protocol` + `build` și `update_required`; auto-play/forfeit în loc de `abandoned` la plecare sau timeout; nu porni cu jucător deconectat; retrimite ultimul `peek` la rejoin; `/metrics`; identitate Steam (auth ticket → SteamID) opțională; log IP; filtru de nume; kick de host.

### B. Gameplay: boți, matchmaking, tuning (server Go, protocol v3)
Boți cu 3 niveluri (urmăresc cărțile văzute și grămada), preluarea locului la deconectare/timeout, umplere locuri goale, joc solo; Quick Play (intră într-o cameră publică sau creează una, boți după 15 s); opțiuni de cameră: fără QUEENS în prima tură, +10 penalizare pentru strigare greșită, caller lowest = 0, mâna caller-ului blocată în runda finală, Q regândit (variante), **snap/stack** opțional cu penalizare, număr de cărți 4/6, scor țintă, lungime timer; `points` per carte în `state`; emote-uri; teste cu 4 jucători și runda finală completă; simulări bot-vs-bot pentru echilibru (rata de câștig a celui care strigă, frecvența Q, durata medie).

### C. Client: logică și rețea (Godot, fără vizual)
URL `wss://` de producție per build + câmp avansat; App ID real; heartbeat ping/pong + timeout pe `hello`; fără replay de intenții de joc după rejoin; confirmare la „Leave” în partidă; countdown de tur din `turn_deadline`; erori potrivite pe `request_id`; punctaj din server; Rich Presence în partidă + invitații globale; auth ticket Steam; ecran de setări funcțional (volum, fullscreen, CRT, reduce motion, viteză); input map + focus pe cărți + prompturi de gamepad pentru Deck Verified; implementarea protocolului v3 (boți, Quick Play, opțiuni de cameră, snap, emote-uri); repară `autoplay.gd`; CI (server + 2–4 boți headless + `protocol_smoke.py`).

### D. Mobil și cross-platform (Godot)
Preseturi Android și iOS (INTERNET, landscape lock, bundle ID final, iconițe); `config/name` final; `NOTIFICATION_APPLICATION_PAUSED/RESUMED` + focus → reconectare imediată, oprirea backoff-ului în pauză; layout de telefon: ținte ≥ 44 pt, cărți de adversar mai mari sau tap-to-zoom, scalare UI după DPI, safe area; preset de calitate mobil (CRT off, fundal static, un material partajat, 30 fps idle); overlay offline nedestructiv, fără „Quit” pe iOS; tastatură virtuală potrivită pentru cod de cameră; excluderea scenelor de lab și testelor din export; pachet de conformitate: politică de confidențialitate, ștergere cont în aplicație + endpoint server, formulare Data Safety / App Privacy; scripturi de build pentru APK/AAB și Xcode.

### Rămân la tine (nu pot fi făcute de sesiuni)
Cont Steamworks + 100 USD + App ID real; cont Apple Developer (99 USD/an) și Google Play (25 USD); domeniu + hosting pentru server (Fly.io/Hetzner) și pentru politica de confidențialitate; revocarea cheii TLS publicate și purjarea istoricului (`SECURITY-NOTE.md`); decizie de preț și de nume final; testare cu mouse real și pe telefoane reale.

---

## 6. Estimare

Cu cele patru sesiuni în paralel: 1–2 săptămâni până la un build jucabil solo și cu prieteni (boți, timere, reconectare, Steam identity, setări), încă 1–2 săptămâni pentru mobil și conformitate, apoi Steam Playtest și Next Fest. Realist ca produs: un titlu de nișă modest, cu șanse reale doar dacă are personalitate (momentul QUEENS, trădarea cu J, snap-ul) și zero fricțiune la a juca cu prietenii, inclusiv cel de pe telefon.
