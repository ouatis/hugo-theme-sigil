---
title: "API contract"
slug: api
date: 2026-03-01
---

The theme's public contract is **frozen**. This page mirrors
[`docs/api.md`](https://github.com/ouatis/hugo-theme-sigil/blob/main/docs/api.md)
(the canonical source in the repository); if the two ever differ, the repo file
wins — and per the freeze policy, changes require a deprecation window anyway.

This document defines the **public contract** of the theme. Items listed here
will not be renamed or removed in any minor release; breaking changes require a
major version (1.0 → 2.0) and a deprecation window (see policy below).
Anything **not** listed here is internal and may change without notice.

## Deprecation policy

1. Renaming or re-homing a frozen item: the old name keeps working for at
   least **two minor releases** and logs a Hugo `deprecated` warning.
2. Removal of a deprecated name happens no earlier than the next **major**
   release.
3. New params are **additive** (minor releases) unless they change the meaning
   of an existing frozen param.

## Site params

### SIGIL-native

| Param | Purpose |
| --- | --- |
| `sgKicker` | Small line above the homepage title |
| `sgHomeTitle` | Hero title override (browser-tab `<title>` stays the site title) |
| `sgSealImage` | Seal image on the homepage |
| `sgReading` / `sgListening` / `sgWatching` / `sgPlaying` / `sgWriting` / `sgExploring` / `sgMotto` | Rotating status under the hero seal. Each renders an icon + i18n label item; set any subset |
| `sgMottoDate` | Optional `"MM-DD"` date (evaluated in site `timeZone` at build time); when set, `sgMotto` renders only on that date |
| `sgDaysInCage` | Status line day counter, "Day N in the Cage" (from earliest post). Opt-in |
| `sgSeriesFrom` | Points to a curation page whose body list defines a series reading order |
| `sgSeriesTab` | Tab label of the floating series panel |
| `sgSearchEmpty` | Custom empty-state text for search |
| `sgFonts` | Set to `"system"` (or `false`) to skip webfont loading and use system fonts directly |
| `sgPrerender` | Speculation Rules: prefetch + prerender same-origin pages on hover (site-level opt-in, default off; Chromium) |
| `ShowTotalWords` | Total word count next to the homepage post count. On by default |
| `ShowDefaultLanguageContent` | Non-default-language homes/archives/RSS/search list the default language's content |
| `ShowContentLanguageNote` | i18n `posts_language_note` on non-default-language homes |
| `ShowFullTextinRSS` | Full article content in RSS `<content:encoded>`. On by default; `false` keeps feeds to summaries |
| `homePageSize` | Posts per homepage page |
| `llmsTxtIntro` | Intro paragraph of the theme-generated `llms.txt` |
| `lightbox` | Enable the GLightbox image lightbox (opt-in) |
| `math` / `mermaid` | Enable KaTeX / Mermaid-syntax diagrams drawn by Pele (opt-in) |
| `fuseOpts` | Search index options, forwarded to Fuse.js |
| `giscus.*` | Giscus comments (opt-in): `repo` / `repoId` / `category` / `categoryId` are required; optional `mapping` / `strict` / `reactionsEnabled` / `emitMetadata` / `inputPosition` / `theme` / `lang` forward to the giscus script with sane defaults |

### Inherited from PaperMod

`defaultTheme`, `ShowToc`, `TocOpen`, `ShowReadingTime`, `ShowWordCount`,
`ShowBreadCrumbs`, `ShowCodeCopyButtons`, `ShowPostNavLinks`, `ShowShareButtons`,
`ShareButtons`, `CanonicalLinkText`, `ShowRssButtonInSectionTermList`,
`ShowAllPagesInArchive`, `ShowPageNums`, `disableThemeToggle`, `disableLangToggle`,
`disableScrollToTop`, `disableAnchoredHeadings`,
`hideFooter`, `hideMeta`, `hideSummary`, `hideAuthor`,
`hideArticleMeta`, `mainSections`, `DateFormat`, `env`, `robotsNoIndex`,
`label.*`, `assets.*`, `homeInfoParams.*`, `cover.*`, `images`,
`editPost.*`, `socialIcons`, `schema.*`, `analytics.*`, `footer.hideCopyright`,
`comments`.

These behave as in upstream PaperMod, with five deviations:

- `ShowToc`, `ShowReadingTime`, `ShowWordCount`, `ShowBreadCrumbs`, `ShowCodeCopyButtons`, `ShowPostNavLinks` and `hideSummary` are on by default: the theme's own `hugo.toml` sets them, so a site with no `[params]` gets the reading aids. Set one to `false` to turn it off. `TocOpen` stays off.
- `ShowReadingTime` and `ShowWordCount` count each Han or kana character as one, plus the words around them, so Chinese and Japanese posts are measured without the site setting `hasCJKLanguage`. A page with no Han or kana shows Hugo's own `.WordCount`. Reading time assumes 300 characters or 160 words a minute.
- With `DateFormat` unset, Chinese and Japanese pages print dates as `2026年1月14日` and Korean pages as `2026년 1월 14일`; other languages get Hugo's `:date_long` for the site locale. Hovering the date shows `2026-01-14`.
- `cover.alt` is also the alt text of the page's `og:image`, and every `og:image` is followed by the image's pixel size when the theme can read the file (a bundled image, or one in the site's `static/`). The site's `images` entry gets its size but no alt, since nothing says what it shows.
- With `[params.giscus]` configured, the `comments` switch renders the theme's built-in giscus block (off by default, zero requests otherwise); front matter `comments: false` opts a page out.

## Front-matter params

`hiddenInHomeList` (exclude a post from the homepage list),
`searchHidden` (exclude from the search index),
`ShowCanonicalLink` (with `canonicalURL` set, adds "Originally published at" and the source host to the post meta; `CanonicalLinkText` changes the words),
`disableReadingProgress` (no reading progress bar on this page),
`showRelated` (default true; set `false` to drop the related-posts block),
`contentLang` (BCP-47 language code for a post or page written in a non-default language; sets `lang` on `<article>`, renders an `.sg-lang-badge` in lists, archives, and post meta, and formats the post meta date, reading time, and word count in that language when it differs from the site language),
`altLangs` (list of `{lang, label, url}` maps for in-page language links and `hreflang` on single-language sites when `.IsTranslated` is false),
`robotsNoIndex`, plus standard Hugo front matter and the PaperMod
front matter family (`cover.*`, `editPost.*`, `canonicalURL`, …).

## CSS contract

- All theme-owned classes carry the **`sg-` prefix** (e.g. `sg-hero`,
  `sg-entry`, `sg-toc`, `sg-now`). These names are frozen.
- Theme CSS custom properties (`--sg-*`, such as palette inks, `--sg-text`, and
  the `--sg-step-*` type scale) are internal unless explicitly named elsewhere
  in this document; site overrides belong on frozen `sg-*` classes in
  `assets/css/extended/*.css`.
- Site-level `assets/css/extended/*.css` is concatenated **after** the theme's
  stylesheet (since v0.7.1): site rules of equal specificity always win. Do not
  add specificity hacks.
- Non-prefixed classes (`post-content`, `paginav`, `related-posts`, …) are
  inherited from PaperMod and kept for compatibility; treat them as read-mostly.

## Data contracts

- `data/analytics.json`: optional. Recognized fields: `total` (int),
  `since` (YYYY-MM-DD), `days` (map, renders the footer sparkline).
- `data/fonts.json`: optional. Emitted by `scripts/build-fonts.py --data-file`;
  lists `css` (hashed font stylesheet path under `static/`) and `preload`
  (`woff2` paths to preload).
- Output formats shipped by the theme: `LLMSTXT` (`/llms.txt`),
  `LLMSFULL` (`/llms-full.txt`), `JSONFeed` (`/feed.json`),
  search index (`index.json`). All opt-in via `outputs.home`.

## Extension points

- Partials a site may override by shadowing: `extend_head.html`,
  `extend_footer.html`, `post_meta.html`, `author.html`,
  `comments.html` (built-in giscus; shadow it for any other comment system).
  Core theme head hooks and fonts live in `sigil_head.html` and `fonts.html`,
  so shadowing `extend_head.html` does not require copying theme scripts.
- `layouts/shortcodes/` — the public shortcode contract consists of:
  - SIGIL shortcodes: `{{</* volume-shelf */>}}`, `{{</* page-anatomy */>}}`,
    and `{{</* tbd */>}}` (renders `<span class="sg-tbd">` for unwritten entries
    inside `sgSeriesFrom` curation lists).
  - PaperMod compatibility shortcodes (read-mostly): `collapse`, `figure`,
    `inTextImg`, `ltr`, `rtl`, and `rawhtml`.
  - Site-specific custom shortcodes (such as `zerthimon`-style shortcodes)
    belong to the site, not the theme; any unlisted shortcode file is internal.
- i18n keys: adding keys is additive; renaming a key is a breaking change.

### Optional project figures

`assets/css/components/project-figures.css` styles an illustrated index using
`sg-index--illustrated`, `sg-index__figure`, and `sg-project-figure`. A site owns
its project data, shortcode, and inline SVGs; explicitly load this stylesheet
only on the pages using them. It uses the host palette, needs no JavaScript,
and respects keyboard focus and reduced motion. The plain index is unchanged.

`sg-index__links` styles the explicit GitHub / Obsidian-directory link row under each card description (2026-10-25).

Anatomy-style shading tones (2026-10-24): `sg-figure__lo` (base, feet),
`sg-figure__mid` (structure), `sg-figure__hi` (the subject), `sg-figure__lit`
(the one accent to watch), `sg-figure__faint` (grooves, inset outlines),
`sg-figure__cable-lit` (a lit patch cable), plus the original
`sg-figure__{top,side,end,metal,paper,ink,accent,rule,print,metal-line,cable,
wheel,shadow,glow,light,press-head}` classes. Figures stay static site content;
the tones only map them onto the host palette in both schemes.

### Explanatory shortcodes

- `{{</* volume-shelf */>}}` renders native links from the current page's actual
  level-two heading fragments. It preserves order and explicit IDs and does
  not imply publication or completion. Use standard (`<`, not `%`) notation.
  Spine widths reflect the summed Hugo `WordCount` of published local pages
  linked by numbered Markdown entries under each h2. Root-relative and same-host
  absolute permalinks resolve across languages; duplicates within a volume count
  once. Placeholders, drafts, future/expired pages, external links, and other
  shelf pages do not count. Fenced examples are ignored. Unresolvable catalogues
  keep equal-width spines. The bounded scale shows relative content, not page
  count or completion; title text exposes approximate counts, refreshed at build.
- `{{</* page-anatomy */>}}` is a five-part article-page schematic. Buttons select
  a part, the checkbox separates the parts, and Escape closes it. Without JS,
  the drawing and all descriptions remain visible. Reduced motion removes
  transitions without disabling the controls.

Assets are loaded only on pages using these shortcodes via `partials/figures/assets.html`
(called automatically from `sigil_head.html`, so sites shadowing `extend_head.html`
inherit it without duplicating calls). The shelf needs
no JS; only the page diagram loads the small `page-anatomy.js` module.
The figures use the host palette and English, Chinese, and Japanese labels,
with an English fallback elsewhere. They are diagrams, not screenshots.

## Machine surfaces

`AGENTS.md` (repo-level maintainer notes) and `scripts/check.sh` (one-shot
verification) are addressed to AI agents and CI; their *behavior* is part of
the contract, their wording is not.
