#!/usr/bin/env python3
"""Build one static page per mod, an all-mods list and the sitemap.

Search engines can't see the mods on the home page, because they load by
script. These plain pages give every mod its own address and title.

To refresh after a mod changes: update tools/mods.json (same fields as the
site's "mods" table), then run from the repo root:
    python3 tools/build_mod_pages.py
"""
import html, json, os, re

SITE = "https://www.keenobedrockmods.com"
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "mods")
TODAY = "2026-12-31"

STATIC_PAGES = ["", "guides.html", "about.html", "help.html", "privacy.html", "terms.html",
                "guide-what-are-addons.html", "guide-install-addons.html", "guide-backup-worlds.html",
                "guide-fix-addon-problems.html", "guide-download-safely.html"]

STYLE = """:root{--bg:#161d38;--panel:#202a52;--ink:#eef0f8;--muted:#a9b2d6;--gold:#f2b632;--edge:#0b1024;--head:'Press Start 2P',monospace;--body:'Barlow',system-ui,sans-serif}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--ink);font:17px/1.7 var(--body)}
a{color:var(--gold)}
.wrap{max-width:780px;margin:0 auto;padding:0 20px}
header{background:var(--panel);border-bottom:3px solid var(--edge);padding:14px 0}
header a{font-family:var(--head);font-size:13px;color:var(--ink);text-decoration:none}
h1{font-family:var(--head);font-size:clamp(18px,3.4vw,26px);line-height:1.5;margin:36px 0 8px;font-weight:400}
h2{font-family:var(--head);font-size:13px;line-height:1.6;margin:34px 0 10px;color:var(--gold);font-weight:400}
p,li{color:var(--muted)}
li{margin:6px 0}
.sub{color:var(--muted);font-size:15px;margin:0 0 6px}
.cats{display:flex;flex-wrap:wrap;gap:8px;margin:10px 0 0;padding:0;list-style:none}
.cats li{background:var(--panel);border:2px solid var(--edge);padding:2px 10px;font-size:14px;margin:0}
.cta{background:var(--panel);border:3px solid var(--edge);box-shadow:4px 4px 0 var(--edge);padding:16px 20px;margin:26px 0}
.cta a.b{display:inline-block;background:var(--gold);color:#241a00;font-weight:600;text-decoration:none;padding:8px 16px;border:3px solid var(--edge);box-shadow:3px 3px 0 var(--edge);margin:6px 10px 0 0}
table{border-collapse:collapse;width:100%;margin:8px 0}
td{border-bottom:1px solid var(--edge);padding:6px 4px;color:var(--muted)}
td:first-child{color:var(--ink);width:45%}
.list h3,main h3{font-family:var(--head);font-size:12px;line-height:1.7;margin:22px 0 4px;font-weight:400}
.list p{margin:0 0 6px}
nav.top{display:flex;gap:18px;flex-wrap:wrap;margin-top:8px}
nav.top a{color:var(--muted);font-size:15px;text-decoration:none}
nav.top a:hover{color:var(--gold)}
footer{margin:48px 0 40px;font-size:14px;color:var(--muted)}"""

HEADER = ('<header><div class="wrap"><a href="/">&larr; Keeno Bedrock Mods</a><nav class="top">'
          '<a href="/mods/">All mods</a><a href="/guides.html">Guides</a><a href="/about.html">About</a>'
          '<a href="/help.html">Install help</a></nav></div></header>')

FOOTER = ('<footer><a href="/">Home</a> · <a href="/mods/">All mods</a> · <a href="/guides.html">Guides</a> · '
          '<a href="/about.html">About</a> · <a href="/privacy.html">Privacy Policy</a> · '
          '<a href="/terms.html">Terms &amp; Takedowns</a> · <a href="/help.html">Install guide &amp; FAQ</a> · '
          '<a href="/index.html#privacy-settings">Privacy settings</a><br>'
          'Not an official Minecraft product. Not approved by or associated with Mojang or Microsoft.</footer>')


def slug(name):
    return re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")


def esc(s):
    return html.escape(s or "", quote=True)


def summary(desc, limit=155):
    first = re.split(r"\n\s*\n", desc.strip())[0].replace("\n", " ").strip()
    if len(first) <= limit:
        return first
    cut = first[:limit].rsplit(" ", 1)[0].rstrip(",;:")
    return cut + "…"


def desc_html(desc):
    out, items = [], []
    def flush():
        if items:
            out.append("<ul>" + "".join(f"<li>{esc(i)}</li>" for i in items) + "</ul>")
            items.clear()
    para = []
    def flush_para():
        if para:
            out.append("<p>" + esc(" ".join(para)) + "</p>")
            para.clear()
    lines = desc.split("\n")
    for n, line in enumerate(lines):
        t = line.strip()
        nxt = lines[n + 1].strip() if n + 1 < len(lines) else ""
        if t.startswith("- "):
            flush_para(); items.append(t[2:])
        elif n > 0 and re.match(r"^[A-Z][^:.]{2,30}: ", t):
            flush_para(); items.append(t)
        elif n > 0 and t and len(t) < 30 and not re.search(r"[.!?:,]$", t) and not nxt:
            flush_para(); flush(); out.append("<h3>" + esc(t) + "</h3>")
        elif not t:
            flush_para(); flush()
        else:
            flush(); para.append(t)
    flush_para(); flush()
    return "\n".join(out)


