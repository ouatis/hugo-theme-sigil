---
title: "Configuration examples"
slug: config-example
date: 2026-02-10
---

Copy-paste starting points for `hugo.toml`. Everything shown here is part of
the [public API](https://github.com/ouatis/hugo-theme-sigil/blob/main/docs/api.md),
frozen.

## Minimal

SIGIL works with no configuration beyond the Hugo basics:

```toml
baseURL = "https://example.org/"
title = "My notebook"
theme = ["github.com/ouatis/hugo-theme-sigil"]

[params]
  mainSections = ["posts"]
```

## Hero and status

The homepage hero shows a seal, a kicker line, and an optional rotating
status (Reading / Playing / a motto). Omit what you don't want:

```toml
[params]
  sgKicker = "NOTES FROM THE DESK"
  sgHomeTitle = "My notebook"          # hero title; tab title stays site title
  sgSealImage = "avatar.png"
  sgReading = "W. G. Sebald"
  sgPlaying = "Crusader Kings III"
  # sgMotto = "A STRING OF WORDS"
  # sgMottoDate = "12-12"               # optional MM-DD: show sgMotto only on this date
  # sgDaysInCage = true                 # "Day N in the Cage", from earliest post
  homeInfoParams.content = "A few essays a year."
```

## List and reading experience

The reading aids are on by default: table of contents, reading time, word
count, breadcrumbs, code copy buttons, previous/next links, the homepage word
total, and full text in RSS. Section lists show titles without summaries, and
the narrow-screen contents box starts closed. Each commented line below flips
one of those defaults:

```toml
[params]
  homePageSize = 9          # posts per homepage page
  defaultTheme = "auto"
  # ShowToc = false         # no table of contents
  # TocOpen = true          # open the narrow-screen contents box by default
  # ShowTotalWords = false  # drop "46 posts · 218K words" next to the count
  # ShowFullTextinRSS = false  # feeds carry summaries only
  # hideSummary = false     # show summaries in section lists
```

## Search

Search is client-side over a JSON index. Keys and weights are yours to tune:

```toml
[params.fuseOpts]
  threshold = 0.4           # 0.2 loses typo tolerance for CJK; 0.4 is a good floor
  ignorelocation = true
  keys = [
    { name = "title", weight = 3 },
    { name = "category", weight = 2.5 },
    { name = "summary", weight = 2 },
    { name = "content", weight = 1 },
    { name = "link", weight = 0.5 },
  ]
```

## Machine surfaces

The theme can advertise itself to machines as well as humans:

```toml
[outputs]
  home = ["HTML", "RSS", "JSON", "LLMSTXT", "LLMSFULL", "JSONFeed"]

[params]
  llmsTxtIntro = "A slow blog about X and Y."
```

## Share image

A social preview shows the page's own image first: its `cover.image`, its
`images`, or a bundled image named feature, cover or thumbnail. Every other
page falls back to the first entry of the site's `images`; 1200×630 suits most
platforms. Leave off the leading slash, so a site served from a subpath still
links it:

```toml
[params]
  images = ["og-card.png"]   # static/og-card.png
```

After each image the theme writes its pixel size when it can read the file (a
bundled image, or one in the site's `static/`) and an alt text only from
`cover.alt`. The site's share image gets no alt, since nothing in the config
says what it shows.

`ogAutoCard` and `ogCardFont`, which drew a card per page at build time, were
deprecated in 0.15.0 and are gone in 1.0.0. A site that still wants a card per
page draws it in its own layouts.

## Series

Point `sgSeriesFrom` at a normal page whose body is an ordered list; every
post linked from that list gets series navigation and a floating panel:

```toml
[params]
  sgSeriesFrom = "/lectures/"    # a curation page you write
  sgSeriesTab = "Lectures"       # tab label
```

## Languages and right-to-left

SIGIL ships 47 interface languages. Right-to-left ones (Arabic, Persian,
Hebrew, Central Kurdish) mirror the whole layout — sidenotes, the floating
TOC, arrows — when the language declares its direction:

```toml
[languages.fa]
  label = "فارسی"
  direction = "rtl"    # Hugo ≥ 0.158; the old key was languageDirection
  weight = 3
```

Add the `[languages.xx]` block **before** adding `content/.xx.md` files: a
translation file for a language that is not configured gets folded into the
default language's own pages.

Write each Chinese or Japanese paragraph on one line. Hugo renders a line
break inside a paragraph as a space, which shows between two Han or kana
characters. Goldmark's `eastAsianLineBreaks` option (under
`[markup.goldmark.extensions.cjk]`) removes those spaces, but as of Hugo
0.167.0 it also drops the line break before a link, bold, italic or inline
code, gluing English words together, so this demo leaves it off.

## Math (KaTeX)

KaTeX loads only on pages (or sites) that set `math = true`. SIGIL registers
`$$...$$`, `\[...\]`, and `\(...\)` (single `$...$` is left untouched so dollar
signs in prose stay literal). Enable Goldmark's `passthrough` extension so
Markdown does not strip the backslashes from inline `\(...\)` — the key is
`enable`, not `enabled`:

```toml
[markup.goldmark.extensions.passthrough]
  enable = true
  [markup.goldmark.extensions.passthrough.delimiters]
    inline = [['\(', '\)']]
    block = [['$$', '$$'], ['\[', '\]']]
```

## Comments (giscus)

Off by default — zero requests until both switches are set. The `comments`
switch comes from PaperMod; `[params.giscus]` carries the widget config from
[giscus.app](https://giscus.app/setup):

```toml
[params]
  comments = true

[params.giscus]
  repo = "you/your-repo"        # public repo with Discussions enabled
  repoId = "R_..."              # both IDs from giscus.app/setup
  category = "Announcements"
  categoryId = "DIC_..."
  # mapping = "pathname"        # pathname | url | title | og:title | number
  # theme = "light"             # light | dark | a custom CSS URL; light/dark follow the site toggle
  # lang = "en"                 # defaults from the site language (zh -> zh-CN, ja -> ja)
```

A single post opts out with `comments: false` in its front matter.

## Views counter and sparkline

Provide `data/analytics.json` with `{"total": 0, "since": "2026-01-01",
"days": {"2026-01-01": 12}}` and the footer renders a cumulative counter with
a 120-day sparkline. Regenerate it on your side (CI cron is a good place).
