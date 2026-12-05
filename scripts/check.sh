#!/usr/bin/env bash
# One-shot verification for agents and CI: clear caches, build exampleSite
# with --minify, then assert the artifacts that matter. Clean exit = green.
# resources/ goes first: Hugo's processed-image cache does not key on
# images.Text font bytes, so a stale cache produces lying green builds.
set -euo pipefail

# Remember the theme root before cd'ing away: assertions below read theme
# templates, not just the built site.
SG_THEME_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
# MSYS / Cygwin bash on Windows reports pwd as /c/Users/...; some builds do
# not convert exported variables for native programs, so Python later fails
# to open "$SG_THEME_ROOT/..." (the external-link arrow check below). The
# mixed form C:/Users/... works for bash, Hugo and Python alike. Linux and
# macOS have no cygpath, so nothing changes there.
if command -v cygpath >/dev/null 2>&1; then
  SG_THEME_ROOT="$(cygpath -m "$SG_THEME_ROOT")"
fi
cd "$SG_THEME_ROOT/exampleSite"
rm -rf public resources

fail() { echo "check: FAIL — $1" >&2; exit 1; }

# --baseURL mirrors the deployed demo (https://ouatis.com/hugo-theme-sigil/).
# Without a subpath every URL assertion degenerates: the language-prefix /
# subpath bug this script catches only exists when the site is NOT at the
# domain root. Override with CHECK_BASE_URL for local runs.
CHECK_BASE_URL="${CHECK_BASE_URL:-https://ouatis.com/hugo-theme-sigil/}"
export SG_THEME_ROOT

# Python: assertions below parse build output with the stdlib (XML, JSON,
# HTML). Resolve it once, and actually RUN each candidate — `command -v
# python3` is not a working-interpreter test on Windows, where python3 is
# often the Store stub that exits 49 for every call. See scripts/lib-python.sh.
# shellcheck source=scripts/lib-python.sh
. "$SG_THEME_ROOT/scripts/lib-python.sh"
sg_resolve_python || fail "no working python3 — set SG_PYTHON to a real interpreter"
export SG_PY
# Assertion messages below contain non-ASCII (em dashes, CJK menu words). Python
# defaults stdout to the console codepage (cp936 on Chinese Windows), which turns
# those into U+FFFD; force UTF-8 so a failing assertion is readable everywhere.
export PYTHONIOENCODING=utf-8

# The font pipeline pulls ~160 MB from npm and CI restores it from a cache keyed
# on a version string alone, so the bytes we ship are pinned by hash instead:
# scripts/ci/fonts.sha256 records one sha256 per tarball and build-fonts.sh
# refuses anything else. Verify the manifest still covers the pinned
# IBM_PLEX_VERSION here, so a version bump that forgets it fails before the
# build instead of in the middle of a download.
"$SG_PY" "$SG_THEME_ROOT/scripts/ci/check-font-hashes.py" \
    || fail "scripts/ci/fonts.sha256 is out of sync with scripts/build-fonts.sh"

# Run Hugo with --logLevel info rather than --quiet: Hugo logs template and
# config deprecations at INFO level ("INFO  deprecated: ...") for several
# minor releases before escalating them to WARN and fatal ERROR. Capturing the
# log keeps clean builds quiet while failing immediately on any deprecation or
# warning (especially in CI's hugo-latest job).
run_hugo_clean() {
    local label="$1"
    shift
    local log
    if ! log="$(hugo --logLevel info "$@" 2>&1)"; then
        printf '%s\n' "$log" >&2
        fail "$label failed"
    fi
    local bad
    bad="$(printf '%s\n' "$log" | grep -E '^(WARN|ERROR|INFO[[:space:]]+deprecated:)' || true)"
    if [ -n "$bad" ]; then
        printf '%s\n' "$bad" >&2
        fail "$label emitted Hugo warnings or deprecation notices"
    fi
}

run_hugo_clean "example site build" \
    --themesDir ../.. --minify --baseURL "$CHECK_BASE_URL"

# Link integrity: every internal href resolves to a built page, every fragment
# to an existing id, every id is unique per page, every local asset exists.
# The demo deploys under a subpath, so this is also where a content link that
# dropped "/hugo-theme-sigil" gets caught — the nav audits below only cover
# navigation hrefs, not links inside body copy. Stdlib HTMLParser throughout:
# --minify strips attribute quotes and byte regexes lie on that output.
"$SG_PY" "$SG_THEME_ROOT/scripts/check-links.py" public || fail "link integrity check failed"

# llms.txt: machine-readable site index generated for agents
[ -s public/llms.txt ] || fail "llms.txt missing or empty"
# Read the title from the config rather than hardcoding it, so renaming the
# demo site does not require editing this assertion.
SITE_TITLE="$(sed -n 's/^title *= *"\(.*\)"/\1/p' hugo.toml | head -1)"
[ -n "$SITE_TITLE" ] || fail "could not read title from hugo.toml"
grep -q "^# $SITE_TITLE" public/llms.txt \
    || fail "llms.txt lacks the site title (expected '# $SITE_TITLE')"
grep -q "^## All posts" public/llms.txt || fail "llms.txt lacks the posts section"

# llms-full.txt: the whole corpus in one file. The template shipped long before
# the demo enabled the output, so this file could be advertised in the README
# while never being generated. Assert the file, the per-post sections, and the
# link that llms.txt is supposed to grow once the format is on.
[ -s public/llms-full.txt ] || fail "llms-full.txt missing or empty — is LLMSFULL in [outputs] home?"
grep -q "^# $SITE_TITLE" public/llms-full.txt \
    || fail "llms-full.txt lacks the site title (expected '# $SITE_TITLE')"
# Every post title listed in llms.txt must have a section of its own in the
# full text; that is the difference between the two files and the reason both
# exist. Titles are URL-decoded list links, so compare on the decoded text.
"$SG_PY" - <<'PY'
import io, re, sys

def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)

index = io.open("public/llms.txt", encoding="utf-8").read()
if "llms-full.txt" not in index:
    fail("llms.txt does not advertise llms-full.txt")
full = io.open("public/llms-full.txt", encoding="utf-8").read()
# Only the '## All posts' section indexes the posts that llms-full expands; the
# '## Pages' links above it (About, Archives, ...) have no per-page section.
section = index.split("## All posts", 1)
if len(section) != 2:
    fail("llms.txt has no '## All posts' section")
titles = [m.group(1).strip() for m in re.finditer(r"^\s*-\s*\[(.+?)\]\(", section[1], re.M)]
if not titles:
    fail("llms.txt lists no posts — the llms-full section check would pass vacuously")
# Match a whole heading line: a substring test would accept a renamed heading
# such as '## Typography (renamed)' as still present.
missing = [t for t in titles if not re.search(rf"^## {re.escape(t)}[ \t]*$", full, re.M)]
if missing:
    fail(f"llms-full.txt lacks a section for {len(missing)} post(s), first: {missing[0]!r}")
size = len(full.encode("utf-8"))
if size <= len(index.encode("utf-8")):
    fail("llms-full.txt is not larger than llms.txt — the full text was not written")
# plainify strips tags but leaves entities behind; the body must be prose an agent
# can read, not `&#34;` and `&rsquo;` sitting between sentences.
entities = re.findall(r"&(?:[a-zA-Z][a-zA-Z0-9]*|#\d+|#[xX][0-9a-fA-F]+);", full)
if entities:
    fail(f"llms-full.txt carries {len(entities)} HTML entit(ies), first: {entities[0]!r}"
         " — pipe the body through htmlUnescape")
print(f"check: llms-full — {len(titles)} post sections in {size} bytes, no HTML entities")
PY

# No debug logging may reach the browser console. fastsearch.js used to dump the
# whole XHR body on a failed index fetch: that leaks server output to anyone with
# devtools open and is invisible in a browser smoke test (console.log is not an
# error). Scan the built bundles — concat + minify can only copy what the themes
# sources already contained, and the build output is what actually ships.
"$SG_PY" - <<'PY'
import glob, io, sys

def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)

bundles = sorted(glob.glob("public/assets/js/*.js"))
if not bundles:
    fail("no built JavaScript under public/assets/js — the console.log check would pass vacuously")
for path in bundles:
    text = io.open(path, encoding="utf-8", errors="replace").read()
    if "console.log" in text:
        fail(f"console.log left in shipped JavaScript: {path}")
print(f"check: assets — {len(bundles)} built bundle(s) carry no console.log")
PY

# Search index. Nothing else in this script touches index.json, so the index
# Fuse reads could go empty, malformed or entity-riddled with every other
# assertion still green — and the search page renders results from JS, so the
# static build looks fine. `.Plain` strips tags but leaves entities behind
# (&rsquo;, &#34;, &lt;); indexed verbatim, "theme&rsquo;s" never matches a
# query for "theme's". Only `content` is asserted: `summary` is HTML by
# contract, where entities are correct.
"$SG_PY" - <<'PY'
import glob, json, os, re, sys
from urllib.parse import urlsplit

ENTITY = re.compile(r"&(?:[a-zA-Z][a-zA-Z0-9]*|#\d+|#[xX][0-9a-fA-F]+);")
FIELDS = ("title", "content", "permalink", "summary", "date", "category",
          "readingtime")


def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)


with open("public/index.html", encoding="utf-8") as handle:
    home = handle.read()
canon = re.search(r'<link rel=canonical href=["\']?(https?://[^"\' >]+)', home)
if not canon:
    fail("public/index.html has no canonical link — cannot derive the site root")
root = canon.group(1)
origin = "{0.scheme}://{0.netloc}{1}".format(urlsplit(root), os.path.dirname(urlsplit(root).path).rstrip("/") + "/")

indexes = sorted(glob.glob("public/**/index.json", recursive=True))
if not indexes:
    fail("no index.json found under public/ — the search index is not being built")
for required in ("public/index.json", "public/zh-cn/index.json",
                 "public/ja/index.json"):
    if required.replace("/", os.sep) not in [p.replace("/", os.sep) for p in indexes]:
        fail(f"{required} is missing — that language has no searchable index")

