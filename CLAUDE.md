# Queens client: notes for agents

The game is in `queens-gameplay/` (Godot 4). Start with
[README.md](README.md), [CONFIG.md](queens-gameplay/CONFIG.md) and
[tests/README.md](queens-gameplay/tests/README.md). Several sessions work in
parallel: use a git worktree of your own.

## Waiting on Simone: tell the dashboard

When you are blocked on Simone, need a decision, or find something only the
owner can do (an account, a payment, a store page, art, a merge), say it in
chat **and** send it to the private dashboard, from Simone's Mac:

```bash
~/.config/dashboard/report queens action medium 'Alege bundle ID-ul jocului' \
  --body 'De ce, apoi pasul exact.' --url 'https://…' \
  --source 'queens' --fingerprint 'app-identity'
```

- `action` for something to do, `error` for a technical failure. Severity:
  `critical` (only for something broken in production now), `high`, `medium`
  or `low`.
- Title in Romanian, short, saying what to do. The why and the exact next step
  go in `--body`.
- Always pass a `--fingerprint` that names the problem (`pr-queens-44`,
  `steam-store-page`), without dates or counters. The same fingerprint updates
  the existing item instead of adding one.
- Check first that it is still true. No progress reports. Only Simone marks
  items as resolved.
- Put texts in **single quotes**: in double quotes the shell runs `$(…)` and
  backticks, and could send a secret.
- Never print, copy, log or commit `~/.config/dashboard/queens.token`. This
  repository is public.
- Do not add reporting to the game itself: a key inside a shipped game can be
  extracted. Only the server reports its own faults.
