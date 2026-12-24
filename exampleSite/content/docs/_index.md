---
title: "Documentation"
slug: docs
categories: []
---

# Documentation

Everything you need to make SIGIL your own. This page is the map; the
[configuration examples](../config-example/) are the copy-paste starting points,
and the [API contract](../api/) is the frozen reference. Requirements and
installation are in the
[README](https://github.com/ouatis/hugo-theme-sigil#install).

{{< page-anatomy >}}

## Getting Started

SIGIL runs on Hugo ≥ 0.166, either edition (from 0.170.0 Hugo ships only one),
with no build step. Set your
`baseURL`, pick a `[params]` block from the examples, and write posts in
Markdown. Out of the box you get Latin typography, sidenotes, search, and
dark mode; CJK needs the optional font subset
(`python3 scripts/build-fonts.py corpus`) if you want it to render in real Plex
rather than the system fallback.

## Writing with the features

Each feature is opt-in per page, so nothing loads unless a post asks for it.
In a post's front matter:

```toml
math    = true   # KaTeX for $$...$$, \[...\], and \(...\)
mermaid = true   # Mermaid diagrams from ```mermaid blocks
lightbox = true  # click-to-enlarge images
```

- **Sidenotes** — write a footnote `[^1]` and define it `[^1]: note text`.
  On wide screens it floats to the margin; on narrow screens it collects at
  the end. Same Markdown, no theme-specific syntax.
- **Multilingual** — give translations the same logical path (such as
  `post.md` and `post.zh-cn.md`, using `slug` for localized URLs); the language
  switcher jumps to the matching post. Pages without a translation fall back
  to that language's home. Right-to-left languages (Arabic, Persian, Hebrew,
  Central Kurdish) mirror the whole layout — sidenotes, the floating TOC,
  arrows — when the language declares `direction = "rtl"` in your site config.
- **Fonts** — `latin` (default, clean checkout), `corpus` (demo SC + JP subsets, ~180 KB worst page),
  or `full` (complete SC + JP, ~3 MB). Set `sgFonts = "system"` to disable webfonts altogether. Pick per site, not per page.

The [typography sample](../posts/typography/) shows all of this on one page —
read it to see the result before writing your own.

## Configuration

Use the [configuration examples](../config-example/) as the copy-paste starting
point. The [API contract](../api/) is the complete reference; the sections below
cover the choices most sites make first.

### Configure by task

| I want to… | Set | Scope |
| --- | --- | --- |
| Show a line above the homepage title | `sgKicker` | site |
| Change the homepage title or seal | `sgHomeTitle` / `sgSealImage` | site |
| Rotate a status line (or date-gate a motto) | any `sgReading` / `sgListening` / `sgWatching` / `sgPlaying` / `sgWriting` / `sgExploring` / `sgMotto` (+ `sgMottoDate = "MM-DD"`) | site |
| Limit the homepage or add a series panel | `homePageSize` / `sgSeriesFrom` | site |
| Keep RSS to summaries | `ShowFullTextinRSS = false` | site |
| Turn off a reading aid | `ShowToc` / `ShowReadingTime` / `ShowWordCount` / `ShowBreadCrumbs` / `ShowCodeCopyButtons` / `ShowPostNavLinks` set to `false` | page or site |
| Add an index for agents | `LLMSTXT` and optionally `LLMSFULL` in `[outputs] home` | site |
| Set the share image for pages without their own | `images = ["og-card.png"]` | site |
| Add maths, diagrams, or a lightbox | `math` / `mermaid` / `lightbox` | page or site |
| Format a post's date and reading time in another language | `contentLang` | page |
| Hide a page from the home list or search | `hiddenInHomeList` / `searchHidden` | page |
| Turn off related posts or comments | `showRelated: false` / `comments: false` | page |

### Essential site block

Common PaperMod options work as usual. This is the smallest useful SIGIL
block; omit the homepage lines you do not need:

```toml
[params]
  mainSections = ["posts"]
  sgKicker = "A Hugo theme"
  sgHomeTitle = "SIGIL"
  sgSealImage = "/images/seal.png"
  homePageSize = 10

  # Any subset; rotates every 6s and honours prefers-reduced-motion
  sgReading = "The Book of Disquiet"
  sgPlaying = "Disco Elysium"
  sgMotto = "Ink, paper, and everything in threes."

# Search needs JSON output and a search page
[outputs]
  home = ["HTML", "RSS", "JSON", "JSONFeed", "LLMSTXT", "LLMSFULL"]

[params.fuseOpts]
  isCaseSensitive = false
  shouldSort = true
  minMatchCharLength = 2
  keys = ["title", "summary", "content"]

# Tufte sidenotes need raw HTML in Markdown
[markup.goldmark.renderer]
  unsafe = true

# Inline \(...\) math needs passthrough (`enable`, not `enabled`)
[markup.goldmark.extensions.passthrough]
  enable = true
  [markup.goldmark.extensions.passthrough.delimiters]
    inline = [['\(', '\)']]
    block = [['$$', '$$'], ['\[', '\]']]
```

### Machine-readable output

Add `LLMSTXT` for a page and post index and `LLMSFULL` for the same header
followed by every post's full text. Keep `JSON` in the same output list when
the client-side search page is enabled. The key-pages section finds About,
Archives, taxonomies, and RSS automatically; override
`layouts/home.llmstxt.txt` when you need to curate it.

Front-matter switches include `hiddenInHomeList`, `searchHidden`,
`showRelated: false`, and `comments: false`. See the [API contract](../api/) for
inherited PaperMod options and the complete SIGIL surface.

## Fonts and performance

The theme ships a Latin subset (Regular, Italic, Bold, BoldItalic, single merged
stylesheet — zero `@import` waterfall) and works without a font build. Set
`sgFonts = "system"` in `[params]` to skip webfont requests completely, or run
`python3 scripts/build-fonts.py corpus` when CJK should render in IBM Plex with
bold-only headings and metric-adjusted fallbacks. `full` provides complete
SC + JP coverage and is about 3 MB on a text-heavy page.

On the minified demo build, HTML plus CSS stays under 100 KB and JavaScript is
not loaded from an external runtime. Optional assets load only when requested:
search is about 18 KB, KaTeX about 300 KB plus fonts, GLightbox about 70 KB,
and the diagram renderer about 275 KB gzipped.
The densest demo page loads about 180 KB of bundled fonts in English/Chinese
and 120 KB in Japanese; the CI budget is 400 KB.

## API Reference

The theme's public contract is frozen — listed parameters will
not be renamed or removed without a deprecation window. The
[API contract](../api/) lists every site param, front-matter param, CSS hook,
and extension point. Treat anything not listed there as internal, and safe to
change without notice.

## Recipes

Common builds on top of the theme — every one uses a mechanism that ships
today, nothing to install:

- **Shadow a partial.** Create `layouts/partials/extend_post_content.html` in
  your site; whatever it renders appears after every article's body — a
  colophon, a series CTA, a license line. `extend_head.html` and
  `extend_footer.html` work the same way.
- **Site-level styles.** Any rule in `assets/css/extended/*.css` of your site
  loads after the theme and wins ties — restyle rules, quiet the chrome, retune
  the palette without forking.
- **Fonts in CI.** Call the reusable workflow
  (`ouatis/hugo-theme-sigil/.github/workflows/fonts.yml@v1.0.0`, `mode` / `langs` / `hash` inputs) and the
  font subsets plus `data/fonts.json` arrive as an artifact for your site.
- **A series.** Point `sgSeriesFrom` at a curation page whose body list defines
  the reading order; the floating panel appears on every member post.
- **Built-in shortcodes.** Use `volume-shelf` for curated volume links,
  `page-anatomy` for the interactive page schematic above, and `tbd` for muted
  unwritten-entry markers (details in the [API contract](../api/)).
- **Per-page opt-ins.** `math`, `mermaid`, `lightbox`, `showRelated`,
  `hiddenInHomeList` — each page loads only what it asks for.