entries = 0
for path in indexes:
    try:
        data = json.load(open(path, encoding="utf-8"))
    except json.JSONDecodeError as exc:
        fail(f"{path} is not valid JSON: {exc}")
    if not isinstance(data, list):
        fail(f"{path} is not a JSON array")
    if not data:
        fail(f"{path} is empty — search would return nothing")
    seen = set()
    for rank, entry in enumerate(data):
        if not isinstance(entry, dict):
            fail(f"{path} entry #{rank} is not an object")
        missing = [k for k in FIELDS if k not in entry]
        if missing:
            fail(f"{path} entry #{rank} is missing {', '.join(missing)}")
        if not (entry.get("title") or "").strip():
            fail(f"{path} entry #{rank} has an empty title")
        link = entry.get("permalink") or ""
        if not link.startswith(origin):
            fail(f"{path} entry #{rank} permalink is not absolute under "
                 f"{origin}: {link!r}")
        if link in seen:
            fail(f"{path} lists {link} twice — duplicate search hit")
        seen.add(link)
        found = ENTITY.findall(entry.get("content") or "")
        if found:
            fail(f"{path} entry #{rank} ({entry.get('title')!r}) keeps HTML "
                 f"entities in content: {', '.join(sorted(set(found)))} — "
                 "pipe .Plain through htmlUnescape in index.json")
        entries += 1
print(f"check: search index — {entries} entries across {len(indexes)} index.json "
      f"files, no HTML entities in content")
PY

# feed.json: JSON Feed 1.1 alongside RSS
[ -s public/feed.json ] || fail "feed.json missing"

# Feed contracts. Feeds are read by machines: a malformed date or a missing
# required element breaks subscribers and aggregators while looking fine in a
# browser. Assert on values decoded by a real XML/JSON parser, never on raw
# bytes — Hugo escapes "+" in RSS dates as &#43; before --minify and leaves
# it bare after, so a regex over the raw file would depend on the bsd* flags.
"$SG_PY" - <<'PY'
import glob, json, sys
import xml.etree.ElementTree as ET
from datetime import datetime

RFC822 = "%a, %d %b %Y %H:%M:%S %z"

def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)

def parse_rfc822(value):
    try:
        datetime.strptime(value, RFC822)
    except ValueError:
        return False
    return True

def parse_rfc3339(value):
    text = value.strip()
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        datetime.fromisoformat(text)
    except ValueError:
        return False
    return True

feeds = sorted(glob.glob("public/**/index.xml", recursive=True))
if not feeds:
    fail("no RSS feed found under public/")

items = 0
for path in feeds:
    try:
        channel = ET.parse(path).getroot().find("channel")
    except ET.ParseError as exc:
        fail(f"RSS is not well-formed XML: {path} ({exc})")
    if channel is None:
        fail(f"RSS has no <channel>: {path}")
    # lastBuildDate is only emitted when the feed has items (template guard).
    build = channel.find("lastBuildDate")
    if build is not None and not parse_rfc822((build.text or "").strip()):
        fail(f"lastBuildDate is not RFC 822: {path} -> {build.text!r}")
    for tag in ("title", "link", "description"):
        if channel.find(tag) is None:
            fail(f"RSS channel lacks <{tag}>: {path}")
    self_link = channel.find("{http://www.w3.org/2005/Atom}link")
    if self_link is None or self_link.get("rel") != "self":
        fail(f"RSS channel lacks <atom:link rel=self>: {path}")
    for item in channel.findall("item"):
        items += 1
        for tag in ("title", "link", "guid"):
            element = item.find(tag)
            if element is None or not (element.text or "").strip():
                fail(f"RSS item lacks <{tag}>: {path}")
        if item.find("description") is None:
            fail(f"RSS item lacks <description>: {path}")
        pub = item.find("pubDate")
        if pub is None or not parse_rfc822((pub.text or "").strip()):
            fail(f"item pubDate is not RFC 822: {path} -> {None if pub is None else pub.text!r}")

# JSON Feed 1.1: top-level required keys and the per-item fields a reader
# dereferences (id/url/content + RFC 3339 dates when present).
with open("public/feed.json", encoding="utf-8") as handle:
    feed = json.load(handle)
if feed.get("version") != "https://jsonfeed.org/version/1.1":
    fail(f"feed.json is not JSON Feed 1.1: version={feed.get('version')!r}")
for key in ("title", "home_page_url", "feed_url", "language"):
    if not str(feed.get(key) or "").strip():
        fail(f"feed.json lacks top-level '{key}'")
entries = feed.get("items")
if not isinstance(entries, list) or not entries:
    fail("feed.json has no items")
seen = set()
for index, entry in enumerate(entries):
    for key in ("id", "url", "title"):
        if not str(entry.get(key) or "").strip():
            fail(f"feed.json item #{index} lacks '{key}'")
    if entry["id"] in seen:
        fail(f"feed.json item id is not unique: {entry['id']!r}")
    seen.add(entry["id"])
    if not (str(entry.get("content_html") or "").strip() or str(entry.get("content_text") or "").strip()):
        fail(f"feed.json item #{index} has neither content_html nor content_text")
    for key in ("date_published", "date_modified"):
        value = entry.get(key)
        if value is not None and not parse_rfc3339(str(value)):
            fail(f"feed.json item #{index} {key} is not RFC 3339: {value!r}")

print(f"check: feeds — {len(feeds)} RSS ({items} items) and JSON Feed 1.1: dates and required elements")
PY

# Full-text RSS overlay: theme.toml advertises full-text RSS and the theme's
# hugo.toml turns ShowFullTextinRSS on by default, so the demo takes this
# branch too; the overlay pins the flag on so the check still builds the
# branch that emits <content:encoded> if the demo ever opts out. That branch
# was broken while the flag was opt-in and the demo never set it:
# home.rss.xml declared only xmlns:atom while emitting a content:-prefixed
# element, and one undeclared prefix makes EVERY feed on the site unparseable
# ("unbound prefix") the moment the flag is on. The feeding of the gate and the
# namespace are the same contract — turn the gate on in a throwaway config,
# rebuild, and parse what comes out.
cp hugo.toml hugo.fulltext-check.toml
"$SG_PY" - <<'PY'
s = open("hugo.fulltext-check.toml", encoding="utf-8").read()
assert "[params]" in s, "demo config lost its [params] table"
open("hugo.fulltext-check.toml", "w", encoding="utf-8", newline="").write(
    s.replace("[params]", "[params]\nShowFullTextinRSS = true", 1))
PY
if ! log="$(hugo --logLevel info --themesDir ../.. --minify --baseURL "$CHECK_BASE_URL" \
    --config hugo.fulltext-check.toml --destination public-fulltext-check 2>&1)"; then
    printf '%s\n' "$log" >&2
    rm -rf public-fulltext-check hugo.fulltext-check.toml
    fail "overlay build failed (ShowFullTextinRSS = true)"
fi
if bad="$(printf '%s\n' "$log" | grep -E '^(WARN|ERROR|INFO[[:space:]]+deprecated:)' || true)" && [ -n "$bad" ]; then
    printf '%s\n' "$bad" >&2
    rm -rf public-fulltext-check hugo.fulltext-check.toml
    fail "overlay build emitted Hugo warnings or deprecation notices (ShowFullTextinRSS = true)"
fi
if ! SG_FULLTEXT_DIR=public-fulltext-check "$SG_PY" - <<'PY'
import glob, os, sys
import xml.etree.ElementTree as ET

FULLTEXT = "{http://purl.org/rss/1.0/modules/content/}encoded"


def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)


root = os.environ.get("SG_FULLTEXT_DIR", "public-fulltext-check")
feeds = sorted(glob.glob(os.path.join(root, "**", "index.xml"), recursive=True))
if not feeds:
    fail(f"no feeds under {root}/ — the overlay build produced nothing")

items = 0
encoded_items = 0
widest = 0.0
for path in feeds:
    try:
        tree = ET.parse(path)
    except ET.ParseError as exc:
        # The unbound-prefix regression lands here: one missing xmlns turns
        # every feed on the site into an unreadable document.
        fail(f"{path} does not parse as XML: {exc}")
    for index, item in enumerate(tree.getroot().iter("item")):
        items += 1
        summary = (item.findtext("description") or "").strip()
        encoded = item.find(FULLTEXT)
        if not summary:
            # Taxonomy term feeds list pages that have no body at all; the
            # template gates on .Content, so an absent element is correct here.
            continue
        if encoded is None:
            fail(f"{path} item #{index} has a summary but no content:encoded — "
                 "the ShowFullTextinRSS gate stopped emitting the body")
        body = (encoded.text or "").strip()
        if not body:
            fail(f"{path} item #{index} has an empty content:encoded")
        encoded_items += 1
        widest = max(widest, len(body) / len(summary))
if not items:
    fail("the overlay feeds carry no items — nothing was exercised")
if not encoded_items:
    fail("no item carried content:encoded — the overlay never exercised the gate")
if widest < 2:
    fail(f"the widest item body is only {widest:.1f}x its summary — "
         "content:encoded is not carrying the full text")
print(f"check: full-text RSS — {len(feeds)} feeds parse with ShowFullTextinRSS on; "
      f"{encoded_items}/{items} items carry content:encoded (widest {widest:.1f}x its summary)")
PY
then
    rm -rf public-fulltext-check hugo.fulltext-check.toml
    fail "full-text RSS contract violated"
fi
rm -rf public-fulltext-check hugo.fulltext-check.toml

# Deprecated params: a site that sets one gets one build warning per param,
# under an ID that ignoreLogs silences, and nothing else changes.
# profileMode.* and disableSpecial1stPost only steer PaperMod's homepage branch
# in _default/list.html. SIGIL's homepage is layouts/index.html, so with both set
# every homepage must come out byte for byte as the demo builds it.
"$SG_PY" - <<'PY'
s = open("hugo.toml", encoding="utf-8").read()
assert "\n[params]\n" in s, "demo config lost its [params] table"
loud = s.replace("\n[params]\n", "\n[params]\n"
                 "disableSpecial1stPost = true\n"
                 'profileMode = { enabled = true, title = "never shown" }\n', 1)
