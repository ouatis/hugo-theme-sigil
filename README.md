# SIGIL

**English** | [简体中文](README.zh-CN.md) | [日本語](README.ja.md)

*Ink, paper, and everything in threes.*

<p>
  <a href="https://ouatis.com/hugo-theme-sigil/">
    <img src="https://img.shields.io/badge/Live%20Demo→ouatis.com-1a73e8?style=flat-square" alt="Live Demo">
  </a>
  <img src="https://img.shields.io/badge/Hugo→≥0.166.0-AD3E32?style=flat-square&label=hugo&color=ad3e32" alt="Hugo ≥ 0.166.0">
  <img src="https://img.shields.io/badge/license-MIT-2F6754?style=flat-square&label=license&color=2f6754" alt="MIT License">
  <img src="https://img.shields.io/github/v/tag/ouatis/hugo-theme-sigil?style=flat-square&label=version&color=ad3e32" alt="Latest tag">
</p>

A restrained literary theme for [Hugo](https://gohugo.io/), based on
[PaperMod](https://github.com/adityatelange/hugo-PaperMod).

![SIGIL screenshot](https://raw.githubusercontent.com/ouatis/hugo-theme-sigil/main/images/screenshot.png)

**Requires [Hugo](https://gohugo.io/installation/) ≥ 0.166.0.** Either edition
works; since 0.170.0 Hugo ships only one.

> The version badge above reflects the latest **tag**; each tag
> message carries its own notes (`git tag -l -n20`).

## Core Features

- **Three-ink typesetting on old paper** — vermilion, ink-green and amber, each carrying a fixed role rather than decorating
- **Circular-reveal dark mode** via the View Transitions API — the toggle expands as an ink blot from the button, not a whole-page fade
- **Zero-config Tufte sidenotes** — at `>=1280px` footnotes are cloned into the right margin automatically; narrow screens fall back to endnotes. No shortcodes, no per-post flags
- **Cinnabar seal and a three-state status bar** — the homepage `∴` seal sits beside a rotating Reading / Playing / Motto strip (plus Listening / Watching / Writing / Exploring, all optional); it holds still under the pointer, has a pause button, and starts paused when the reader asks for less motion
- **Ghost-year archives** — years as watermarked ghosts in the margin, numbered entries counted oldest-first
- **IBM Plex built in**, with a CJK subsetting pipeline (`scripts/build-fonts.py`) that ships only the characters your corpus actually uses — reusable from CI as `ouatis/hugo-theme-sigil/.github/workflows/fonts.yml` (workflow_call, `mode` / `langs` / `hash` inputs)
- **Full-text RSS** and JSON Feed 1.1 (`/feed.json`) generated at build
- **Client-side search** (Fuse.js, vendored) with a JSON index — no external service
- **47 interface languages, right-to-left aware** — RTL sites (ar/fa/he/ckb) mirror the full layout, sidenotes and floating TOC included, via logical properties and `direction = "rtl"`
- **Opt-in per page**: KaTeX math (vendored), Mermaid diagrams (Pele engine, vendored), image lightbox (glightbox, vendored) — nothing loads on pages that don't ask
- **External-link door markers** via a render hook — host-aware, no hardcoded domains
- **`llms.txt` / `llms-full.txt`** — a machine-readable site index for AI agents
- Maintainers and agents: see [AGENTS.md](AGENTS.md) for build/verify commands and pitfalls; `scripts/check.sh` is the one-shot verification

## Install

As a git submodule:

```bash
git submodule add https://github.com/ouatis/hugo-theme-sigil themes/hugo-theme-sigil
```

```toml
# hugo.toml
theme = "hugo-theme-sigil"
```

Or as a [Hugo module](https://gohugo.io/hugo-modules/):

```bash
hugo mod init github.com/you/your-site   # skip if the site already has go.mod
```

```toml
# hugo.toml
[module]
  [[module.imports]]
    path = "github.com/ouatis/hugo-theme-sigil"
```

Preview the example site:

```bash
git clone https://github.com/ouatis/hugo-theme-sigil
cd hugo-theme-sigil/exampleSite
hugo server --themesDir ../..
```

## Configuration

The [demo documentation](https://ouatis.com/hugo-theme-sigil/docs/) is the
copy-paste guide. It covers homepage settings, search, machine-readable output,
optional page features, fonts, and measured performance.

Start with the [configuration example](https://ouatis.com/hugo-theme-sigil/config-example/),
then use the [API contract](docs/api.md) for the complete list of site
parameters, front-matter switches, CSS hooks, and extension points. The working
configuration is also in [exampleSite/hugo.toml](exampleSite/hugo.toml).

Reading aids are on by default: table of contents, reading time, word count,
breadcrumbs, code copy buttons, previous/next links, the homepage word total,
and full text in RSS. Set any of them to `false` in `[params]` to turn it off.
Heavy features are opt-in: a page that does not request math, Mermaid, or the
lightbox loads none of those assets.

Write each Chinese or Japanese paragraph on one line of Markdown. Hugo renders
a line break inside a paragraph as a space, and between two Han or kana
characters that space shows. Goldmark's `eastAsianLineBreaks` option removes
those spaces, but as of Hugo 0.167.0 it also drops the line break before a
link, bold, italic or inline code, which glues English words together, so the
demo leaves it off.

## Stability

The public contract — parameter names, `sg-*` classes, output formats, data
shapes, extension partials — is **frozen**: renames require a
deprecation window and removals wait for a major release. The full contract
and deprecation policy live in [docs/api.md](docs/api.md). Both install modes
(submodule and Hugo module) are exercised in CI.

## Translations

The 47 bundled languages are largely machine-completed. Fixes from native
speakers are very welcome — open an issue or a PR touching `i18n/*.yaml`
only; new keys land in `en` first and fall back everywhere else.

## License

MIT. See [LICENSE](LICENSE).

Based on PaperMod. Fonts: IBM Plex, SIL OFL 1.1. Icons: Phosphor Icons, MIT.
Search: Fuse.js, Apache-2.0. Math: KaTeX, MIT (vendored). Lightbox: glightbox,
MIT (vendored). Diagrams: Mermaid syntax drawn by
Pele, MIT (vendored).

## Desk Series

Part of SigiL's **Desk Series** — quiet instruments built under [Desk over panel](https://ouatis.com/2026/11/desk-over-panel/). Each tool does one job and works independently.

[Scriptorium](https://github.com/ouatis/obsidian-scriptorium) (Obsidian reading & writing theme) · [Desk Lamp](https://github.com/ouatis/obsidian-desklamp) (Obsidian focus-mode plugin) · [Faircopy](https://github.com/ouatis/obsidian-qinggao) (Obsidian CJK Markdown formatting plugin) · [Collate](https://github.com/ouatis/obsidian-bigao) (Obsidian split-view proofreading plugin) · [Skill Switchboard](https://github.com/ouatis/obsidian-skill-switchboard) (Obsidian Agent Skills sync plugin) · [All projects](https://ouatis.com/en/projects/) · [hi@ouatis.com](mailto:hi@ouatis.com)
