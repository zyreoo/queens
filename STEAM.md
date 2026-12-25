# Queens pe Steam: ce ai de făcut tu, în ordine

Aici sunt numai pașii pe care nu îi poate face nimeni în locul tău: conturi, bani, acte,
decizii. Tot ce se putea pregăti e pregătit în
[`queens-gameplay/docs/store/`](queens-gameplay/docs/store/). Notele tehnice sunt în
[`STEAM-DEV.md`](queens-gameplay/docs/STEAM-DEV.md).

Regulile Valve de mai jos au fost citite pe **24 decembrie 2026**, cu link la fiecare. Se
mai schimbă: verifică-le când ajungi la pas.

## Cea mai apropiată dată de lansare

**„În câteva zile” nu se poate.** Valve impune trei așteptări:

| Regulă | Cât | Sursa |
|---|---|---|
| De la plata taxei până la lansare | **21 de zile** („A 21-day waiting period between when you paid the app fee and when you can release that game”) | [onboarding](https://partner.steamgames.com/doc/gettingstarted/onboarding) |
| Pagina „Coming Soon” publică înainte de lansare | **cel puțin 2 săptămâni** | [coming_soon](https://partner.steamgames.com/doc/store/coming_soon) |
| Verificarea paginii, înainte să devină publică | de obicei **3–5 zile lucrătoare**; o trimiți cu cel puțin 7 zile lucrătoare înainte | [releasing](https://partner.steamgames.com/doc/store/releasing), [coming_soon](https://partner.steamgames.com/doc/store/coming_soon) |
| Verificarea build-ului (poate merge în paralel cu cele 2 săptămâni) | **1–5 zile** | [onboarding](https://partner.steamgames.com/doc/gettingstarted/onboarding) |
| Verificarea datelor fiscale | **până la 30 de zile** | [onboarding](https://partner.steamgames.com/doc/gettingstarted/onboarding) |

Ce înseamnă în calendar:

- **Limita absolută: la 21 de zile după plata taxei.** Cu plata pe 25 decembrie, asta
  înseamnă 15 ianuarie 2027, și numai dacă totul e aprobat din prima. Practic nu se întâmplă.
- **Realist, dacă începi acum: ultima săptămână din ianuarie 2027.** De exemplu: plătești
  până pe 29 decembrie, trimiți pagina pe 4 ianuarie, e aprobată pe 8–11 ianuarie, stă
  publică 14 zile, lansezi pe 22–25 ianuarie.
- **Dacă verificarea fiscală durează toate cele 30 de zile: a doua jumătate a lui februarie.**
  De asta pasul 2 e primul lucru de făcut, chiar dacă jocul nu e gata.

Valve nu scrie dacă verificările merg mai încet de sărbători; pune o rezervă. În ultimele
două săptămâni înainte de dată **nu mai poți muta singur data de lansare**
([release_dates](https://partner.steamgames.com/doc/store/release_dates)), deci alege-o cu grijă.

## Serverul e deja pornit

Din 24 decembrie 2026 jocul are server live, deci aici nu ai nimic de făcut:

| | |
|---|---|
| Unde | Fly.io, aplicația `queens-server`, Frankfurt (Germania) |
| Adresa din joc | `wss://queens-server.fly.dev/ws` |
| Merge? | <https://queens-server.fly.dev/health> trebuie să arate `"status":"ok"` |
| Ce rulează | o singură mașină și un volum criptat de 1 GB, cu instantanee zilnice păstrate 5 zile |

Nu porni a doua mașină: camerele stau în memoria uneia singure. Conturile Steam sunt încă
oprite pe server, așa că toți intră ca oaspeți până la pasul 5.

---

## 1. Hotărăști numele (gratis, azi)

Numele apare pe pagină, în capsule și în bundle ID, așa că îl alegi primul.

Ce am găsit pe 24 decembrie 2026:

- **Pe Steam** nu există un joc numit exact „Queens”, dar căutarea dă 1.883 de rezultate.
  Există „Queens Casino” (tot cu cărți), „Mafia Queens”, „God Save the Queens!”, „Drama
  Queens” și câteva jocuri pentru adulți cu „Queens” în titlu, care pot apărea lângă tine.
- **Pe telefon e mai rău:** „Queens” înseamnă acum puzzle-ul zilnic de pe LinkedIn. Primele
  rezultate din App Store sunt aproape toate clone: „Queens: Logic Puzzles”, „Queens:
  Daily Logic Puzzle”, „Queens Royal”.
- Am căutat numai în magazine, nu în registrele de mărci. Pentru asta, caută gratuit în
  [TMview](https://www.tmdn.org/tmview/) și [OSIM](https://www.osim.ro).

„Queens” singur nu va fi găsit. Păstrează logo-ul și adaugă un subtitlu. Trei variante;
niciuna nu are vreun rezultat pe Steam cu „Queens” în față:

| Variantă | De ce |
|---|---|
| **Queens: One Last Turn** (recomandarea mea) | Spune exact momentul jocului: strigi QUEENS și ceilalți mai au o tură. |
| **Queens: Face Down** | Scurt; spune „cărți” și „memorie”. |
| **Queens: Snap & Call** | Cele două acțiuni care fac jocul diferit. |

Regulile Valve permit pe capsule numele și „any official subtitle”
([reguli](https://partner.steamgames.com/doc/store/assets/rules)).

## 2. Cont Steamworks, acte și taxa (100 USD)

- [ ] Intri pe <https://partner.steamgames.com>, te loghezi cu contul tău Steam și urmezi
  înscrierea: nume legal, semnarea acordului, apoi banca, datele fiscale și identitatea.
  Numele titularului contului bancar trebuie să fie același cu numele din înscriere.
- [ ] Plătești **100 USD** pentru joc. Nu se returnează; îi primești înapoi după ce jocul
  ajunge la 1.000 USD venit brut ajustat ([appfee](https://partner.steamgames.com/doc/gettingstarted/appfee)).
  Nu se poate plăti din Steam Wallet. **De aici curg cele 21 de zile.**

## 3. Trimiți cele trei date lipsă (gratis, 2 minute)

Numele de dezvoltator, țara și emailul de contact. Vârsta minimă (13 ani) și păstrarea
logurilor (7 zile) sunt deja puse, cum ai confirmat pe 24 decembrie 2026. Datele intră în
politica de confidențialitate și în creditele din joc printr-o singură comandă, rulată din
`queens-gameplay/`:

```bash
python3 tools/make_site.py --name "NUMELE" --country "Romania" --email "EMAILUL"
```

- **Numele** e public. Dacă nu ai firmă, poate fi numele tău sau numele cu care apari ca
  dezvoltator pe Steam; politica trebuie să spună cine răspunde de date.
- **Emailul** e public: fă unul separat, nu cel personal.
- **13 ani** e aceeași limită ca la Steam. Jocul nu cere consimțământ pentru date, deci nu e
  nevoie de 16.
- **7 zile** e cât păstrează Fly.io logurile acum
  ([sursa](https://docs.fly.io/monitoring/search-logs)). Dacă trimiți logurile în altă parte,
  schimbă cifra.

## 4. Publici politica de confidențialitate (gratis, 2 minute)

Acum <https://zyreoo.github.io/queens/privacy.html> dă **404**, fiindcă GitHub Pages nu e
pornit. Butonul „Privacy policy” din joc duce acolo, iar Steam, Apple și Google cer adresa.
Întâi citește decizia de mai jos: dacă faci repo-ul privat, pagina se publică din altă parte.

Ca să apară, logat pe GitHub cu contul care deține repo-ul:

1. [ ] Deschizi <https://github.com/zyreoo/queens/settings/pages>. Același loc din meniu:
   repo-ul `zyreoo/queens` → **Settings** (sus) → **Pages** (în stânga, la „Code, planning,
   and automation”).
2. [ ] La **Build and deployment**, sub **Source**, alegi **Deploy from a branch**.
3. [ ] Sub **Branch**, în prima listă (scrie „None”) alegi **`main`**.
4. [ ] În lista de lângă ea (scrie „/ (root)”) alegi **`/docs`**.
5. [ ] Apeși **Save**.
6. [ ] Aștepți câteva minute și deschizi
   <https://zyreoo.github.io/queens/privacy.html>. Mersul publicării se vede în tabul
   **Actions**, la „pages build and deployment”.

Pașii sunt cei din [ghidul GitHub](https://docs.github.com/en/pages/getting-started-with-github-pages/configuring-a-publishing-source-for-your-github-pages-site).
Poți face asta și înainte de pasul 3: pagina apare cu banda roșie „DRAFT” și le cere
motoarelor de căutare să n-o arate. După ce datele de la pasul 3 ajung pe `main`, se
actualizează singură și banda dispare. **Nu da adresa la Steam cât timp se vede banda.**

- [ ] Pe <https://fly.io/documents> semnezi **Data Processing Agreement** (e pre-semnat de
  ei). Politica spune că există, deci trebuie făcut înainte să dispară banda „DRAFT”.

**Atenție:** pe planul gratuit, Pages merge numai cât timp repo-ul e public
([GitHub](https://docs.github.com/en/pages/getting-started-with-github-pages/creating-a-github-pages-site)).

### Decizie: repo-ul rămâne public?

`zyreoo/queens` e public și fără licență: oricine poate citi codul și își poate compila
jocul gratis. Recomandarea mea, pentru un joc plătit: îl faci **privat** și muți folderul
`docs/` într-un repo public mic, numai pentru pagini. Se schimbă atunci și adresa din
`config/privacy_url`. Fă asta **înainte** să dai adresa la Steam, Apple și Google.

## 5. App ID-ul (gratis, 10 minute)

După plată primești un App ID (un număr). Îl pui în:

| Unde | Ce |
|---|---|
| `queens-gameplay/steam_appid.txt` | înlocuiești `480` cu numărul |
| secretul `STEAM_APP_ID` al serverului | același număr |
| secretul `STEAM_WEB_API_KEY` al serverului | cheia de „publisher”: Steamworks → Users & Permissions → Manage Groups → grupul tău → Create WebAPI Key |

Cele două secrete se pun împreună, altfel serverul nu pornește:

```bash
fly secrets set -a queens-server STEAM_APP_ID=NUMARUL STEAM_WEB_API_KEY=CHEIA
```

Comanda repornește serverul. El așteaptă până la 4 minute să se termine partidele, iar
camerele se păstrează.

Cheia nu se trimite pe chat și nu se pune în git. Fișierul `steam_appid.txt` nu se pune
separat lângă joc în depot; e deja înăuntru.

## 6. Bundle ID-ul final (gratis, definitiv)

- [ ] În `queens-gameplay/export_presets.cfg` înlocuiești `com.CHANGEME.queens` peste tot (macOS,
  Android de două ori, iOS), de exemplu cu `com.NUMELETAU.queens`. Litere mici, fără
  diacritice. **După prima publicare nu se mai poate schimba.**
- [ ] Tot acolo: `application/company_name` și `application/copyright`. `CHANGEME00` (Team ID
  Apple) e numai pentru iOS și poate aștepta.

## 7. Pagina de magazin

În Steamworks → aplicația ta → **Store Presence → Edit Store Page**. Copiezi din:

| Ce | De unde | Stare |
|---|---|---|
| Descrieri, taguri, cerințe | [`STORE-TEXT.md`](queens-gameplay/docs/store/STORE-TEXT.md) | gata, le citești o dată |
| Chestionarul de conținut (vârstă, AI) | [`CONTENT-SURVEY.md`](queens-gameplay/docs/store/CONTENT-SURVEY.md) | gata; e declarația ta |
| Capturi 1920×1080 | [`ASSETS.md`](queens-gameplay/docs/store/ASSETS.md) | bune; se refac dacă se schimbă masa, meniul sau cărțile |
| Capsule | [`ASSETS.md`](queens-gameplay/docs/store/ASSETS.md) | ciorne: merită un designer |
| Trailer | [`TRAILER.md`](queens-gameplay/docs/store/TRAILER.md) | **îl filmezi tu**; Valve îl cere |
| Preț | Steamworks → Pricing | tu hotărăști; auditul sugera 3–5 USD. Verificat de Valve în 1–2 zile lucrătoare |

- [ ] Trimiți pagina la verificare, apoi o publici ca „Coming Soon”. **De aici curg cele 2
  săptămâni.** Poate fi publică înainte ca jocul să fie gata, iar de atunci oamenii îl pot
  pune în wishlist.

## 8. Îl joci cu oameni

Până acum l-au jucat numai boți și scripturi.

- [ ] 5–10 prieteni, pe serverul live. Steam Playtest e gratuit și poate începe înainte de
  lansare, cu o verificare mai simplă ([playtest](https://partner.steamgames.com/doc/features/playtest)).
- [ ] Un PC cu Windows, un controller adevărat și, dacă poți, un Steam Deck.
- [ ] Două conturi Steam: invitația din lista de prieteni și intrarea în cameră.

## 9. Build-ul

- [ ] În Godot 4.8: **Editor → Manage Export Templates → Download**. Acum ai numai șablonul de macOS.
- [ ] `queens-gameplay/tools/export_all.sh`. Se oprește singur cât timp App ID-ul e 480,
  bundle ID-ul conține `CHANGEME` sau adresa serverului e provizorie (pe cea reală o pune
  [PR 54](https://github.com/zyreoo/queens/pull/54)). Pentru un build de probă, numai
  la tine pe calculator, pui `ALLOW_INSECURE=1` în față; pe acela nu îl încărca pe Steam.
- [ ] Apoi pașii din
  [`steam_upload.md`](queens-gameplay/tools/steam_upload.md): trei depot-uri, un cont Steam
  separat pentru upload, întâi pe un branch privat `beta`.
- [ ] Trimiți build-ul la verificare **după** pagină
  ([ordinea cerută](https://partner.steamgames.com/doc/store/releasing)). Serverul trebuie să
  meargă cât timp îl testează Valve: nu-l opri și nu-l actualiza în zilele acelea.
- [ ] macOS cere cont Apple Developer (**99 USD pe an**) pentru semnare și notarizare.
  Recomand să lansezi întâi pe **Windows și Linux**. Contul îți trebuie oricum pentru iOS.

## 10. Lansarea

- [ ] Ambele liste din Steamworks sunt verzi și au trecut cele 21 de zile și cele 2 săptămâni.
- [ ] Apeși tu **Release App**. Jocul nu se lansează singur.
- [ ] Prețul nu se schimbă în primele 30 de zile
  ([pricing](https://partner.steamgames.com/doc/store/pricing)).

## Costuri

| Ce | Cât |
|---|---|
| Steam | 100 USD, o dată |
| Apple Developer (macOS semnat, iOS) | 99 USD pe an |
| Google Play | 25 USD, o dată (din memorie, verifică la înscriere) |
| Pagini web, politica, Steam Playtest | 0 |
| Server Fly.io (o mașină, un volum de 1 GB) | lunar; suma exactă e în Fly, la Billing |
| Designer pentru capsule | la alegere; e cheltuiala care se vede cel mai mult |