ids = ["sigil-deprecated-disablespecial1stpost", "sigil-deprecated-profilemode"]
quiet = "ignoreLogs = [" + ", ".join("'%s'" % i for i in ids) + "]\n" + loud
for name, text in (("hugo.deprecated-check.toml", loud), ("hugo.deprecated-quiet-check.toml", quiet)):
    open(name, "w", encoding="utf-8", newline="").write(text)
PY
deprecated_cleanup() {
    rm -rf public-deprecated-check public-deprecated-quiet-check \
        hugo.deprecated-check.toml hugo.deprecated-quiet-check.toml
}
deprecated_build() {
    hugo --logLevel info --themesDir ../.. --minify --baseURL "$CHECK_BASE_URL" \
        --config "$1" --destination "$2" 2>&1
}
if ! loud_log="$(deprecated_build hugo.deprecated-check.toml public-deprecated-check)"; then
    printf '%s\n' "$loud_log" >&2
    deprecated_cleanup
    fail "overlay build failed (deprecated params set)"
fi
if ! quiet_log="$(deprecated_build hugo.deprecated-quiet-check.toml public-deprecated-quiet-check)"; then
    printf '%s\n' "$quiet_log" >&2
    deprecated_cleanup
    fail "overlay build failed (deprecated params set, their warnings in ignoreLogs)"
fi
if ! SG_LOUD_LOG="$loud_log" SG_QUIET_LOG="$quiet_log" "$SG_PY" - <<'PY'
import os
import re
import sys


def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)


expected = {
    "sigil-deprecated-disablespecial1stpost": "disableSpecial1stPost",
    "sigil-deprecated-profilemode": "profileMode",
}
NOISY = re.compile(r"(WARN|ERROR|INFO\s+deprecated:)")
loud = os.environ["SG_LOUD_LOG"].splitlines()
quiet = os.environ["SG_QUIET_LOG"].splitlines()
warns = [line for line in loud if NOISY.match(line)]
ids = re.findall(r"ignoreLogs = \['([^']+)'\]", "\n".join(loud))
if sorted(ids) != sorted(expected):
    fail(f"a site that sets the deprecated params should be warned once per param under "
         f"{sorted(expected)}; the build printed {ids}")
if len(warns) != len(expected):
    fail("the build with deprecated params printed other warnings as well:\n  "
         + "\n  ".join(warns))
for line in warns:
    if not any(f"] {name} " in line for name in expected.values()) or "1.0.0" not in line:
        fail(f"a deprecation warning should name its param and the release that removes it: {line!r}")
still = [line for line in quiet if NOISY.match(line)]
if still:
    fail("ignoreLogs did not silence the deprecation warnings:\n  " + "\n  ".join(still))
for home in ("index.html", "zh-cn/index.html", "ja/index.html"):
    with open(os.path.join("public", home), "rb") as a, \
            open(os.path.join("public-deprecated-check", home), "rb") as b:
        if a.read() != b.read():
            fail(f"{home} changed with profileMode and disableSpecial1stPost set; "
                 "docs/api.md says neither ever took effect")
print(f"check: deprecated params — {len(expected)} warn once each under an ignoreLogs ID, "
      "ignoreLogs silences them, the homepages do not change")
PY
then
    deprecated_cleanup
    fail "deprecated params contract violated"
fi
deprecated_cleanup

# Share image: a page with no image of its own points og:image and
# twitter:image at the site's images entry, under the demo's subpath, and the
# demo build draws no per-page card (ogAutoCard is deprecated; the demo
# dropped it). Patterns are quote-agnostic: --minify strips attribute quotes.
# OGP files og:image:width, :height and :alt under the og:image before them,
# so each must follow its own image. Until 0.15.0 extend_head.html printed
# all three ahead of every og:image, as 1200×630 with the alt "SIGIL — ",
# whatever the page shared. A size is now the file's own pixel size, and the
# site share image carries no alt: nothing in the config says what it shows.
"$SG_PY" - "$CHECK_BASE_URL" <<'PY'
import glob
import os
import re
import struct
import sys

want = sys.argv[1] + "og-card.png"


def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)


try:
    with open("public/og-card.png", "rb") as f:
        head = f.read(24)
except OSError:
    head = b""
if head[:8] != b"\x89PNG\r\n\x1a\n" or struct.unpack(">II", head[16:24]) != (1200, 630):
    fail("public/og-card.png should be a 1200×630 PNG")
pages = ("index.html", "posts/what-can-change/index.html",
         "zh-cn/posts/what-can-change/index.html", "ja/posts/what-can-change/index.html")
for page in pages:
    html = open(f"public/{page}", encoding="utf-8").read()
    for prop in ("og:image", "twitter:image"):
        m = re.search(r'<meta (?:property|name)="?%s"? content="?([^" >]+)' % re.escape(prop), html)
        got = m.group(1) if m else None
        if got != want:
            fail(f"{page} sets {prop} to {got!r}; a page without its own image should "
                 f"get the site share image {want}")
cards = [p for p in glob.glob("public/**/*base_hu_*", recursive=True)]
if cards:
    fail(f"the demo build still draws per-page OG cards: {cards[:3]}")
META = re.compile(r'<meta property="?(og:image(?::\w+)?)"? content=(?:"([^"]*)"|([^\s>]+))')


def pixel_size(path):
    with open(path, "rb") as f:
        data = f.read()
    if data[:8] == b"\x89PNG\r\n\x1a\n":
        return struct.unpack(">II", data[16:24])
    if data[:6] in (b"GIF87a", b"GIF89a"):
        return struct.unpack("<HH", data[6:10])
    if data[:2] == b"\xff\xd8":
        i = 2
        while i + 9 < len(data) and data[i] == 0xFF:
            marker = data[i + 1]
            if marker in (0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF):
                h, w = struct.unpack(">HH", data[i + 5:i + 9])
                return w, h
            i += 2 + struct.unpack(">H", data[i + 2:i + 4])[0]
    return None


tags = 0
for page in sorted(glob.glob("public/**/*.html", recursive=True)):
    html = open(page, encoding="utf-8").read()
    images = []
    for m in META.finditer(html):
        prop = m.group(1)
        value = m.group(2) if m.group(2) is not None else m.group(3)
        if prop == "og:image":
            images.append({"url": value})
            continue
        if not images:
            fail(f"{page}: {prop} comes before any og:image, so it describes no image")
        key = prop.split(":", 2)[2]
        if key in images[-1]:
            fail(f"{page}: one og:image carries two {prop}")
        images[-1][key] = value
    for img in images:
        tags += 1
        url = img["url"]
        alt = img.get("alt")
        if alt is not None and (not alt.strip() or alt.strip()[0] == "—" or alt.strip()[-1] == "—"):
            fail(f"{page}: og:image:alt {alt!r} has an empty part")
        if url == want and alt is not None:
            fail(f"{page}: the site share image carries the alt {alt!r}, but the config "
                 "never says what the image shows")
        if ("width" in img) != ("height" in img):
            fail(f"{page}: og:image {url} has a width or a height, not both")
        local = os.path.join("public", url[len(sys.argv[1]):]) if url.startswith(sys.argv[1]) else ""
        if not (local and os.path.isfile(local)):
            if "width" in img:
                fail(f"{page}: og:image {url} claims {img['width']}×{img['height']}, "
                     "but the build holds no such file to measure")
            continue
        size = pixel_size(local)
        if size is None:
            continue  # SVG or WebP: a format this check does not measure
        if "width" not in img:
            fail(f"{page}: og:image {url} gives no size, though the build holds the "
                 f"file ({size[0]}×{size[1]})")
        if (int(img["width"]), int(img["height"])) != tuple(size):
            fail(f"{page}: og:image {url} claims {img['width']}×{img['height']}; "
                 f"the file is {size[0]}×{size[1]}")
if tags < len(pages):
    fail(f"only {tags} og:image tags in the build; the check measured too little")
print(f"check: share image — {len(pages)} pages without an image of their own "
      f"point og:image and twitter:image at {want}; {tags} og:image tags each carry "
      "their file's true size right after them, and the site image claims no alt")
PY

# The deprecated card still draws until 1.0.0: with ogAutoCard and ogCardFont
# set and the share image taken out, a page without a cover gets its own card,
# and the build warns once for each of the two params. The card's og:image is
# followed by its pixel size and an alt that reads what the card shows: the
# title and the site name, or the site name alone on the homepage.
"$SG_PY" - <<'PY'
s = open("hugo.toml", encoding="utf-8").read()
line = '  images = ["og-card.png"]\n'
assert s.count(line) == 1, "demo config lost its share image line"
s = s.replace(line, '  ogAutoCard = true\n  ogCardFont = "og/plex-serif-cjk-subset.ttf"\n', 1)
open("hugo.ogcard-check.toml", "w", encoding="utf-8", newline="").write(s)
PY
ogcard_cleanup() { rm -rf public-ogcard-check hugo.ogcard-check.toml; }
if ! og_log="$(hugo --logLevel info --themesDir ../.. --minify --baseURL "$CHECK_BASE_URL" \
        --config hugo.ogcard-check.toml --destination public-ogcard-check 2>&1)"; then
    printf '%s\n' "$og_log" >&2
    ogcard_cleanup
    fail "overlay build failed (ogAutoCard and ogCardFont set)"
fi
if ! SG_OG_LOG="$og_log" "$SG_PY" - <<'PY'
import os
import re
import struct
import sys


def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)


expected = {"sigil-deprecated-ogautocard": "ogAutoCard",
            "sigil-deprecated-ogcardfont": "ogCardFont"}
log = os.environ["SG_OG_LOG"]
warns = [line for line in log.splitlines() if re.match(r"(WARN|ERROR|INFO\s+deprecated:)", line)]
ids = re.findall(r"ignoreLogs = \['([^']+)'\]", log)
if sorted(ids) != sorted(expected) or len(warns) != len(expected):
    fail(f"with ogAutoCard and ogCardFont set the build should warn once for each under "
         f"{sorted(expected)}; it printed {ids} and:\n  " + "\n  ".join(warns))
for line in warns:
    if not any(f"] {name} " in line for name in expected.values()) or "1.0.0" not in line:
        fail(f"a deprecation warning should name its param and the release that removes it: {line!r}")
