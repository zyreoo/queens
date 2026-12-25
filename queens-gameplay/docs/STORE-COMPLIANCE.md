# Conformitate App Store și Google Play

Răspunsurile de mai jos descriu clientul de aici și serverul live din 24 decembrie 2026
(`queens-server-go` la `611e87f`), verificate în cod pe 25 decembrie. Nu sunt consultanță
juridică. Când serverul începe să păstreze altceva, se schimbă împreună: acest fișier,
`PRIVACY-POLICY.md` și `privacy/collected_data/*` din presetul iOS.

## Ce date pleacă de pe telefon

| Date | Unde ajung | Rămân după ce ieși? |
|---|---|---|
| Nume de jucător, nume de cameră | memorie și SQLite (`/data/queens.db`) | Până se închide camera; în instantanee, încă cel mult 5 zile |
| Mutări, cărți | la fel | la fel |
| Emote-uri | numai memorie | Nu |
| ID aleator, token de sesiune | memorie și SQLite; ID-ul și în **loguri** | la fel; ID-ul 7 zile în loguri |
| Adresa IP | memorie, **loguri**; în SQLite, la camera creată și la cine a fost dat afară | **Da, 7 zile în loguri** |
| Versiune, platformă | loguri | Da, 7 zile |
| SteamID, statistici | SQLite | Da, dar **numai în versiunea Steam** |

Pe iOS și Android toți sunt oaspeți: nu există cont, login sau ID de reclame.

