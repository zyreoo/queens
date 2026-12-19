# Notă de securitate: cheia TLS publicată

## Ce s-a întâmplat

`queens-server/ssl/key.pem` (cheie privată TLS) și `queens-server/ssl/cert.pem` au fost
comise în repo-ul public `zyreoo/queens`. Certificatul este self-signed
(`O=Hack Club, L=Dej`), valabil 21 mai 2025 – 21 mai 2026, deci deja expirat.

Aceleași fișiere sunt publicate și în repo-ul public **`zyreoo/queens-server-host`**
(folderul `ssl/`, verificat pe 19 dec 2026), vechiul repo de deploy al serverului Node.

Fișierele au fost scoase din tree și `*.pem`, `*.key`, `ssl/` sunt acum în `.gitignore`,
dar **ele rămân în istoricul git** și în orice clonă/fork făcută până acum.
Trebuie considerate compromise.

## Pași pentru tine (manual)

### 1. Revocă / înlocuiește certificatul

- Dacă perechea `key.pem`/`cert.pem` a fost folosită pe vreun server (ex. hostul vechi
  `queens-server-host` sau pe Hack Club Nest), oprește-o acolo și șterge fișierele de pe server.
- Certificatul e self-signed, deci nu există o autoritate la care să-l revoci: ajunge să nu-l mai folosești.
  Dacă aceeași cheie a fost refolosită pentru un certificat emis de o CA (Let's Encrypt etc.),
  revocă-l: `certbot revoke --cert-path /etc/letsencrypt/live/<domeniu>/cert.pem`.
- Pentru serverul Go nou, nu comite certificate. Folosește un reverse proxy cu TLS automat
  (Caddy, Cloudflare, Fly.io/Render) sau Let's Encrypt pe server. Pentru dezvoltare locală:

  ```bash
  mkdir -p ssl && openssl req -x509 -newkey rsa:2048 -nodes -days 365 -keyout ssl/key.pem -out ssl/cert.pem -subj "/CN=localhost"
  ```

  (`ssl/` e ignorat de git.)

### 2. Purjează fișierele din istoric

Fă asta **după** ce toate branch-urile active (client-rewrite, steam-prep, repo-cleanup etc.)
sunt merge-uite sau salvate, pentru că rescrierea istoricului schimbă toate hash-urile
și worktree-urile vechi nu se vor mai putea merge-ui curat.

```bash
brew install git-filter-repo
```

Lucrează pe o clonă proaspătă (nu pe folderul din iCloud):

```bash
git clone --mirror https://github.com/zyreoo/queens.git ~/queens-purge.git
```

```bash
cd ~/queens-purge.git && git filter-repo --invert-paths --path queens-server/ssl/key.pem --path queens-server/ssl/cert.pem
```

`git filter-repo` șterge remote-ul `origin` după rescriere, așa că îl adaugi înapoi
și împingi branch-urile și tag-urile (nu `--mirror`: GitHub refuză `refs/pull/*`):

```bash
git remote add origin https://github.com/zyreoo/queens.git
```

```bash
git push --force --all origin && git push --force --tags origin
```

Apoi:

- Pe fiecare clonă locală: `git fetch --all` și `git reset --hard origin/main`
  (sau mai simplu: re-clonează). Worktree-urile vechi se șterg și se recreează.
- Verifică că nu a rămas nimic: `git log --all --oneline -- queens-server/ssl/` trebuie să nu afișeze nimic.
- GitHub păstrează în cache commit-urile vechi accesibile după hash și în fork-uri.
  Dacă vrei ștergere completă, deschide un tichet la GitHub Support
  („Remove cached views / sensitive data”) cu lista hash-urilor afectate.

### 3. Repo-ul vechi `zyreoo/queens-server-host`

Serverul Node e abandonat, deci cea mai simplă variantă e să faci repo-ul privat sau să-l ștergi
(GitHub → Settings → Danger Zone). Dacă vrei să-l păstrezi public, repetă pasul 2 pe el cu
`--path ssl/key.pem --path ssl/cert.pem`.

### 4. Verificare rapidă după

```bash
git ls-files | grep -E '\.(pem|key)$'
```

Nu trebuie să afișeze nimic.