html = open("public-ogcard-check/posts/what-can-change/index.html", encoding="utf-8").read()
if not re.search(r"og:image[^>]*og/base_hu_", html):
    fail("ogAutoCard stopped drawing the card before 1.0.0 (no og/base_hu_ og:image on what-can-change)")
from html import unescape

META = re.compile(r'<meta property="?(og:[a-z_]+(?::\w+)?)"? content=(?:"([^"]*)"|([^\s>]+))')
for page in ("index.html", "posts/what-can-change/index.html", "zh-cn/posts/what-can-change/index.html"):
    text = open(os.path.join("public-ogcard-check", page), encoding="utf-8").read()
    metas = [(m.group(1), unescape(m.group(2) if m.group(2) is not None else m.group(3)))
             for m in META.finditer(text)]
    found = dict(metas)
    images = [i for i, (prop, _) in enumerate(metas) if prop == "og:image"]
    if len(images) != 1:
        fail(f"{page} should share exactly one card, found {len(images)} og:image tags")
    after = metas[images[0] + 1:images[0] + 4]
    card = re.search(r"(og/base_hu_[^/]+\.png)$", metas[images[0]][1])
    if not card:
        fail(f"{page} shares {metas[images[0]][1]}, not a drawn card")
    with open(os.path.join("public-ogcard-check", card.group(1)), "rb") as f:
        head = f.read(24)
    size = tuple(str(n) for n in struct.unpack(">II", head[16:24]))
    title, site = found.get("og:title", ""), found.get("og:site_name", "")
    alt = site if title == site else f"{title} — {site}"
    want = [("og:image:width", size[0]), ("og:image:height", size[1]), ("og:image:alt", alt)]
    if after != want:
        fail(f"{page}: the card should be followed by {want}; found {after}")
print("check: deprecated OG card — still drawn until 1.0.0, one warning each for ogAutoCard and "
      "ogCardFont; each card carries its size and the words drawn on it as alt")
PY
then
    ogcard_cleanup
    fail "deprecated OG card contract violated"
fi
ogcard_cleanup

# door marker: the render hook tags external links only.
# what-can-change carries the quote post and links out to Wikiquote; it is also
# the page that hosts the footnote/margin-note demo.
grep -q 'sg-ext' public/posts/what-can-change/index.html \
    || fail "external link missing the sg-ext door marker"
if grep -qE 'href="?/[^ >]*"? class="?sg-ext' public/posts/what-can-change/index.html; then
    fail "internal link wrongly tagged sg-ext"
fi

# Machine-readable metadata and link semantics. Both fail silently: a JSON-LD
# block that stops parsing kills rich results, and a target=_blank without
# rel=noopener leaves the opener reachable. Parse the HTML for real — --minify
# strips attribute quotes and rewrites the doctype, so byte patterns are a
# trap. The sg-ext contract is scoped to .post-content: partials render
# static external links (footer, social) that deliberately have no door
# marker, so a global "every external link is tagged" rule would be wrong.
"$SG_PY" - <<'PY'
import glob, json, os, re, sys
from html.parser import HTMLParser
from urllib.parse import urlsplit

def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)


class Audit(HTMLParser):
    """Collect <script type=application/ld+json> bodies and <a> attributes,
    tracking whether each anchor sits inside div.post-content."""

    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.ldjson = []
        self._id = ""
        self.anchors = []
        self._body = None
        self._post = 0
        self._divs = []

    def handle_starttag(self, tag, attrs):
        attr = dict(attrs)
        if tag == "script" and (attr.get("type") or "").lower() == "application/ld+json":
            self._body = []
            self._id = attr.get("id") or ""
        elif tag == "a":
            self.anchors.append((attr, self._post > 0))
        if tag == "div":
            inside = "post-content" in (attr.get("class") or "").split()
            self._divs.append(inside)
            self._post += 1 if inside else 0

    def handle_endtag(self, tag):
        if tag == "script" and self._body is not None:
            self.ldjson.append((self._id, "".join(self._body)))
            self._body = None
        elif tag == "div" and self._divs:
            if self._divs.pop():
                self._post -= 1

    def handle_data(self, data):
        if self._body is not None:
            self._body.append(data)


def read_page(path):
    with open(path, encoding="utf-8") as handle:
        audit = Audit()
        audit.feed(handle.read())
        audit.close()
    return audit


pages = {}
for path in glob.glob("public/**/*.html", recursive=True):
    pages[os.path.relpath(path, "public").replace("\\", "/")] = read_page(path)
if not pages:
    fail("no HTML found under public/")

# --- JSON-LD: every block must be parseable JSON with a schema.org @type.
blocks = 0
for path, page in sorted(pages.items()):
    for block_id, body in page.ldjson:
        blocks += 1
        if not block_id:
            fail(f"JSON-LD block has no id attribute: {path}")
        try:
            data = json.loads(body)
        except json.JSONDecodeError as exc:
            fail(f"JSON-LD does not parse: {path} ({exc.msg} at char {exc.pos})")
        if not isinstance(data, dict):
            fail(f"JSON-LD is not a JSON object: {path}")
        if "schema.org" not in str(data.get("@context", "")):
            fail(f"JSON-LD @context is not schema.org: {path} -> {data.get('@context')!r}")
        if not str(data.get("@type") or "").strip():
            fail(f"JSON-LD has no @type: {path}")

# Shape per page kind: the homepage carries exactly one Organization; every
# post carries BreadcrumbList + BlogPosting with the fields a rich result
# reads. author/image are omitted when the site configures none — absence is
# allowed, malformed presence is not.
homes = {"index.html", "zh-cn/index.html", "ja/index.html"}
for path in sorted(homes):
    if path not in pages:
        fail(f"missing homepage for the JSON-LD shape check: {path}")
    if len(pages[path].ldjson) != 1:
        fail(f"{path}: expected exactly 1 JSON-LD block, found {len(pages[path].ldjson)}")
    block_id, body = pages[path].ldjson[0]
    if block_id != "ld-org":
        fail(f"{path}: homepage JSON-LD id is {block_id!r}, expected 'ld-org'")
    if json.loads(body).get("@type") != "Organization":
        fail(f"{path}: homepage JSON-LD is not an Organization")

posts = sorted(p for p in pages
               if re.fullmatch(r"(?:[a-z-]+/)?posts/[^/]+/index[.]html", p))
if not posts:
    fail("no post pages found — JSON-LD shape check would pass vacuously")
for path in posts:
    ids = sorted(block_id for block_id, _ in pages[path].ldjson)
    if ids != ["ld-breadcrumb", "ld-post"]:
        fail(f"{path}: expected JSON-LD ids ['ld-breadcrumb', 'ld-post'], found {ids}")
    parsed = [json.loads(body) for _, body in pages[path].ldjson]
    types = sorted(d.get("@type") for d in parsed)
    if types != ["BlogPosting", "BreadcrumbList"]:
        fail(f"{path}: expected BreadcrumbList + BlogPosting JSON-LD, found {types}")
    post = next(d for d in parsed if d.get("@type") == "BlogPosting")
    for field in ("headline", "datePublished", "dateModified", "mainEntityOfPage"):
        if not str(post.get(field) or "").strip():
            fail(f"{path}: BlogPosting lacks '{field}'")
    # schema.org types wordCount as Integer; a quoted count is a string and
    # Google's validator reports it as a type mismatch.
    if not isinstance(post.get("wordCount"), int):
        fail(f"{path}: BlogPosting wordCount is {type(post.get('wordCount')).__name__}, expected int")

# --- link semantics: safety attributes and the door-marker contract.
site_host = ""
with open("public/index.html", encoding="utf-8") as handle:
    canonical = re.search("<link rel=canonical href=[\"']?([^\"' >]+)", handle.read())
if canonical:
    site_host = (urlsplit(canonical.group(1)).hostname or "").lower()
if not site_host:
    fail("cannot derive the site host from the homepage canonical link")

blank = 0
door = 0
for path, page in sorted(pages.items()):
    for attr, in_post in page.anchors:
        href = (attr.get("href") or "").strip()
        if (attr.get("target") or "") == "_blank":
            blank += 1
            tokens = set((attr.get("rel") or "").lower().split())
            if not {"noopener", "noreferrer"} <= tokens:
                fail(f"target=_blank without rel=noopener noreferrer: {path} -> {href}")
        if not in_post or not href.startswith(("http://", "https://")):
            continue
        host = (urlsplit(href).hostname or "").lower()
        external = site_host and host.replace("www.", "") != site_host.replace("www.", "")
        tagged = "sg-ext" in (attr.get("class") or "").split()
        if external and not tagged:
            fail(f"external link in post content lacks sg-ext: {path} -> {href}")
        if not external and tagged:
            fail(f"internal link in post content is tagged sg-ext: {path} -> {href}")
        door += 1 if tagged else 0

if blank == 0:
    fail("no target=_blank links found — the rel contract would pass vacuously")
print(f"check: metadata — {blocks} identified JSON-LD blocks parse; "
      f"{blank} target=_blank links carry rel; {door} post-content external links carry sg-ext")
PY

# opt-in isolation: typography opts into math/mermaid/lightbox,
# pages that don't ask for them must load none of them
for what in katex glightbox mermaid pele; do
    grep -q "$what" public/posts/typography/index.html \
        || fail "typography page missing $what"
    if grep -q "$what" public/posts/what-can-change/index.html; then
        fail "what-can-change leaks $what — opt-in isolation broken"
    fi
done

# Self-hosted assets only: the diagram engine used to come from a pinned CDN and
# now ships vendored, so a built page pulling a script from jsdelivr is a
# regression back to a third-party runtime request.
if grep -rqs 'cdn.jsdelivr.net' public/; then
    fail "a built page loads from cdn.jsdelivr.net — vendor the asset instead"
fi

# no resource path leaks into visible text: a bare {{ .RelPermalink }} in a
# partial prints e.g. katex font paths as body text. Assert none appear.
if grep -qE 'KaTeX_[A-Za-z-]+[.]woff2|/katex/fonts/' public/posts/typography/index.html; then
    fail "katex font paths leaked into visible HTML — a partial is printing .RelPermalink"
fi

# comments gate closed by default: the demo configures no comment system, so
# no page may load giscus — the overlay build below proves the open direction.
if grep -q 'giscus.app' public/posts/typography/index.html; then
    fail "giscus loaded without configuration — the comments gate must be closed by default"
