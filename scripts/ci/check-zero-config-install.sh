#!/usr/bin/env bash
# Build this checkout as a theme in a brand-new Hugo site.
# The site deliberately has one config line and one post: this catches install
# regressions that exampleSite's richer configuration can hide.
# A second phase adds one more post and checks the reading aids that the
# theme's own hugo.toml turns on, then turns them all off from the site.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
THEME_ROOT="${THEME_ROOT:-$(cd -- "$SCRIPT_DIR/../.." && pwd)}"
TEMP_ROOT=""
SITE_DIR="${SITE_DIR:-}"

cleanup() {
  if [[ -n "$TEMP_ROOT" ]]; then
    rm -rf "$TEMP_ROOT"
  fi
}
trap cleanup EXIT

if [[ -z "$SITE_DIR" ]]; then
  TEMP_ROOT="$(mktemp -d)"
  SITE_DIR="$TEMP_ROOT/sigil-zero-config"
else
  rm -rf "$SITE_DIR"
fi

hugo new site "$SITE_DIR" --force
mkdir -p "$SITE_DIR/themes" "$SITE_DIR/content/posts"

# A symlink keeps the test on the exact checkout under test. GitHub's Ubuntu
# runner supports it; the copy fallback keeps this helper usable on Windows
# checkouts where creating directory links may be disabled.
if ! ln -s "$THEME_ROOT" "$SITE_DIR/themes/hugo-theme-sigil" 2>/dev/null; then
  cp -R "$THEME_ROOT" "$SITE_DIR/themes/hugo-theme-sigil"
fi

# `hugo new site` writes a sample baseURL/title/locale. Replace that sample
# config so the installation contract really has only the theme declaration.
printf 'theme = "hugo-theme-sigil"\n' > "$SITE_DIR/hugo.toml"
cat > "$SITE_DIR/content/posts/hello.md" <<'MD'
---
title: "Hello from a fresh install"
---

A fresh Hugo site with one post is enough to render SIGIL.
MD

grep -qx 'theme = "hugo-theme-sigil"' "$SITE_DIR/hugo.toml"
[[ "$(wc -l < "$SITE_DIR/hugo.toml")" -eq 1 ]]
[[ "$(find "$SITE_DIR/content" -type f -name '*.md' | wc -l)" -eq 1 ]]

build_site() {
  local log bad
  log="$(hugo --logLevel info --source "$SITE_DIR" --destination "$SITE_DIR/public" --cleanDestinationDir 2>&1)" || {
    printf '%s\n' "$log" >&2
    exit 1
  }
  if bad="$(printf '%s\n' "$log" | grep -E '^(WARN|ERROR|INFO[[:space:]]+deprecated:)' || true)" && [[ -n "$bad" ]]; then
    printf '%s\n' "$bad" >&2
    echo "FAIL: $1 emitted Hugo warnings or deprecation notices" >&2
    exit 1
  fi
}

build_site "zero-config build"
test -s "$SITE_DIR/public/index.html"
test -s "$SITE_DIR/public/posts/hello/index.html"
grep -q '<title>Hello from a fresh install' "$SITE_DIR/public/posts/hello/index.html"
printf 'OK: fresh site with one theme setting and one post rendered\n'

# Phase two: the reading aids. The theme's hugo.toml turns them on; the demo
# no longer sets them, so only a site without params shows that they arrive on
# their own, and that `false` in the site config still wins. The second post
# gives each aid something to act on: two headings for the contents, a
# category for the breadcrumbs, a code block, and a neighbour for prev/next.
cat > "$SITE_DIR/content/posts/second.md" <<'MD'
---
title: "A second post"
date: 2026-01-02
categories: ["notes"]
---

Two headings give the contents something to list.

## First heading

```sh
echo "a code block for the copy button"
```

## Second heading

The end.
MD

# expect <present|absent> <file under public/> <extended regex> <what it shows> <why>
expect() {
  local file="$SITE_DIR/public/$2"
  test -s "$file" || { echo "FAIL: public/$2 was not built" >&2; exit 1; }
  if tr '\n' ' ' < "$file" | grep -qE -- "$3"; then
    [[ "$1" == present ]] || { echo "FAIL: $4 still shows on public/$2 ($5)" >&2; exit 1; }
  else
    [[ "$1" == absent ]] || { echo "FAIL: $4 is missing from public/$2 ($5)" >&2; exit 1; }
  fi
}

check_aids() {  # check_aids <present|absent> <why>
  local want="$1" why="$2" summaries=absent
  [[ "$want" == absent ]] && summaries=present
  expect "$want" posts/second/index.html 'class="sg-toc"' "the table of contents" "$why"
  expect "$want" posts/second/index.html "1 min</span>" "the reading time" "$why"
  expect "$want" posts/second/index.html "[0-9]+ words</span>" "the word count" "$why"
  expect "$want" posts/second/index.html 'class="sg-breadcrumbs"' "the breadcrumbs" "$why"
  expect "$want" posts/second/index.html "classList.add\('copy-code'\)" "the code copy button" "$why"
  expect "$want" posts/second/index.html 'class="paginav"' "previous/next" "$why"
  expect "$want" index.html 'class="sg-section-head__words"' "the homepage word total" "$why"
  expect "$want" index.xml '<content:encoded>' "full text in RSS" "$why"
  expect "$summaries" posts/index.html 'class="entry-content"' "the section-list summary" "$why"
}

build_site "defaults build"
check_aids present "the theme turns it on by default"
# TocOpen stays off: the narrow-screen contents box starts closed.
expect absent posts/second/index.html '<div class="toc"> *<details +open' "an open contents box" "TocOpen is off by default"

cat >> "$SITE_DIR/hugo.toml" <<'TOML'
[params]
  ShowBreadCrumbs = false
  ShowReadingTime = false
  ShowWordCount = false
  ShowTotalWords = false
  hideSummary = false
  ShowToc = false
  ShowCodeCopyButtons = false
  ShowPostNavLinks = false
  ShowFullTextinRSS = false
TOML
build_site "opt-out build"
check_aids absent "the site set it to false"
printf 'OK: the reading aids are on by default, and false in the site config turns each one off\n'