def head(title, description, path, extra=""):
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="description" content="{esc(description)}">
<link rel="canonical" href="{SITE}{path}">
<title>{esc(title)}</title>
<meta property="og:title" content="{esc(title)}">
<meta property="og:description" content="{esc(description)}">
<meta property="og:type" content="website">
<meta property="og:url" content="{SITE}{path}">
<meta property="og:image" content="{SITE}/og-image.png">
<meta property="og:site_name" content="Keeno Bedrock Mods">
<meta name="twitter:card" content="summary_large_image">
<meta name="theme-color" content="#161d38">
<link rel="icon" href="/favicon.svg" type="image/svg+xml">
<link href="https://fonts.googleapis.com/css2?family=Press+Start+2P&family=Barlow:wght@400;500;600&display=swap" rel="stylesheet">
<style>
{STYLE}
</style>
{extra}</head>
<body>
{HEADER}
<main class="wrap">
"""


def mod_page(m, mods):
    s = slug(m["name"])
    path = f"/mods/{s}.html"
    is_pack = m.get("kind") == "modpack"
    kind = "Modpack" if is_pack else "Add-on"
    title = f"{m['name']}: Free Minecraft Bedrock {kind} | Keeno Bedrock Mods"
    desc = summary(m["description"])
    updated = (m.get("updated_at") or m["created_at"])[:10]
    ld = {
        "@context": "https://schema.org", "@type": "SoftwareApplication",
        "name": m["name"], "applicationCategory": "GameApplication",
        "operatingSystem": "Minecraft Bedrock Edition", "softwareVersion": m["version"],
        "description": desc, "url": SITE + path, "dateModified": updated,
        "offers": {"@type": "Offer", "price": "0", "priceCurrency": "USD"},
        "publisher": {"@type": "Organization", "name": "Keeno Bedrock Mods", "url": SITE + "/"},
    }
    extra = '<script type="application/ld+json">' + json.dumps(ld, ensure_ascii=False).replace("</", "<\\/") + "</script>\n"
    dl = f"/#mod-{m['id']}"
    cats = "".join(f"<li>{esc(c)}</li>" for c in m.get("categories") or [])
    mine = set(m.get("categories") or [])
    related = [x for x in mods if x is not m and x.get("kind") != "modpack" and mine & set(x.get("categories") or [])][:4]
    rel = ""
    if related:
        rel = "<h2>More free add-ons like this</h2><ul>" + "".join(
            f'<li><a href="/mods/{slug(x["name"])}.html">{esc(x["name"])}</a>: {esc(summary(x["description"], 110))}</li>'
            for x in related) + "</ul>"
    body = f"""<h1>{esc(m['name'])}</h1>
<p class="sub">Free Minecraft Bedrock {kind.lower()} · v{esc(m['version'])} · Minecraft {esc(m.get('mc_version') or '')}</p>
<ul class="cats">{cats}</ul>
<div class="cta"><strong>Download {esc(m['name'])} for free.</strong> No account needed.<br>
<a class="b" href="{esc(dl)}">Download {esc(m['name'])}</a><a class="b" href="/guide-install-addons.html">How to install</a></div>
<h2>About {esc(m['name'])}</h2>
{desc_html(m['description'])}
<h2>Details</h2>
<table>
<tr><td>Version</td><td>v{esc(m['version'])}</td></tr>
<tr><td>Minecraft version</td><td>{esc(m.get('mc_version') or 'Not listed')}</td></tr>
<tr><td>Last updated</td><td>{updated}</td></tr>
<tr><td>Price</td><td>Free</td></tr>
</table>
<p>Back up your world before installing any add-on. If something breaks, you can report it on the <a href="{esc(dl)}">download page</a>.</p>
{rel}
{FOOTER}
</main>
</body>
</html>
"""
    return path, head(title, desc, path, extra) + body, updated


def list_page(mods):
    path = "/mods/"
    title = "All Free Minecraft Bedrock Add-ons and Modpacks | Keeno Bedrock Mods"
    desc = f"Browse all {len(mods)} free Minecraft Bedrock add-ons and modpacks from Keeno Bedrock Mods. No account needed to download."
    rows = []
    for m in sorted(mods, key=lambda x: (x.get("kind") != "modpack", x["name"].lower())):
        kind = "Modpack" if m.get("kind") == "modpack" else "Add-on"
        rows.append(f'<h3><a href="/mods/{slug(m["name"])}.html">{esc(m["name"])}</a></h3>'
                    f'<p>{kind} · v{esc(m["version"])} · {esc(summary(m["description"], 140))}</p>')
    body = f"""<h1>All free Minecraft Bedrock add-ons</h1>
<p>Every add-on and modpack on Keeno Bedrock Mods is free to download, and no account is needed. Pick one to read what it adds and download it.</p>
<div class="list">
{chr(10).join(rows)}
</div>
{FOOTER}
</main>
</body>
</html>
"""
    return path, head(title, desc, path) + body


def main():
    with open(os.path.join(ROOT, "tools", "mods.json"), encoding="utf-8") as f:
        mods = json.load(f)
    os.makedirs(OUT, exist_ok=True)
    entries = [(SITE + "/" + p, TODAY) for p in STATIC_PAGES]
    path, page = list_page(mods)
    with open(os.path.join(OUT, "index.html"), "w", encoding="utf-8") as f:
        f.write(page)
    entries.append((SITE + path, TODAY))
    for m in mods:
        path, page, updated = mod_page(m, mods)
        with open(os.path.join(ROOT, path.lstrip("/")), "w", encoding="utf-8") as f:
            f.write(page)
        entries.append((SITE + path, updated))
    xml = ['<?xml version="1.0" encoding="UTF-8"?>',
           '<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">']
    xml += [f"  <url><loc>{u}</loc><lastmod>{d}</lastmod></url>" for u, d in entries]
    xml.append("</urlset>")
    with open(os.path.join(ROOT, "sitemap.xml"), "w", encoding="utf-8") as f:
        f.write("\n".join(xml) + "\n")
    print(f"Wrote {len(mods)} mod pages, the all-mods list and {len(entries)} sitemap entries.")


if __name__ == "__main__":
    main()