fi

# Navigation hrefs must keep the deploy subpath directly after the host and
# the language code directly after the subpath. absLangURL interleaves the
# two: on a non-default language page it emits
# https://host/<lang>/<subpath>/page/ instead of
# https://host/<subpath>/<lang>/page/. Hugo's own canonical link gives the
# correct order for the audited page, so derive the site root from it and
# require every same-host absolute href to start with that root — never
# with a bare language code.
"$SG_PY" - <<'PY'
import os, re
LANG_CODES = {"en", "zh-cn", "ja"}

def hrefs(page):
    raw = open(os.path.join("public", page), encoding="utf-8").read()
    body = re.sub(r"<script[\s\S]*?</script>", "", raw)
    return re.findall(r'href=["\']?([^"\'\s>]+)', body)

pages = ["index.html", "zh-cn/index.html", "ja/index.html"]
root = None
for page in pages:
    if not os.path.exists(os.path.join("public", page)):
        print(f"check: FAIL — missing page for nav audit: {page}")
        raise SystemExit(1)
    raw = open(os.path.join("public", page), encoding="utf-8").read()
    m = re.search(r'<link rel=canonical href=([^ >]+)', raw)
    if not m:
        print(f"check: FAIL — no canonical on {page}, cannot derive the site root")
        raise SystemExit(1)
    scheme, _, after = m.group(1).partition("://")
    host, _, rest = after.partition("/")
    subpath = "/" + rest.split("/")[0].strip("/")      # hugo-theme-sigil
    root = f"{scheme}://{host}{subpath}/"
    bad = []
    # the demo's one intentional exit: the author's own site at the domain root
    allowed = {f"{scheme}://{host}"}
    for href in hrefs(page):
        if not href.startswith("http"):
            continue
        if href.rstrip("/") in allowed:
            continue
        h_scheme, _, h_after = href.partition("://")
        if f"{h_scheme}://{h_after.split('/')[0]}" != f"{scheme}://{host}":
            continue                                   # external link, not ours
        tail = h_after[len(host):].lstrip("/")
        first = tail.split("/")[0] if tail else ""
        if first in LANG_CODES:
            # a language code is legal only after the subpath
            if not tail.startswith(subpath.strip("/") + "/"):
                bad.append(href)
        elif not ("/" + tail).startswith(subpath + "/") and "/" + tail != subpath + "/":
            bad.append(href)
    if bad:
        for href in bad[:8]:
            print(f"check: FAIL — nav href breaks the subpath/language order: {page} -> {href}")
        print(f"check: expected every same-host href to start with {root}")
        raise SystemExit(1)
print("check: nav hrefs keep the deploy subpath before any language code")
PY

# Menu shape: tools belong after the words, not among them. The search icon is
# lifted out of the menu run and re-emitted last, so a reader scanning the words
# meets About/Archives/Docs/Typography and then one tool. Assert the words, the
# count, the position and that nothing is a dead link — a dropped {{ end }} or a
# pageRef with no translation renders a plausible-looking header and would pass
# every other check in this file.
"$SG_PY" - <<'PY'
import os, re

# Menu labels are localized, so each language is checked against its own
# wording. What must hold everywhere is the shape: the words in configured
# order, then exactly one tool.
EXPECTED = {
    "index.html":       ["About", "Archives", "Author's website&nbsp;", "Docs", "Typography"],
    "zh-cn/index.html": ["作者的个人网站&nbsp;", "关于", "归档", "排版", "文档"],
    "ja/index.html":    ["アーカイブ", "ドキュメント", "作者のサイト&nbsp;", "概要", "組版"],
}

for page, expected in EXPECTED.items():
    path = os.path.join("public", page)
    if not os.path.exists(path):
        print(f"check: FAIL — missing page for menu audit: {page}")
        raise SystemExit(1)
    raw = open(path, encoding="utf-8").read()
    m = re.search(r"<ul[^>]*\bid=menu[^>]*>([\s\S]*?)</ul>", raw)
    if not m:
        print(f"check: FAIL — no #menu on {page}")
        raise SystemExit(1)
    items = re.findall(r"<li>([\s\S]*?)</li>", m.group(1))
    texts = [re.sub(r"<[^>]+>", "", it).strip() for it in items]
    if texts[:-1] != expected:
        print(f"check: FAIL — menu words out of order: {page} -> {texts}")
        print(f"check: expected {expected} then one tool")
        raise SystemExit(1)
    if len(items) != len(expected) + 1:
        print(f"check: FAIL — menu should hold {len(expected)} words + 1 tool, "
              f"found {len(items)}: {page}")
        raise SystemExit(1)
    if "<svg" not in items[-1]:
        print(f"check: FAIL — the trailing item is not the magnifier: {page}")
        raise SystemExit(1)
    if "accesskey=/" not in items[-1]:
        print(f"check: FAIL — trailing search item lost its Alt+/ shortcut: {page}")
        raise SystemExit(1)
    # A dead menu entry is the quiet failure: the build succeeds, the header
    # still looks right, and only a reader finds it goes nowhere. An empty href
    # is what a pageRef leaves behind when its target has no translation yet.
    for it in items:
        if re.search(r'href=(?:""|\s|>)', it):
            label = re.sub(r"<[^>]+>", "", it).strip()
            print(f"check: FAIL — menu entry has an empty href on {page}: {label!r}")
            print("check: its pageRef has no page in this language — add a "
                  "translated content file, or drop the entry for that language")
            raise SystemExit(1)
print("check: menu keeps four words in order, the search icon last, no dead links")
PY

# Dates and word counts in every demo language. Hugo's date tables only know
# the bare zh/ja/ko locales, so the demo's zh-CN fell back to English and a
# Chinese meta line read "January 14, 2026" while the archive spelled the same
# day "1 月 14 日" by hand; the date tooltip printed Go's raw time. .WordCount
# splits on whitespace, so the Chinese typography post claimed 55 字 for some
# two hundred characters. Every form now comes from partials/sg-date.html and
# every count from partials/cjk-word-count.html: assert one spelling per
# language and form, an ISO tooltip, a CJK count no smaller than the Han and
# kana in the body, and the same count in the meta line, the archive row and
# the JSON-LD. Quote-agnostic patterns: --minify strips attribute quotes.
"$SG_PY" - <<'PY'
import html, os, re
from html.parser import HTMLParser

def fail(msg):
    print(f"check: FAIL — {msg}")
    raise SystemExit(1)

def read(page):
    path = os.path.join("public", page)
    if not os.path.exists(path):
        fail(f"missing page for the date and word-count audit: {page}")
    return open(path, encoding="utf-8").read()

def plain(fragment):
    text = html.unescape(re.sub(r"<[^>]+>", " ", fragment)).replace("\xa0", " ")
    return " ".join(text.split())

class Body(HTMLParser):
    # Text inside div.post-content. Only <div> is tracked for nesting: the
    # minifier drops optional end tags such as </p> and </li>.
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.depth, self.parts = 0, []
    def handle_starttag(self, tag, attrs):
        if tag != "div":
            return
        if self.depth:
            self.depth += 1
        elif "post-content" in (dict(attrs).get("class") or "").split():
            self.depth = 1
    def handle_endtag(self, tag):
        if tag == "div" and self.depth:
            self.depth -= 1
    def handle_data(self, data):
        if self.depth:
            self.parts.append(data)

# Han and the kana letters: a strict subset of what cjk-text-stats.html counts
CJK = re.compile("[\u3041-\u3096\u30a1-\u30fa\u3400-\u4dbf\u4e00-\u9fff]")
FORMS = {   # prefix: (long date, month-day, word count)
    "":       (r"[A-Z][a-z]+ \d{1,2}, \d{4}", r"[A-Z][a-z]{2} \d{1,2}", r"(\d+) words?\b"),
    "zh-cn/": (r"\d{4}年\d{1,2}月\d{1,2}日", r"\d{1,2}月\d{1,2}日", r"(\d+) 字"),
    "ja/":    (r"\d{4}年\d{1,2}月\d{1,2}日", r"\d{1,2}月\d{1,2}日", r"(\d+) 文字"),
}
POST = "posts/typography/"
for lang, (long_rx, short_rx, words_rx) in FORMS.items():
    where = lang or "en/"
    raw = read(lang + POST + "index.html")
    m = re.search(r"""<div class=["']?post-meta["']?>(.*?)(?:<ul class=["']?i18n_list|</div>)""", raw, re.S)
    if not m:
        fail(f"no post meta on {where}{POST}")
    meta, shown = m.group(1), plain(m.group(1))
    if not re.match(long_rx + r"(?: ·|$)", shown):
        fail(f"{where}{POST} meta reads {shown!r}; the date should take the form {long_rx}")
    tip = re.search(r"""title=["']?([^"'\s>]+)""", meta)
    if not tip or not re.fullmatch(r"\d{4}-\d{2}-\d{2}", tip.group(1)):
        fail(f"{where}{POST} date tooltip is {tip.group(1) if tip else None!r}; expected YYYY-MM-DD")
    wm = re.search(words_rx, shown)
    if not wm:
        fail(f"{where}{POST} meta shows no word count: {shown!r}")
    words = int(wm.group(1))
    body = Body()
    body.feed(raw)
    cjk = len(CJK.findall("".join(body.parts)))
    if lang and words < cjk:
        fail(f"{where}{POST} claims {words} but its body holds {cjk} Han and kana characters")
    ld = re.findall(r'"wordCount"\s*:\s*(\d+)', raw)
    if ld != [str(words)]:
        fail(f"{where}{POST} JSON-LD wordCount {ld} disagrees with the meta line's {words}")

    arch = read(lang + "archives/index.html")
    rows = re.findall(r"""class=["']?archive-meta["']?>(.*?)</div>\s*<a class=["']?entry-link["']?[^>]*?href=["']?([^"'\s>]+)""", arch, re.S)
    if not rows:
        fail(f"no archive rows on {where}archives/")
    for row, _ in rows:
        if not re.match(short_rx + r"(?: ·|$)", plain(row)):
            fail(f"{where}archives/ row reads {plain(row)!r}; the date should take the form {short_rx}")
    mine = [plain(row) for row, href in rows if href.rstrip("/").endswith(POST.rstrip("/"))]
    if len(mine) != 1:
        fail(f"{where}archives/ lists {POST} {len(mine)} times")
    am = re.search(words_rx, mine[0])
    if not am or int(am.group(1)) != words:
        fail(f"{where}archives/ row {mine[0]!r} disagrees with the post's own count of {words}")

    home = read(lang + "index.html")
    dates = re.findall(r"""<time class=["']?sg-entry__date["']? datetime=["']?([\d-]+)["']?>([^<]*)</time>""", home)
    if not dates:
        fail(f"no entry dates on the {where} homepage")
    for iso, text in dates:
        if text != iso.replace("-", "."):
            fail(f"{where} homepage prints {text!r} for {iso}")