**Unde stau.** Fly.io, aplicația `queens-server`, Frankfurt (Germania): o mașină și un volum
criptat de 1 GB. Fly face zilnic un instantaneu al volumului și îl păstrează 5 zile, iar
logurile 7 zile ([volume](https://docs.fly.io/volumes/snapshots),
[loguri](https://docs.fly.io/monitoring/search-logs)). Logurile nu conțin nume de jucător,
nume de cameră sau SteamID.

**De ținut minte la administrare:**

- După o restaurare din instantaneu reapar date șterse între timp. Șterge din nou conturile
  care au cerut asta.
- Dacă baza de date se strică, serverul o mută în `/data/queens.db.corrupt-…` și începe una
  goală. Fișierul acela nu se șterge singur: șterge-l după ce ai aflat cauza.
- Dacă schimbi păstrarea instantaneelor (`fly volumes update … --snapshot-retention`), schimbă
  și „5 days” din `PRIVACY-POLICY.md` și `DELETE-DATA.md`.

## Google Play: Data safety

| Întrebare | Răspuns |
|---|---|
| Colectează sau partajează date? | Da, colectează. Nu partajează (gazda procesează în numele nostru). |
| Criptate în tranzit? | Da: serverul live e `wss://queens-server.fly.dev/ws`. Scriptul de release refuză orice adresă fără `wss://`. |
| Se pot șterge? | Da: Privacy → Delete my data, plus pagina web. |
| Personal info → Name (include porecle) | Colectat, obligatoriu, App functionality |
| Personal info → User IDs | Colectat, obligatoriu, App functionality |
| App activity → Other user-generated content (numele camerei) | Colectat, opțional, App functionality |
| App activity → Other actions (mutări) | Colectat, obligatoriu, App functionality |
| App info and performance → Diagnostics (loguri cu IP) | Colectat, obligatoriu, App functionality; Fraud prevention, security |
| Location | Nu, cât timp nu deducem locul din IP |

„Procesat efemer” se poate bifa numai pentru ce stă doar în memorie. Camerele se scriu pe disc, deci **nu bifa**.

**Ștergerea contului.** Obligația (în joc și pe web) apare când aplicația permite crearea
unui cont. Versiunea mobilă nu permite, dar întrebările despre ștergere din
formular trebuie completate oricum. Dacă apare login pe mobil, linkul web devine obligatoriu.

## Apple: App Privacy

Aceleași valori sunt în presetul iOS (privacy manifest). Toate: *linked to the user*,
fără tracking, scop App Functionality.

| Tip Apple | De ce |
|---|---|
| User ID | numele de jucător și ID-ul aleator |
| Gameplay Content | multiplayer și mutări |
| Other User Content | numele camerei (text liber) |
| Other Diagnostic Data | loguri cu IP, versiune, platformă |

Apple nu are o regulă separată pentru IP: cere tipul potrivit cu folosirea lui. Aici
servește la depanare și abuz, nu la localizare.

## Probleme deschise, de rezolvat înainte de trimitere

1. **Raportarea și blocarea jucătorilor (Apple, ghidul 1.2).** Numele de jucător și de
   cameră sunt text liber, văzut de necunoscuți. Apple cere pentru conținut creat de
   utilizatori: filtru, raportare, blocarea celor abuzivi, contact public. Avem filtrul
   de nume pe server și `kick` pentru gazdă. **Lipsesc raportarea și blocarea.**
   Alternativa mai simplă: pe mobil, nume alese dintr-o listă.
2. **Pagina de confidențialitate.** Generată în `docs/` la rădăcina repo-ului, iar adresa e în
   `config/privacy_url`. De completat datele și de pornit GitHub Pages: `STEAM.md`, pașii 3 și 4.
3. **Păstrarea logurilor.** Fly.io le ține acum 7 zile. Dacă le trimiți în altă parte,
   termenul din politică trebuie schimbat.
4. **Adresă de contact publică.** Pagina pentru cereri de ștergere există
   (`docs/DELETE-DATA.md`, publicată ca `delete-data.html`); îi lipsește doar emailul.
5. **Identitate:** bundle ID, Team ID, linkurile de store (`CONFIG.md`).

## Checklist App Store Connect

- [ ] Aplicație creată cu bundle ID-ul final; ID-ul numeric pus în `config/store_url.ios`
- [ ] Privacy Policy URL și Support URL
- [ ] App Privacy completat ca mai sus
- [ ] Chestionarul de vârstă (interacțiune între jucători: da; jocuri de noroc: nu, nu se pariază nimic)
- [ ] Criptare: doar TLS-ul standard; confirmă răspunsul despre export
- [ ] Capturi de iPhone și iPad la mărimile cerute de App Store Connect
- [ ] Note pentru review: nu e nevoie de cont; o cameră cu boți se joacă de unul singur
- [ ] Server de producție pornit pe toată durata review-ului
- [ ] TestFlight pe cel puțin un iPhone cu notch și un iPad

## Checklist Play Console

- [ ] AAB semnat cu cheia de upload (`tools/build_android.sh release`), target API 36
- [ ] Play App Signing activ; copie de siguranță a cheii de upload
- [ ] Politică de confidențialitate, Data safety, Ads: nu, App access: fără restricții
- [ ] Clasificare de conținut și public țintă
- [ ] Icon 512×512, feature graphic 1024×500, capturi de telefon și tabletă
- [ ] Cont personal creat după 13 noiembrie 2023: test închis cu minimum 12 testeri, 14 zile la rând, înainte de producție
- [ ] Test intern pe un telefon real

## Surse

Citite pe 23 decembrie 2026. Textul 5.1.1 din ghidul Apple l-am verificat numai prin
pagina de ajutor și un rezumat; recitește-l înainte de trimitere.

- [Apple: App privacy details](https://developer.apple.com/app-store/app-privacy-details/)
- [Apple: App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [Apple: Account deletion](https://developer.apple.com/help/app-review/guideline-reference/5-1-1-account-deletion/)
- [Google: Data safety](https://support.google.com/googleplay/android-developer/answer/10787469)
- [Google: Account deletion](https://support.google.com/googleplay/android-developer/answer/13327111)
- [Google: Testing requirements](https://support.google.com/googleplay/android-developer/answer/14151465)
