# Queens

Queens e un joc de cărți multiplayer (2–4 jucători). Fiecare jucător primește 4 cărți cu fața în jos,
vede la început doar 2 dintre ele și încearcă, schimbând cărți pe parcursul turelor, să ajungă la
cât mai puține puncte. Cine crede că are cel mai mic scor strigă **QUEENS** și se numără punctele.
Regulile complete sunt în `RULES.md` din repo-ul serverului.

Clientul e făcut în **Godot 4.4**, iar serverul (autoritar, WebSocket) e scris în **Go**.

## Structura repo-ului

```
queens/
├── queens-gameplay/        clientul Godot 4.4 (deschide project.godot)
│   ├── scenes/             main.tscn (scena principală), card.tscn, Player.tscn
│   ├── scripts/            logica clientului (GDScript)
│   ├── good_cards/         texturile cărților („Clubs 1.png” … „Spades 13.png”)
│   ├── assets/             spatele cărții, fontul m6x11
│   └── RoomState.gd        autoload
├── legacy/
│   ├── queens-server-node/ serverul Node/Express vechi, abandonat (doar referință)
│   └── prototype-python/   primul prototip, în Python
├── SECURITY-NOTE.md        cheia TLS scursă și cum o scoți din istoric
└── README.md
```

## Serverul

Serverul activ e în repo-ul separat **`zyreoo/queens-server-go`** (privat).
Protocolul (mesaje WebSocket JSON) e descris acolo în `PROTOCOL.md`.

Rulare locală (clonează-l lângă acest repo):

```bash
git clone https://github.com/zyreoo/queens-server-go.git
```

```bash
cd queens-server-go && go run ./cmd/server
```

Ascultă pe `ws://localhost:8080/ws` (health check: `http://localhost:8080/health`).

`legacy/queens-server-node/` nu mai e folosit; vezi README-ul de acolo.

## Cum rulezi clientul

1. Instalează [Godot 4.4](https://godotengine.org/download) (varianta standard, nu .NET).
2. Pornește serverul Go local (vezi mai sus).
3. Deschide Godot → **Import** → alege `queens-gameplay/project.godot`.
4. Apasă **F5** (Run Project). Pentru a testa 2+ jucători pe același calculator:
   **Debug → Customize Run Instances…** și setează 2–4 instanțe.

Din linia de comandă:

```bash
godot --path queens-gameplay
```

## Note

- Fișierele `*.import` și `*.uid` se comit; folderul `.godot/` nu.
- Nu comite certificate sau chei (`*.pem`, `ssl/`, `.env`); sunt în `.gitignore`.
- Numele fișierelor contează: exporturile pe Linux / Steam Deck sunt case-sensitive,
  deci căile `res://` din cod trebuie să se potrivească exact cu numele de pe disc.