print("check: dates and word counts — one spelling per language, CJK counted by character, the same count everywhere")
PY

# Body text settles flush left in every script, a footnote number holds to the
# word it annotates, a lone ∴ ends a section, and the meta line keeps one
# separator. Justified text stretched English word gaps to 3.42 times their
# width on the demo. In Chinese and Japanese, where a line may break between
# any two characters, a footnote number opened a line on its own in 40 of the
# width and footnote pairs sampled from 320 to 1280px on four demo posts. The
# about page said "a single ∴ marks the end of a section" while the theme set
# it as plain text, and the meta line mixed "·" and "|".
# partials/sg-content-marks.html puts U+2060 (word joiner) before each
# footnote reference and class="sg-fin" on a lone ∴.
"$SG_PY" - <<'PY'
import os, re

def fail(msg):
    print(f"check: FAIL — {msg}")
    raise SystemExit(1)

ROOT = os.environ["SG_THEME_ROOT"].rstrip("/")
justified = []
for dirpath, _, files in os.walk(os.path.join(ROOT, "assets", "css")):
    for name in sorted(files):
        if not name.endswith(".css"):
            continue
        path = os.path.join(dirpath, name)
        text = open(path, encoding="utf-8").read()
        text = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)
        for n, line in enumerate(text.split("\n"), 1):
            if re.search(r"text-align\s*:\s*justify|text-justify\s*:", line):
                justified.append(f"{os.path.relpath(path, ROOT)}:{n}")
if justified:
    fail("body text should settle flush left; justified in " + ", ".join(justified))

refs = fins = 0
loose = []
for dirpath, _, files in os.walk("public"):
    for name in files:
        if not name.endswith(".html"):
            continue
        path = os.path.join(dirpath, name)
        text = open(path, encoding="utf-8").read()
        for m in re.finditer(r"<sup id=\"?fnref", text):
            refs += 1
            if text[m.start() - 1] != "\u2060":
                loose.append(path)
        if re.search(r"<p>\s*∴\s*</p>", text):
            fail(f"{path} still sets a lone ∴ as a plain paragraph")
        fins += len(re.findall(r"<p class=\"?sg-fin\"? aria-hidden=\"?true\"?>∴</p>", text))
        for m in re.finditer(r"<div class=\"?post-meta\"?[^>]*>(.*?)</div>", text, re.S):
            shown = re.sub(r"<[^>]+>", "", m.group(1))
            if "|" in shown:
                fail(f"{path}: the meta line mixes separators: {' '.join(shown.split())[:80]!r}")
if refs == 0:
    fail("no footnote references in public/; the demo posts should carry some")
if loose:
    fail(f"{len(loose)} of {refs} footnote references can break from the word before them (no U+2060), e.g. {loose[0]}")
if fins < 3:
    fail(f"the three about pages should end on the ∴ mark; found {fins}")
print(f"check: text sits flush left, {refs} footnote numbers hold to their word, {fins} lone ∴ end their section, one meta separator")
PY

# Chinese and Japanese put no space between characters, but Hugo renders a line
# break inside a paragraph as one. Goldmark's eastAsianLineBreaks option removes
# most of those spaces, yet in Hugo 0.167.0 it also drops the break before a
# link, bold, italic or inline code, in any language: on writing-desk "curates"
# and the link after it became "curatesawesome-obsidian-zh". So the demo keeps
# the option off and writes each Chinese or Japanese paragraph on one line.
# This check fails on a line break between two Han or kana characters, or
# beside fullwidth punctuation (、。，（ carry their own spacing), in any page
# body. It reads through inline tags and footnote numbers, so a break before a
# link counts too.
"$SG_PY" - <<'PY'
import html, os, re

def fail(msg):
    print(f"check: FAIL — {msg}")
    raise SystemExit(1)

config = open("hugo.toml", encoding="utf-8").read()
if re.search(r"(?m)^\s*eastAsianLineBreaks\s*=\s*true", config):
    fail("exampleSite/hugo.toml turns on eastAsianLineBreaks, which glues English words "
         "before links and emphasis; write each Chinese or Japanese paragraph on one line instead")

WIDE = "[\u2e80-\u2fff\u3000-\u30ff\u31f0-\u31ff\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\ufe30-\ufe4f\uff00-\uffef]"
PUNCT = "[\u3001-\u3003\u3008-\u3011\u3014-\u301f\uff01-\uff0f\uff1a-\uff20\uff3b-\uff40\uff5b-\uff65]"
BREAK = r"[ \t]*\n\s*"
soft = re.compile(f"({WIDE}){BREAK}({WIDE})|({PUNCT}){BREAK}([^\\s\\x00])|([^\\s\\x00]){BREAK}({PUNCT})")
INLINE = ("a|abbr|b|bdi|bdo|cite|code|data|del|dfn|em|i|ins|kbd|mark|q|s|samp|small|"
          "span|strong|sub|sup|time|u|var|wbr")

def bodies(text):
    for start in re.finditer(r'<div class="?(?:post-content|archive-intro)"?[ >]', text):
        depth = 0
        for tag in re.finditer(r"<(/?)div\b", text[start.start():]):
            depth += -1 if tag.group(1) else 1
            if depth == 0:
                yield text[start.start(): start.start() + tag.end()]
                break

def visible(body):
    body = re.sub(r"<(pre|script|style|textarea|svg|math)\b.*?</\1>", "\0", body, flags=re.S | re.I)
    body = re.sub(r"<!--.*?-->", "", body, flags=re.S)
    body = re.sub(r"\u2060?<sup\b[^>]*\bid=\"?fnref[^>]*>.*?</sup>", "", body, flags=re.S)
    body = re.sub(f"</?(?:{INLINE})\\b[^>]*>", "", body, flags=re.I)
    body = re.sub(r"<[^>]+>", "\0", body)
    return html.unescape(body)

count = cjk_count = 0
spaced = []
for dirpath, _, files in os.walk("public"):
    for name in sorted(files):
        if not name.endswith(".html"):
            continue
        path = os.path.join(dirpath, name)
        text = open(path, encoding="utf-8").read()
        for body in bodies(text):
            count += 1
            rel = os.path.relpath(path, "public").replace(os.sep, "/")
            cjk_count += rel.startswith(("zh-cn/", "ja/"))
            for m in soft.finditer(visible(body)):
                left, right = [g for g in m.groups() if g is not None]
                spaced.append(f"public/{rel}: {left}⏎{right}")
if cjk_count < 6:
    fail(f"found only {cjk_count} zh-cn and ja page bodies in public/; the demo has more")
if spaced:
    fail(f"{len(spaced)} line breaks inside a paragraph show as a space beside Chinese or Japanese "
         f"text; write the paragraph on one line in the Markdown. First: {spaced[0]}")
print(f"check: CJK line breaks — none shows as a space beside Han, kana or fullwidth punctuation "
      f"in {count} page bodies ({cjk_count} of them zh-cn or ja)")
PY

# The external-link arrow is hand-written SVG in header.html. One dropped
# character there does not fail the build — Hugo still emits HTML and the browser
# paints no glyph — so nothing else here would notice. The demo has no external
# menu entry, so the arrow never reaches the output; assert on the template.
# Resolve the path from this script's own location so the check works whatever
# the caller's directory is.
#
# The arc needs its separators. "a2 2 0 01-2 2" and "a2 2 0 012-2" draw
# different curves; the second is what a careless retyping produces.
"$SG_PY" - <<'PY'
import os, re

ROOT = os.environ["SG_THEME_ROOT"].rstrip("/")
path = os.path.join(ROOT, "layouts", "partials", "header.html")
if not os.path.exists(path):
    print(f"check: FAIL — cannot find header.html at {path}")
    raise SystemExit(1)
raw = open(path, encoding="utf-8").read()

ARC = "M18 13v6a2 2 0 01-2 2H5"
if ARC not in raw:
    print("check: FAIL — external-link arrow path is not the expected drawing")
    print(f"check: expected the arc to start with {ARC!r}")
    raise SystemExit(1)
# The whole path as it stands:
#   M18 13v6a2 2 0 01-2 2H5a2 2 0 01-2-2V8a2 2 0 012-2h6
# The trailing arc is at risk because "a2 2 0 01-2-2" and "a2 2 0 012-2" differ
# by a single character, and only one of them draws the box the author meant.
RISK = "V8a2 2 0 012-2h6"
if RISK not in raw:
    print(f"check: FAIL — the arrow's closing arc is malformed in header.html")
    print(f"check: expected to find {RISK!r}")
    raise SystemExit(1)
print("check: external-link arrow path is intact")
PY

# Type scale: the theme sets type on nine steps, var(--sg-step--2) through
# var(--sg-step-6), defined at the top of sigil.css with a phone set in its
# 640px query. A literal size slipped into any stylesheet shows only on the page
# that uses it, and smoke.sh visits seventeen pages, so read every font-size
# declaration under assets/css and require a step. Print rules (set in pt for
# paper), code (sized in em against its own line) and SVG text (sized in the
# drawing's units) keep literal values.
"$SG_PY" - <<'PY'
import os, re, sys

ROOT = os.environ["SG_THEME_ROOT"].rstrip("/")
CSS = os.path.join(ROOT, "assets", "css")
EXEMPT = {".post-content code", ".sg-bookshelf__number", ".sg-anatomy__marker-number"}
STEP = re.compile(r"^(var\(--sg-step-(-[12]|[0-6])\)|inherit)$")


