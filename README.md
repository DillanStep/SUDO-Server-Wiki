# SUDO-Server-Wiki

Wiki For Sudo DayZ Servers.

DocFX site for the SUDO DayZ servers, published to GitHub Pages.

**The GitHub wiki is the source of truth.** This repo holds the theme, the
landing page, the changelog and the build pipeline. It does not hold a copy of
the wiki content, because a second copy would immediately start drifting.

```
wiki (edit here)  ->  Import-Wiki.ps1  ->  docs/*.md  ->  docfx  ->  _site  ->  Pages
```

Editing any page at
[SUDO-Server-Wiki/wiki](https://github.com/DillanStep/SUDO-Server-Wiki/wiki)
fires a `gollum` event, which triggers the workflow, which rebuilds and
redeploys. No manual step.

---

## Layout

| Path | Committed? | What it is |
|---|---|---|
| `index.md` | yes | Landing page (hero, server board, card grid) |
| `articles/` | yes | Hand-written pages that aren't wiki reference material |
| `templates/sudo/` | yes | Theme layered on DocFX's `modern` template |
| `images/` | yes | Logo and favicon |
| `tools/Import-Wiki.ps1` | yes | Wiki to Markdown converter |
| `docfx.json` | yes | Build config |
| `docs/` | **no** | Generated from the wiki on every build |
| `_site/` | **no** | Build output |

---

## Running it locally

Needs the .NET SDK and PowerShell 7 (`pwsh`).

```bash
dotnet tool install -g docfx
```

Pull the wiki down and convert it:

```bash
pwsh tools/Import-Wiki.ps1
```

Build and serve on <http://localhost:8080>:

```bash
docfx docfx.json --serve
```

Rebuild after changing the theme or landing page:

```bash
docfx docfx.json
```

---

## First-time GitHub setup

1. Push this repo to `DillanStep/SUDO-Server-Wiki` (the same repo the wiki hangs
   off, so the `gollum` trigger fires).
2. **Settings → Pages → Build and deployment → Source: GitHub Actions.**
   Do not pick "Deploy from a branch" — the site is built, not committed.
3. Push to `main`, or run the workflow manually from the Actions tab.
4. The site lands at <https://dillanstep.github.io/SUDO-Server-Wiki/>.

### Custom domain

Drop a `CNAME` file containing the bare domain in the repo root. It is already
in the resource list in `docfx.json`, so it will be copied into `_site`.

---

## What the importer fixes

GitHub wikis are forgiving in ways that static hosting is not. The importer
normalises the differences rather than requiring the wiki to be edited:

- **Case sensitivity.** Wikis resolve `mission-systems-loot` to a page named
  `Mission-Systems-Loot.md`. GitHub Pages will not. Every filename is
  slugified to lowercase-kebab and every link rewritten to match.
- **Double extensions.** The generated price pages are named
  `Weapons_Prices.md.md`. These become `weapons-prices.md`.
- **Bare wiki links.** `[Server Details](Server-Details)` becomes
  `[Server Details](server-details.md)`.
- **Missing pages.** Pages linked from `_Sidebar.md` that were never written get
  a clearly-marked placeholder so the nav never dead-ends. They are listed at
  the top of `Import-Wiki.ps1` in `$Stubs`; delete an entry once the real wiki
  page exists.
- **Renamed pages.** `$Aliases` maps an old link target to its new slug.
- **Duplicate titles.** Two wiki pages sharing an `# H1` would produce two
  identical sidebar entries, so collisions fall back to the slug.
- **Malformed links.** Anything unsalvageable is converted to plain text and
  reported in the build log rather than shipped as a dead link.

The nav order comes from the wiki's own `_Sidebar.md`, so the sidebar is edited
in the wiki, not here. Any page the sidebar doesn't mention still gets placed —
price pages under *Trader Pricing*, everything else under *Other Pages*.

---

## Known gaps

These are linked from the wiki but have no content yet. They currently render as
placeholders:

- Mod Pack Details
- Travelling Trader
- 3D Printer
- Planes (price list)

`market-pricing.md` also links to `# DayZ Server Configuration.md`, which is not
a valid page name. The importer strips that link and logs it.
