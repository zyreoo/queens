#!/usr/bin/env python3
"""Make the public web pages (privacy policy, deletion requests) for GitHub Pages.

    python3 tools/make_site.py                 # rebuild ../docs/*.html from docs/*.md
    python3 tools/make_site.py --check         # fail if a page is out of date or a blank is left
    python3 tools/make_site.py --name "..." --country "..." --email "..." \\
                               --age 13 --logs "7 days"
                                               # fill in the owner's facts, then rebuild

The facts go into every file that has a [BLANK] for them, the in-game credits
included; give all of them at once or a few at a time. While a blank is left, the pages say DRAFT in red at the top and ask search
engines to stay away, so a page published too early cannot pass for the real one.
No dependencies.
"""
import argparse
import datetime
import html
import os
import re
import sys

PAGES = {"PRIVACY-POLICY.md": "privacy.html", "DELETE-DATA.md": "delete-data.html", "SITE-INDEX.md": "index.html"}
SOURCES = [f"docs/{name}" for name in PAGES]
WITH_BLANKS = SOURCES + ["licenses/CREDITS.txt"]
OUT = "../docs"
BLANK = re.compile(r"\[[A-Z][A-Z ]+\]")

STYLE = """
:root { color-scheme: light dark; --bg: #fbf7ee; --ink: #1b1620; --muted: #655d50; --line: #d8cdb4; --link: #8e1022; }
@media (prefers-color-scheme: dark) { :root { --bg: #14121a; --ink: #f3ead3; --muted: #a89f8a; --line: #3b3644; --link: #f2c96b; } }
body { background: var(--bg); color: var(--ink); font: 17px/1.6 system-ui, sans-serif; margin: 0; padding: 0 1.25rem; }
main { max-width: 44rem; margin: 3rem auto 5rem; }
h1 { font-size: 2rem; line-height: 1.2; } h2 { font-size: 1.25rem; margin-top: 2.2rem; }
a { color: var(--link); }
.table { overflow-x: auto; } table { border-collapse: collapse; width: 100%; font-size: .95em; }
th, td { text-align: left; vertical-align: top; padding: .55rem .7rem; border-bottom: 1px solid var(--line); }
th { color: var(--muted); font-weight: 600; }
mark { background: #ffd54a; color: #000; padding: 0 .2em; }
.draft { background: #b5231f; color: #fff; padding: .7rem 1rem; border-radius: 6px; }
"""


def inline(text):
    text = html.escape(text, quote=False)
    text = re.sub(r"\[([^\]]+)\]\(([^)]+)\)", r'<a href="\2">\1</a>', text)
    text = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", text)
    text = re.sub(r"`(.+?)`", r"<code>\1</code>", text)
    text = re.sub(r"(?<![\w.@])([\w.+-]+@[\w-]+\.[\w.-]*\w)", r'<a href="mailto:\1">\1</a>', text)
    return BLANK.sub(lambda m: f"<mark>{m.group(0)}</mark>", text)


def render(md):
    """The Markdown these pages use: headings, paragraphs, lists, one-line-per-row tables."""
    md = re.sub(r"<!--.*?-->", "", md, flags=re.S)
    out = []
    for block in re.split(r"\n\s*\n", md.strip()):
        lines = block.split("\n")
        first = lines[0]
        if first.startswith("#"):
            level = len(first) - len(first.lstrip("#"))
            out.append(f"<h{level}>{inline(first[level:].strip())}</h{level}>")
            if lines[1:]:
                out.append(f"<p>{inline(' '.join(lines[1:]))}</p>")
        elif first.startswith("|"):
            rows = [[c.strip() for c in line.strip().strip("|").split("|")] for line in lines]
            head = "".join(f"<th>{inline(c)}</th>" for c in rows[0])
            body = "".join("<tr>" + "".join(f"<td>{inline(c)}</td>" for c in r) + "</tr>\n" for r in rows[2:])
            out.append(f'<div class="table"><table><thead><tr>{head}</tr></thead>\n<tbody>\n{body}</tbody></table></div>')
        elif re.match(r"(- |\d+\. )", first):
            items = []
            for line in lines:
                if re.match(r"(- |\d+\. )", line):
                    items.append(re.sub(r"^(- |\d+\. )", "", line))
                else:
                    items[-1] += " " + line.strip()
            tag = "ul" if first.startswith("- ") else "ol"
            out.append(f"<{tag}>" + "".join(f"\n<li>{inline(i)}</li>" for i in items) + f"\n</{tag}>")
        else:
            out.append(f"<p>{inline(' '.join(lines))}</p>")
    return "\n".join(out)


def page(source):
    md = open(source, encoding="utf-8").read()
    title = re.search(r"^# (.+)$", md, re.M).group(1)
    draft = bool(BLANK.search(re.sub(r"<!--.*?-->", "", md, flags=re.S)))
    robots = '<meta name="robots" content="noindex">\n' if draft else ""
    banner = '<p class="draft">DRAFT. This page is not in force yet: the marked words still have to be filled in.</p>\n' if draft else ""
    return f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
{robots}<title>{html.escape(title)}</title>
<style>{STYLE}</style>
</head>
<body>
<main>
{banner}{render(md)}
</main>
</body>
</html>
"""


def blanks():
    found = {}
    for path in WITH_BLANKS:
        text = re.sub(r"<!--.*?-->", "", open(path, encoding="utf-8").read(), flags=re.S)
        for b in BLANK.findall(text):
            found.setdefault(b, set()).add(path)
    return found


def fill(facts):
    for path in WITH_BLANKS:
        text = new = open(path, encoding="utf-8").read()
        for blank, value in facts.items():
            if value:
                new = new.replace(blank, value)
        if new != text:
            open(path, "w", encoding="utf-8").write(new)
            print("filled in", path)


def main():
    os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--check", action="store_true")
    ap.add_argument("--name", help="developer or company name, as players should see it")
    ap.add_argument("--country")
    ap.add_argument("--email", help="public contact address")
    ap.add_argument("--age", help="the game is not directed at children under this age")
    ap.add_argument("--logs", help='how long the host keeps the server log, e.g. "7 days"')
    a = ap.parse_args()

    if a.check:
        stale = [p for s, p in PAGES.items()
                 if not os.path.exists(f"{OUT}/{p}") or open(f"{OUT}/{p}", encoding="utf-8").read() != page(f"docs/{s}")]
        for p in stale:
            print(f"docs/{p} is out of date: run tools/make_site.py")
        for b, where in sorted(blanks().items()):
            print(f"{b} is not filled in: {', '.join(sorted(where))}")
        sys.exit(1 if stale or blanks() else 0)

    facts = {"[DEVELOPER NAME]": a.name, "[COUNTRY]": a.country, "[CONTACT EMAIL]": a.email,
             "[AGE]": a.age, "[LOG RETENTION]": a.logs}
    fill(facts)
    if set(blanks()) == {"[DATE]"}:  # the policy is dated on the day its last fact arrives
        fill({"[DATE]": datetime.date.today().strftime("%-d %B %Y")})

    os.makedirs(OUT, exist_ok=True)
    open(f"{OUT}/.nojekyll", "w").close()  # plain files, nothing to build
    for source, name in PAGES.items():
        with open(f"{OUT}/{name}", "w", encoding="utf-8") as f:
            f.write(page(f"docs/{source}"))
        print("wrote", os.path.normpath(f"docs/{name}"))
    for b, where in sorted(blanks().items()):
        print(f"still blank: {b} in {', '.join(sorted(where))}")


if __name__ == "__main__":
    main()