def declarations(text):
    """Yield (line, enclosing blocks, value) for each font-size declaration."""
    text = re.sub(r"/\*.*?\*/", lambda m: re.sub(r"[^\n]", " ", m.group(0)), text, flags=re.S)
    stack, start = [], 0
    for i, ch in enumerate(text):
        if ch in ";}":
            m = re.match(r"\s*font-size\s*:\s*(.+?)\s*(!important)?\s*$", text[start:i], re.S)
            if m:
                yield text.count("\n", 0, start) + 1, list(stack), " ".join(m.group(1).split())
            if ch == "}" and stack:
                stack.pop()
            start = i + 1
        elif ch == "{":
            stack.append(" ".join(text[start:i].split()))
            start = i + 1


seen, bad = 0, []
for dirpath, _, files in os.walk(CSS):
    for name in sorted(files):
        if not name.endswith(".css"):
            continue
        path = os.path.join(dirpath, name)
        rel = os.path.relpath(path, ROOT).replace(os.sep, "/")
        with open(path, encoding="utf-8") as fh:
            for line, stack, value in declarations(fh.read()):
                seen += 1
                selector = next((s for s in reversed(stack) if not s.startswith("@")), "")
                if STEP.match(value) or selector in EXEMPT:
                    continue
                if any(s.startswith("@media print") for s in stack):
                    continue
                bad.append(f"{rel}:{line} {selector} {{ font-size: {value} }}")
if seen < 50:
    print(f"check: FAIL — found only {seen} font-size declarations under {CSS}; "
          "is SG_THEME_ROOT the theme?", file=sys.stderr)
    sys.exit(1)
if bad:
    print("check: FAIL — font sizes off the nine-step scale:", file=sys.stderr)
    for entry in bad:
        print(f"  {entry}", file=sys.stderr)
    print("check: use var(--sg-step--2) … var(--sg-step-6) from the top of sigil.css",
          file=sys.stderr)
    sys.exit(1)
print(f"check: type scale — {seen} font-size declarations in assets/css, each a step "
      "of the nine or exempt (print, code, SVG text)")
PY

# RTL + opt-in overlay: the 47 i18n files include four right-to-left languages
# (ar/ckb/fa/he) — baseof emits dir from .Language.Direction, so a language
# declaring direction = "rtl" must build and carry dir=rtl on <html>. The same
# overlay turns the comments gate ON with a fake giscus block, proving the
# gate opens only under configuration. Both exist only for this check; the
# fa language is configured with no content, which is exactly the state a
# fresh RTL site starts in.
cp hugo.toml hugo.rtl-check.toml
# `comments = true` must land inside the EXISTING [params] table — a second
# [params] header is invalid TOML, and a bare dotted key appended after the
# [languages.fa] table would silently become languages.fa.params.comments.
"$SG_PY" - <<'PY'
s = open("hugo.rtl-check.toml", encoding="utf-8").read()
assert "[params]" in s, "demo config lost its [params] table"
open("hugo.rtl-check.toml", "w", encoding="utf-8").write(
    s.replace("[params]", "[params]\ncomments = true", 1))
PY
cat >> hugo.rtl-check.toml <<'EOF'

[languages.fa]
label = "فارسی"
direction = "rtl"
weight = 40

[params.giscus]
repo = "ouatis/sigil-demo"
repoId = "R_demo"
category = "Announcements"
categoryId = "DIC_demo"
EOF
if ! log="$(hugo --logLevel info --themesDir ../.. --minify --baseURL "$CHECK_BASE_URL" \
    --config hugo.rtl-check.toml --destination public-rtl-check 2>&1)"; then
    printf '%s\n' "$log" >&2
    rm -rf public-rtl-check hugo.rtl-check.toml
    fail "overlay build failed (fa language + giscus)"
fi
if bad="$(printf '%s\n' "$log" | grep -E '^(WARN|ERROR|INFO[[:space:]]+deprecated:)' || true)" && [ -n "$bad" ]; then
    printf '%s\n' "$bad" >&2
    rm -rf public-rtl-check hugo.rtl-check.toml
    fail "overlay build emitted Hugo warnings or deprecation notices (fa language + giscus)"
fi
grep -qE '<html[^>]*dir=rtl' public-rtl-check/fa/index.html \
    || { rm -rf public-rtl-check hugo.rtl-check.toml; fail "fa language built without dir=rtl on <html>"; }
grep -q 'giscus.app/client.js' public-rtl-check/posts/typography/index.html \
    || { rm -rf public-rtl-check hugo.rtl-check.toml; fail "giscus script missing with [params.giscus] + comments configured"; }
grep -qE 'data-repo="?ouatis/sigil-demo' public-rtl-check/posts/typography/index.html \
    || { rm -rf public-rtl-check hugo.rtl-check.toml; fail "giscus data-repo did not come through the config"; }
rm -rf public-rtl-check hugo.rtl-check.toml
echo "check: overlay builds — fa carries dir=rtl, giscus renders only when configured"

# Single-language contentLang + altLangs overlay: verify that a monolingual
# site can badge non-default-language posts (left of the homepage entry number,
# in post meta, and in archives), attach lang=<contentLang> to <article>, and
# render in-page .i18n_list + hreflang links from altLangs without enabling
# Hugo's full multilingual mode.
SG_MONO_TMP="$(mktemp -d)"
mkdir -p "$SG_MONO_TMP/content/posts"
cat > "$SG_MONO_TMP/hugo.toml" <<'EOF'
baseURL = "https://example.org/"
defaultContentLanguage = "zh-cn"
locale = "zh-CN"
title = "Mono Check"
theme = "hugo-theme-sigil"

[params]
mainSections = ["posts"]
ShowReadingTime = true
EOF
cat > "$SG_MONO_TMP/content/posts/en-note.md" <<'EOF'
---
title: "English Note"
date: 2026-11-29
contentLang: "en"
---

A short English note inside a Chinese-base site.
EOF
cat > "$SG_MONO_TMP/content/archives.md" <<'EOF'
---
title: "Archives"
layout: "archives"
---
EOF
cat > "$SG_MONO_TMP/content/about.md" <<'EOF'
---
title: "About"
url: "/about/"
hideArticleMeta: true
altLangs:
  - lang: en
    label: English
    url: /en/about/
---

About page with in-page alternate language link.
EOF
if ! log="$(hugo --logLevel info --source "$SG_MONO_TMP" --themesDir "$SG_THEME_ROOT/.." \
    --minify --destination "$SG_MONO_TMP/public" 2>&1)"; then
    printf '%s\n' "$log" >&2
    rm -rf "$SG_MONO_TMP"
    fail "overlay build failed (single-language contentLang + altLangs)"
fi
if bad="$(printf '%s\n' "$log" | grep -E '^(WARN|ERROR|INFO[[:space:]]+deprecated:)' || true)" && [ -n "$bad" ]; then
    printf '%s\n' "$bad" >&2
    rm -rf "$SG_MONO_TMP"
    fail "overlay build emitted Hugo warnings or deprecation notices (contentLang + altLangs)"
fi
if ! SG_MONO_DIR="$SG_MONO_TMP/public" "$SG_PY" - <<'PY'
import os, pathlib, re, sys

def fail(why):
    print(f"check: FAIL — {why}", file=sys.stderr)
    sys.exit(1)

root = pathlib.Path(os.environ["SG_MONO_DIR"])
home = (root / "index.html").read_text("utf-8")
if not re.search(r'<h3>English Note<span class="?sg-lang-badge"? lang="?en"?>EN</span></h3>', home):
    fail("contentLang overlay: homepage EN badge missing at end of entry title")

post = (root / "posts/en-note/index.html").read_text("utf-8")
if not re.search(r'<article class="?post-single"? lang="?en"?>', post):
    fail("contentLang overlay: single post missing lang=en on <article>")
if "sg-lang-badge" not in post or ">EN<" not in post:
    fail("contentLang overlay: single post missing EN badge in post_meta")

arch = (root / "archives/index.html").read_text("utf-8")
if "sg-lang-badge" not in arch or ">EN<" not in arch:
    fail("contentLang overlay: archives page missing EN badge")

about = (root / "about/index.html").read_text("utf-8")
if "i18n_list" not in about or "/en/about/" not in about:
    fail("altLangs overlay: about page missing .i18n_list link to /en/about/")
if not re.search(r'<link rel="?alternate"? hreflang="?en"? href="?https://example\.org/en/about/"?>', about):
    fail("altLangs overlay: about page missing hreflang=en link")

print("check: contentLang + altLangs overlay — badges, article lang, i18n_list, and hreflang verified")
PY
then
    rm -rf "$SG_MONO_TMP"
    fail "contentLang + altLangs overlay contract violated"
fi
rm -rf "$SG_MONO_TMP"

# Font budget: measure what ONE language's page actually loads, and hold the
# budget to the worst language. The demo is multilingual (en/zh/ja); the SC
# and JP corpus subsets are scanned from their own language's pages, so a
# Chinese reader pays Latin+SC and never touches JP, a Japanese reader pays
# Latin+JP. Summing every subset across all languages (the old behaviour)
# reported a union nobody downloads. Any referenced CSS or font that is
# missing fails the check — a dangling import must never pass silently.
"$SG_PY" - <<'PY'
import html, os, re

faces = []
missing = []
def load(path):
    if not os.path.exists(path):
        missing.append(path)
        return
    css = open(path, encoding="utf-8").read()
    for imp in re.findall(r"@import\s+url\([\"']?([^\"')]+)[\"']?\)", css):
        load(os.path.normpath(os.path.join(os.path.dirname(path), imp)))
    for block in re.findall(r"@font-face\s*\{[^}]+\}", css):
        src = re.search(r'url\(["\']?([^"\')]+\.woff2)', block)
        ur = re.search(r'unicode-range:\s*([^;}]+)', block)
        fam = re.search(r'font-family:\s*["\']?([^"\';]+)', block)
        wt = re.search(r'font-weight:\s*([^;}]+)', block)
        if not src: continue
        ranges = []
        if ur:
            for part in ur.group(1).replace("U+", "").split(","):
                bits = part.strip().split("-")
                try:
                    if len(bits) == 2: ranges.append((int(bits[0],16), int(bits[1],16)))
                    elif len(bits) == 1 and bits[0]: v=int(bits[0],16); ranges.append((v,v))
                except ValueError: pass
        fpath = os.path.normpath(os.path.join(os.path.dirname(path), src.group(1)))
        family = fam.group(1).strip() if fam else ""
        weight = wt.group(1).strip() if wt else ""
        faces.append((family, weight, ranges, fpath))
