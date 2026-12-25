# Queens

Queens e un joc de cărți multiplayer pentru 2–4 jucători (până la 16 pe un server cu jocuri Custom), online cu prietenii sau contra
boților. Fiecare primește 4 cărți cu fața în jos, se uită o singură dată la 2 dintre ele și
încearcă, schimbând cărți, să ajungă la cât mai puține puncte. Cine crede că are cel mai mic
scor strigă **QUEENS**; ceilalți mai au câte o tură, apoi se numără punctele. Regulile
complete sunt în `RULES.md` din repo-ul serverului.

Clientul e făcut în **Godot 4.8** (folderul `queens-gameplay/`). Serverul, care decide tot ce
se întâmplă la masă, e scris în **Go**, în repo-ul separat (privat) `zyreoo/queens-server-go`.

## Structura repo-ului

```
queens/
├── queens-gameplay/       clientul Godot (deschide project.godot)
│   ├── scenes/            main.tscn (pornirea), card.tscn, screens/, scene *_lab de probă
│   ├── scripts/           protocol.gd, network.gd, game_state.gd, screens/, ui/
│   ├── shaders/, theme/   marmura, ecranul CRT, tema interfeței
│   ├── good_cards/        fețele cărților („Clubs 1.png” … „Spades 13.png”)
│   ├── assets/            fundaluri, logo, spatele cărții, fontul m6x11
│   ├── licenses/          creditele din joc și licențele care pleacă odată cu el
│   ├── addons/godotsteam/ legătura cu Steam
│   ├── tests/             testele, vezi tests/README.md
│   ├── tools/             export, iconuri, capturi și capsule pentru magazin
│   └── docs/              ghiduri; docs/store/ are textele și imaginile pentru Steam
├── docs/                  paginile web publice (politica de confidențialitate), generate
├── legacy/                serverul Node vechi și prototipul Python; nu se mai folosesc
├── STEAM.md               ce are de făcut proprietarul până la lansare, în ordine
└── SECURITY-NOTE.md       cheia TLS scursă și cum o scoți din istoric
```

## Cum îl rulezi

1. Instalezi [Godot 4.8](https://godotengine.org/download), varianta standard, nu .NET.
2. Pornești serverul, clonat lângă acest repo. Ascultă pe `ws://localhost:8080/ws`; pentru alt
   port pui `PORT=9000` în față.

```bash
cd queens-server-go && go run ./cmd/server
```

3. În Godot: **Import** → `queens-gameplay/project.godot` → **F5**. Pentru mai mulți jucători
   pe același calculator: **Debug → Customize Run Instances…**, 2–4 instanțe.

Din linia de comandă, eventual cu alt server și alt profil:

```bash
godot --path queens-gameplay -- --server=ws://localhost:9000 --profile=doi --name=Mira
```

## Teste

```bash
GODOT=/cale/la/Godot queens-gameplay/tests/run_all.sh offline
```

Partea `online` joacă partide întregi pe un server adevărat; vezi
[tests/README.md](queens-gameplay/tests/README.md).

## Unde găsești ce

| Vrei să… | Citește |
|---|---|
| lansezi pe Steam | [STEAM.md](STEAM.md) |
| schimbi adresa serverului, versiunea, linkurile | [CONFIG.md](queens-gameplay/CONFIG.md) |
| exporți pentru desktop | `queens-gameplay/tools/export_all.sh` |
| faci build de Android sau iOS | [MOBILE-BUILD.md](queens-gameplay/docs/MOBILE-BUILD.md) |
| completezi formularele Apple și Google | [STORE-COMPLIANCE.md](queens-gameplay/docs/STORE-COMPLIANCE.md) |
| lucrezi la interfață | [UI-HOOKS.md](queens-gameplay/UI-HOOKS.md), [ART-DIRECTION.md](queens-gameplay/docs/ART-DIRECTION.md) |

## De ținut minte

- Fișierele `*.import` și `*.uid` se comit; folderul `.godot/` nu.
- Nu comite certificate sau chei (`*.pem`, `ssl/`, `.env`); sunt în `.gitignore`.
- Literele mari și mici din numele fișierelor contează pe Linux și Steam Deck.
- Un fișier luat din altă parte (font, sunet, imagine) intră în repo numai cu licența lui, în
  `queens-gameplay/licenses/` și în [LICENCES.md](queens-gameplay/docs/store/LICENCES.md).