load("public/fonts/ibm-plex/result.css")
if missing:
    print(f"check: FAIL — referenced CSS not found: {missing}")
    raise SystemExit(1)
for family, weight, ranges, fpath in faces:
    if not os.path.exists(fpath):
        print(f"check: FAIL — referenced font not found: {fpath}")
        raise SystemExit(1)

def page_cost(page, stack, weights):
    raw = open(f"public/{page}", encoding="utf-8").read()
    text = html.unescape(re.sub(r"<script[\s\S]*?</script>|<style[\s\S]*?</style>", "", raw))
    cps = {ord(c) for c in text if not c.isspace()} | {0x2234}
    # For each (glyph, weight) pair the browser walks the family stack in
    # order and downloads the first @font-face whose family AND weight match
    # and whose unicode-range covers the glyph. Weight matters: a glyph set
    # in both 400 and 700 pulls both files, and stopping at the first family
    # (ignoring weight) undercounts by missing the bold face.
    needed = set()
    for c in cps:
        for w in weights:
            for fam in stack:
                for ffam, fw, franges, fpath in faces:
                    if ffam != fam or fw != w:
                        continue
                    if not franges or any(a <= c <= b for a, b in franges):
                        needed.add(fpath)
                        break
                else:
                    continue
                break
    total = sum(os.path.getsize(fp) for fp in needed)
    return total // 1024

# Mirror sigil.css stacks in stack order (first-match wins):
#   html:lang(zh) -> SC before Latin; html:lang(ja) -> JP before Latin;
#   default (en) -> SC, then JP, then Latin. A glyph both SC and JP cover
#   resolves to the earlier family. Weights present on the page are summed:
# a glyph used in body (400) and bold (700) downloads both faces.
STACKS = {
    "en":     ["IBM Plex Sans SC", "IBM Plex Sans JP", "IBM Plex Sans"],
    "zh-cn":  ["IBM Plex Sans SC", "IBM Plex Sans"],
    "ja":     ["IBM Plex Sans JP", "IBM Plex Sans"],
}
WEIGHTS = ["400", "600", "700"]
pages = {"en": "posts/typography/index.html",
         "zh-cn": "zh-cn/posts/typography/index.html",
         "ja": "ja/posts/typography/index.html"}
costs = {}
for lang, page in pages.items():
    if not os.path.exists(os.path.join("public", page)):
        print(f"check: FAIL — missing page for font budget: {page}")
        raise SystemExit(1)
    costs[lang] = page_cost(page, STACKS[lang], WEIGHTS)
worst = max(costs.values())
detail = " ".join(f"{lang}={kb}KB" for lang, kb in costs.items())

# Budget for the theme's bundled typography fonts ONLY. It gates the theme's own
# asset growth — a CJK corpus that keeps widening, an added weight, a new
# charset, a CSS error that double-downloads. It deliberately EXCLUDES
# optional third-party libraries such as KaTeX: those load only when a page
# opts in (math: true), come from a fixed vendor, and are not the theme's
# typography. Mixing them in would let a feature switch trip a "font" check
# and hide which of the two actually grew.
#
# Note the corpus is scanned SITE-WIDE, so any page that adds CJK content
# (a new About, a new essay) grows the SC/JP face for every language at
# once — the English page loads SC too. The budget must sit above the
# current worst with room for normal content growth, not flush against it.
#
# 2026-11-01: the 280 default had drifted to 278 — 2KB of headroom — and a
# trilingual About section (~100 CJK characters) cost 6KB, so a content-only
# change failed the demo deploy. Raised to 320: still a real gate (a stray
# weight or a duplicated charset jumps far more than 40KB), but wide enough
# that writing pages does not trip it.
# 2026-11-29: adding a 3rd trilingual demo post (writing-desk) grew the
# site-wide CJK corpus to 358KB; raised to 400 to keep ~40KB headroom.
budget = int(os.environ.get("FONT_BUDGET_KB", "400"))
if worst > budget:
    print(f"check: FAIL — bundled fonts worst={worst}KB > budget {budget}KB ({detail})")
    raise SystemExit(1)
print(f"check: bundled fonts worst={worst}KB <= {budget}KB ({detail})")

# Informational only (no threshold): the math pages additionally load KaTeX
# fonts, which are opt-in and vendor-fixed. How much depends on which glyphs
# the rendered formulas use (KaTeX subsets by unicode-range, like the theme
# fonts), so it is reported as a pointer rather than a static number — a
# false-precise total here would mislead. Measured ~46KB on the demo's
# typography page via a real browser.
print("check: math pages additionally load KaTeX fonts (opt-in, excluded from budget)")
PY

# README 的 Hugo 兼容徽标是静态文案,不会自己跟着 theme.toml 走:升了最低版本
# 却没改 README,等于对读者承诺一个已经不成立的版本。三份 README 共享同一枚
# 徽标文案,所以逐个断言,漏改一份也算失败。
"$SG_PY" - <<'PY'
import os, re
from pathlib import Path

root = Path(os.environ["SG_THEME_ROOT"])
declared = re.search(r'^min_version\s*=\s*"([^"]+)"', (root / "theme.toml").read_text(encoding="utf-8"), re.M)
if not declared:
    print("check: FAIL — theme.toml has no min_version")
    raise SystemExit(1)
min_version = declared.group(1)
needle = f"badge/Hugo\u2192\u2265{min_version}-"
missing = [name for name in ("README.md", "README.zh-CN.md", "README.ja.md")
           if needle not in (root / name).read_text(encoding="utf-8")]
if missing:
    print(f"check: FAIL — the Hugo badge should read {min_version} in {', '.join(missing)} (missing {needle!r})")
    raise SystemExit(1)
print(f"check: README badges match theme.toml (Hugo {min_version}, three READMEs)")
PY

# The demo describes the theme in its own words, and those words must match
# the stylesheet. From the first commit the about page and the typography post
# said "line-height 2.05, justified like a printed page" while sigil.css set
# 1.82 and, later, flush left; the colour table listed dark values the palette
# never had. exampleSite/content/api.md copies docs/api.md for the demo, and
# the copy had already dropped two front-matter params.
"$SG_PY" - <<'PY'
import difflib, os, re
from pathlib import Path

def fail(msg):
    print(f"check: FAIL — {msg}")
    raise SystemExit(1)

root = Path(os.environ["SG_THEME_ROOT"])
css = (root / "assets/css/extended/sigil.css").read_text(encoding="utf-8")
heights = [re.search(r"line-height:\s*([\d.]+)", m.group(1))
           for m in re.finditer(r"\n\s*\.post-content \{([^}]*)\}", css)]
heights = [h.group(1) for h in heights if h]
if not heights:
    fail("sigil.css sets no line-height on .post-content")
body_lh = heights[0]

pages = ["exampleSite/content/about/_index.md", "exampleSite/content/about/_index.zh-cn.md",
         "exampleSite/content/about/_index.ja.md", "exampleSite/content/posts/typography/index.md"]
for rel in pages:
    text = (root / rel).read_text(encoding="utf-8")
    said = re.findall(r"(?:line-height|行高|行送り)[\s:：]*(\d+(?:\.\d+)?)", text)
    if body_lh not in said:
        fail(f"{rel} should give the body line-height as {body_lh}, the value sigil.css sets; it says {said or 'nothing'}")
    wrong = [n for n in said if n not in heights]
    if wrong:
        fail(f"{rel} gives the body line-height as {wrong[0]}; sigil.css sets {' and '.join(heights)}")
    for word in ("justif", "两端对齐", "両端揃え"):
        if word in text.lower():
            fail(f"{rel} still calls the body {word!r}; the theme sets it flush left")

def palette(selector):
    block = re.search(re.escape(selector) + r" \{(.*?)\n\}", css, re.S)
    if not block:
        fail(f"sigil.css has no {selector} block")
    return {k: v.lower() for k, v in re.findall(r"--(sg-red|sg-green):\s*(#[0-9a-fA-F]{6})", block.group(1))}
light, dark = palette(":root"), palette(':root[data-theme="dark"]')
typo = (root / "exampleSite/content/posts/typography/index.md").read_text(encoding="utf-8")
for name, token in (("vermilion", "sg-red"), ("ink-green", "sg-green")):
    listed = [h.lower() for h in re.findall(rf"{name} `(#[0-9a-fA-F]{{6}})`", typo)]
    want = [light.get(token), dark.get(token)]
    if listed != want:
        fail(f"the typography post lists {name} as {listed}; the palette has {want} (light, dark)")

anchor = "This document defines the **public contract** of the theme."
canon = (root / "docs/api.md").read_text(encoding="utf-8")
mirror = (root / "exampleSite/content/api.md").read_text(encoding="utf-8")
if anchor not in canon or anchor not in mirror:
    fail(f"docs/api.md and exampleSite/content/api.md should both contain {anchor!r}")
a, b = canon[canon.index(anchor):], mirror[mirror.index(anchor):]
if a != b:
    diff = [line for line in difflib.unified_diff(a.splitlines(), b.splitlines(), "docs/api.md",
            "exampleSite/content/api.md", lineterm="", n=0) if not line.startswith("@@")]
    fail("exampleSite/content/api.md has drifted from docs/api.md:\n  " + "\n  ".join(diff[:8]))
print(f"check: the demo's own words match the theme — line-height {body_lh}, flush left, "
      f"the palette as sigil.css sets it, and api.md mirrored word for word")
PY

# WCAG 对比度审计:调色盘契约的一部分。node 或 bun 皆可,不许静默跳过。
if command -v node >/dev/null 2>&1; then
    node "$SG_THEME_ROOT/scripts/audit-contrast.mjs"
elif command -v bun >/dev/null 2>&1; then
    bun "$SG_THEME_ROOT/scripts/audit-contrast.mjs"
else
    fail "contrast audit needs node or bun on PATH"
fi

echo "check: all green"
