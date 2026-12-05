#!/usr/bin/env python3
"""Negative tests for the check.sh contract blocks.

Extracts each heredoc block from scripts/check.sh, runs it against a pristine
copy of exampleSite/public (must pass), then against mutated copies (must fail).
Blocks that read the theme's sources get a copy of assets/css, docs and
exampleSite/content to break instead; the deprecation blocks get real overlay
builds, made the way check.sh makes them.
"""
import contextlib
import glob as glob_mod
import io
import os
import re
import shutil
import subprocess
import sys
import tempfile
from urllib.parse import urljoin

REPO = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CHECK = os.path.join(REPO, "scripts", "check.sh")
PUBLIC = os.path.join(REPO, "exampleSite", "public")
PY = sys.executable
# check.sh builds public/ under this base URL unless CHECK_BASE_URL says otherwise.
BASE_URL = os.environ.get("CHECK_BASE_URL", "https://ouatis.com/hugo-theme-sigil/")

# check.sh emits UTF-8; mirror that so failure excerpts are readable here too.
if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(encoding="utf-8")


def blocks():
    """Return [(first_line_number, code)] for every python heredoc in check.sh."""
    lines = io.open(CHECK, encoding="utf-8").read().splitlines()
    out = []
    i = 0
    while i < len(lines):
        if lines[i].endswith("<<'PY'"):
            start = i + 1
            j = start
            while lines[j] != "PY":
                j += 1
            out.append((start + 1, "\n".join(lines[start:j]) + "\n"))
            i = j
        i += 1
    return out


def run(code, workdir, env_extra=None, args=()):
    env = dict(os.environ)
    env["SG_THEME_ROOT"] = REPO
    env["PYTHONIOENCODING"] = "utf-8"  # same as check.sh: readable failure text
    if env_extra:
        env.update(env_extra)
    return subprocess.run([PY, "-c", code, *args], cwd=workdir, env=env,
                          capture_output=True, text=True,
                          encoding="utf-8", errors="replace")


def mutate_read(path, old, new):
    text = io.open(path, encoding="utf-8").read()
    assert old in text, "mutation target missing in %s" % path
    io.open(path, "w", encoding="utf-8", newline="").write(text.replace(old, new, 1))


@contextlib.contextmanager
def mutated(path, change):
    """Write change(original text) to path for the duration of a case."""
    orig = io.open(path, encoding="utf-8", newline="").read()
    new = change(orig)
    assert new != orig, "mutation changed nothing in %s" % path
    io.open(path, "w", encoding="utf-8", newline="").write(new)
    try:
        yield
    finally:
        io.open(path, "w", encoding="utf-8", newline="").write(orig)


def overlay_build(config, dest):
    """Build the demo with an overlay config the way check.sh does; return the log."""
    r = subprocess.run(
        ["hugo", "--logLevel", "info", "--themesDir", "../..", "--minify",
         "--baseURL", BASE_URL, "--config", config, "--destination", dest],
        cwd=os.path.join(REPO, "exampleSite"), stdout=subprocess.PIPE,
        stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    assert r.returncode == 0, "overlay build failed: " + r.stdout[-400:]
    return r.stdout


def last_error(r):
    lines = r.stderr.strip().splitlines()
    return lines[-1][:110] if lines else ""


def design_contracts(code, expect):
    """The 0.15.0 blocks: dates, type scale, marks, CJK breaks, share image, copy, deprecations."""
    with tempfile.TemporaryDirectory() as tmp:
        shutil.copytree(PUBLIC, os.path.join(tmp, "public"))
        shutil.copy2(os.path.join(REPO, "exampleSite", "hugo.toml"), os.path.join(tmp, "hugo.toml"))
        # Blocks that read the theme through SG_THEME_ROOT get a copy they may break.
        theme = os.path.join(tmp, "theme")
        for part in (os.path.join("assets", "css"), "docs", os.path.join("exampleSite", "content")):
            shutil.copytree(os.path.join(REPO, part), os.path.join(theme, part))
        on_copy = {"SG_THEME_ROOT": theme}

        def pub(*parts):
            return os.path.join(tmp, "public", *parts)

        def src(*parts):
            return os.path.join(theme, *parts)

        def append(text):
            return lambda s: s + text

        def fails(name, block, *, env=None, args=()):
            r = run(code[block], tmp, env, args)
            expect(name, r.returncode != 0, last_error(r))

        def passes(block, *, env=None, args=()):
            r = run(code[block], tmp, env, args)
            expect("clean build passes", r.returncode == 0,
                   (r.stdout.strip() or last_error(r))[-90:])

        print("dates and word counts block")
        passes("dates")
        # 31. a Chinese post spells its date the English way again
        with mutated(pub("zh-cn", "posts", "typography", "index.html"),
                     lambda s: re.sub(r"\d{4}年\d{1,2}月\d{1,2}日", "January 14, 2026", s, count=1)):
            fails("English date on a zh-cn post fails", "dates")
        # 32. the meta line undercounts the characters (the .WordCount bug)
        with mutated(pub("zh-cn", "posts", "typography", "index.html"),
                     lambda s: re.sub(r"\d+(\s|&nbsp;)字", r"1\1字", s, count=1)):
            fails("CJK count below the characters on the page fails", "dates")

        print("type scale block")
        passes("scale")
        # 33. a literal size outside the nine steps
        with mutated(src("assets", "css", "extended", "sigil.css"),
                     append("\n.sg-negative-test { font-size: 13px; }\n")):
            fails("a font-size off the scale fails", "scale", env=on_copy)

        print("flush-left, footnote and end-mark block")
        passes("marks")
        # 34. justified text comes back
        with mutated(src("assets", "css", "extended", "sigil.css"),
                     append("\n.sg-negative-test { text-align: justify; }\n")):
            fails("text-align: justify fails", "marks", env=on_copy)
        # 35. a footnote number loses the word joiner that holds it to its word
        with mutated(pub("zh-cn", "posts", "typography", "index.html"),
                     lambda s: s.replace("\u2060<sup id", "<sup id", 1)):
            fails("footnote number without U+2060 fails", "marks")
        # 36. a lone ∴ goes back to being a plain paragraph
        with mutated(pub("about", "index.html"),
                     lambda s: re.sub(r'<p class="?sg-fin"? aria-hidden="?true"?>∴</p>',
                                      "<p>∴</p>", s, count=1)):
            fails("lone ∴ set as a plain paragraph fails", "marks")
        # 37. the meta line mixes separators again
        with mutated(pub("posts", "typography", "index.html"),
                     lambda s: re.sub(r'(<div class="?post-meta"?[^>]*>)', r"\1x | ", s, count=1)):
            fails("| in the meta line fails", "marks")

        print("CJK line-break block")
        passes("cjk")

        def wrap_two_han(s):
            start = re.search(r'<div class="?post-content', s).end()
            m = re.compile("[\u4e00-\u9fff]{2}").search(s, start)
            return s[:m.start() + 1] + "\n" + s[m.start() + 1:]

        # 38. a hard-wrapped line between two Han characters renders as a space
        with mutated(pub("zh-cn", "posts", "typography", "index.html"), wrap_two_han):
            fails("line break between two Han characters fails", "cjk")
        # 39. the demo turns on the Goldmark option that glues English words
        with mutated(os.path.join(tmp, "hugo.toml"),
                     append("\n[markup.goldmark.extensions.cjk]\n  enable = true\n"
                            "  eastAsianLineBreaks = true\n")):
            fails("eastAsianLineBreaks on fails", "cjk")

        print("share image block")
        passes("share", args=(BASE_URL,))
        # 40. the image URL loses the subpath (a leading slash in params.images)
        with mutated(pub("index.html"),
                     lambda s: s.replace(BASE_URL + "og-card.png",
                                         urljoin(BASE_URL, "/og-card.png"), 1)):
            fails("og:image without the subpath fails", "share", args=(BASE_URL,))
        # 41. the image itself is missing
        card = pub("og-card.png")
        os.rename(card, card + ".off")
        try:
            fails("missing og-card.png fails", "share", args=(BASE_URL,))
        finally:
            os.rename(card + ".off", card)
        # 42. the build draws a per-page card again
        stray = pub("og", "base_hu_negative.png")
        os.makedirs(os.path.dirname(stray), exist_ok=True)
        open(stray, "wb").close()
        try:
            fails("a per-page card in the demo build fails", "share", args=(BASE_URL,))
        finally:
            os.remove(stray)
        size_meta = r'<meta property="?og:image:(?:width|height)"? content="?\d+"?>\s*'

        # 52. the size printed ahead of the image, as 0.14 did
        def size_first(s):
            s, n = re.subn(size_meta, "", s)
            assert n == 2, "expected one og:image width and height on the homepage"
            return s.replace("<title>", '<meta property="og:image:width" content="1200">'
                             '<meta property="og:image:height" content="630"><title>', 1)
        with mutated(pub("index.html"), size_first):
            fails("a size ahead of its og:image fails", "share", args=(BASE_URL,))
        # 53. a size that is not the file's
        with mutated(pub("index.html"),
                     lambda s: re.sub(r'(og:image:width"? content="?)1200', r"\g<1>1201", s, count=1)):
            fails("og:image:width that is not the file's fails", "share", args=(BASE_URL,))

        def with_alt(alt):
            return lambda s: re.sub(r'<meta property="?og:image:height"? content="?630"?>',
                                    lambda m: m.group(0) + '<meta property="og:image:alt" '
                                    'content="%s">' % alt, s, count=1)
        # 54. the old alt, built from a description the demo never sets
        with mutated(pub("index.html"), with_alt("SIGIL — ")):
            fails("og:image:alt with an empty part fails", "share", args=(BASE_URL,))
        # 55. any alt on the site share image: the config never says what it shows
        with mutated(pub("index.html"), with_alt("The SIGIL share card")):
            fails("alt on the site share image fails", "share", args=(BASE_URL,))
        # 56. the size left out although the file is in the build
        with mutated(pub("index.html"), lambda s: re.sub(size_meta, "", s)):
            fails("og:image without its size fails", "share", args=(BASE_URL,))

        print("demo copy block")
        passes("copy")
        # 43. the about page gives the old line-height
        with mutated(src("exampleSite", "content", "about", "_index.md"),
                     lambda s: s.replace("1.82", "2.05", 1)):
            fails("about page line-height 2.05 fails", "copy", env=on_copy)
        # 44. the palette table lists a dark colour the theme does not have
        with mutated(src("exampleSite", "content", "posts", "typography", "index.md"),
                     lambda s: s.replace("#cf796c", "#e07061", 1)):
            fails("wrong dark vermilion in the table fails", "copy", env=on_copy)
        # 45. the demo's copy of docs/api.md drifts
        with mutated(src("exampleSite", "content", "api.md"),
                     lambda s: s.replace("`searchHidden`", "`searchHide`", 1)):
            fails("api.md mirror drift fails", "copy", env=on_copy)

        print("deprecated params block")
        r = run(code["deprecated-config"], tmp)
        assert r.returncode == 0, "overlay config writer failed: " + r.stderr[-300:]
        loud = overlay_build(os.path.join(tmp, "hugo.deprecated-check.toml"),
                             os.path.join(tmp, "public-deprecated-check"))
        quiet = overlay_build(os.path.join(tmp, "hugo.deprecated-quiet-check.toml"),
                              os.path.join(tmp, "public-deprecated-quiet-check"))
        passes("deprecated", env={"SG_LOUD_LOG": loud, "SG_QUIET_LOG": quiet})
        no_warn = "\n".join(line for line in loud.splitlines()
                            if not re.match(r"WARN|ignoreLogs", line))
        first_warn = next(line for line in loud.splitlines() if line.startswith("WARN"))
        # 46. the params stop warning
        fails("deprecated params without warnings fail", "deprecated",
              env={"SG_LOUD_LOG": no_warn, "SG_QUIET_LOG": quiet})
        # 47. something else warns as well
        fails("an unrelated warning fails", "deprecated",
              env={"SG_LOUD_LOG": loud + "\nWARN  something else", "SG_QUIET_LOG": quiet})
        # 48. ignoreLogs no longer silences them
        fails("warnings that ignoreLogs cannot silence fail", "deprecated",
              env={"SG_LOUD_LOG": loud, "SG_QUIET_LOG": quiet + "\n" + first_warn})
        # 49. a deprecated param starts changing the homepage
        with mutated(os.path.join(tmp, "public-deprecated-check", "index.html"),
                     lambda s: s.replace("<title>", "<title>x", 1)):
            fails("homepage changed by a deprecated param fails", "deprecated",
                  env={"SG_LOUD_LOG": loud, "SG_QUIET_LOG": quiet})

        print("deprecated OG card block")
        r = run(code["ogcard-config"], tmp)
        assert r.returncode == 0, "overlay config writer failed: " + r.stderr[-300:]
        og_log = overlay_build(os.path.join(tmp, "hugo.ogcard-check.toml"),
                               os.path.join(tmp, "public-ogcard-check"))
        passes("ogcard", env={"SG_OG_LOG": og_log})
        # 50. the card params stop warning
        fails("OG card params without warnings fail", "ogcard",
              env={"SG_OG_LOG": "\n".join(line for line in og_log.splitlines()
                                          if not re.match(r"WARN|ignoreLogs", line))})
        # 51. the card stops being drawn before 1.0.0
        with mutated(os.path.join(tmp, "public-ogcard-check", "posts", "what-can-change",
                                  "index.html"),
                     lambda s: s.replace("og/base_hu_", "og/static_")):
            fails("card no longer drawn fails", "ogcard", env={"SG_OG_LOG": og_log})
        card_page = os.path.join(tmp, "public-ogcard-check", "posts", "what-can-change",
                                 "index.html")
        # 57. the card's alt no longer reads the words drawn on it
        with mutated(card_page,
                     lambda s: re.sub(r'(og:image:alt"? content=)(?:"[^"]*"|[^\s>]+)',
                                      lambda m: m.group(1) + '"SIGIL — "', s, count=1)):
            fails("card alt that is not the card's words fails", "ogcard",
                  env={"SG_OG_LOG": og_log})
        # 58. the card claims a size it does not have
        with mutated(card_page,
                     lambda s: re.sub(r'(og:image:width"? content="?)1200', r"\g<1>1201", s, count=1)):
            fails("card size that is not the card's fails", "ogcard", env={"SG_OG_LOG": og_log})


def main():
    feed_code = None
    meta_code = None
    llms_code = None
    assets_code = None
    fulltext_code = None
    search_code = None
    for lineno, code in blocks():
        if "JSON Feed" in code and "pubDate" in code:
            feed_code = code
        if "ld+json" in code and "noopener" in code:
            meta_code = code
        if "llms-full" in code and "All posts" in code:
            llms_code = code
        if "console.log" in code and "assets/js" in code:
            assets_code = code
        if "content:encoded" in code and "ShowFullTextinRSS" in code:
            fulltext_code = code
        if "index.json" in code and "readingtime" in code:
            search_code = code
    assert (feed_code and meta_code and llms_code and assets_code
            and fulltext_code and search_code), (
        "could not locate all six blocks: "
        f"feed={bool(feed_code)} meta={bool(meta_code)} "
        f"llms={bool(llms_code)} assets={bool(assets_code)} "
        f"fulltext={bool(fulltext_code)} search={bool(search_code)}"
    )
    markers = {
        "dates": "check: dates and word counts",
        "scale": "font-size declarations in assets/css",
        "marks": "footnote numbers hold to their word",
        "cjk": "check: CJK line breaks",
        "share": "check: share image",
        "copy": "the demo's own words match the theme",
        "deprecated-config": "hugo.deprecated-quiet-check.toml",
        "deprecated": "check: deprecated params",
        "ogcard-config": "hugo.ogcard-check.toml",
        "ogcard": "check: deprecated OG card",
    }
    design_code = {}
    for name, marker in markers.items():
        found = [code for _, code in blocks() if marker in code]
        assert len(found) == 1, (
            f"expected one check.sh block containing {marker!r}, found {len(found)}")
        design_code[name] = found[0]

    failures = []

    def expect(name, ok, detail=""):
        print(("  PASS  " if ok else "  FAIL  ") + name + (("  " + detail) if detail else ""))
        if not ok:
            failures.append(name)

    with tempfile.TemporaryDirectory() as tmp:
        base = os.path.join(tmp, "public")
        shutil.copytree(PUBLIC, base)

        print("feeds block")
        r = run(feed_code, tmp)
        expect("clean public passes", r.returncode == 0, r.stdout.strip()[-80:])

        # 1. bad pubDate
        candidates = sorted(
            os.path.join(dp, f)
            for dp, _, fs in os.walk(os.path.join(tmp, "public"))
            for f in fs if f == "index.xml"
        )
        bad = next((c for c in candidates
                    if "<pubDate>" in io.open(c, encoding="utf-8").read()), None)
        assert bad, "no RSS feed with items found"
        orig = io.open(bad, encoding="utf-8").read()
        mutated = re.sub(r"<pubDate>[^<]+</pubDate>", "<pubDate>yesterday</pubDate>", orig, count=1)
        io.open(bad, "w", encoding="utf-8", newline="").write(mutated)
        r = run(feed_code, tmp)
        expect("bad pubDate fails", r.returncode != 0, r.stderr.strip().splitlines()[-1][:90] if r.stderr.strip() else "")
        io.open(bad, "w", encoding="utf-8", newline="").write(orig)

        # 2. missing atom:link self
        mutated = re.sub(r'<atom:link[^>]*/>', "", orig, count=1)
        io.open(bad, "w", encoding="utf-8", newline="").write(mutated)
        r = run(feed_code, tmp)
        expect("missing atom:self fails", r.returncode != 0)
        io.open(bad, "w", encoding="utf-8", newline="").write(orig)

        # 3. broken XML
        io.open(bad, "w", encoding="utf-8", newline="").write(orig[:-20])
        r = run(feed_code, tmp)
        expect("malformed RSS fails", r.returncode != 0)
        io.open(bad, "w", encoding="utf-8", newline="").write(orig)

        # 4. JSON Feed wrong version
        feed = os.path.join(tmp, "public", "feed.json")
        orig_feed = io.open(feed, encoding="utf-8").read()
        mutate_read(feed, '"version":"https://jsonfeed.org/version/1.1"', '"version":"https://jsonfeed.org/version/1.0"')
        r = run(feed_code, tmp)
        expect("wrong JSON Feed version fails", r.returncode != 0)
        io.open(feed, "w", encoding="utf-8", newline="").write(orig_feed)

        # 5. duplicate ids in JSON Feed
        import json
        data = json.loads(orig_feed)
        data["items"][1]["id"] = data["items"][0]["id"]
        io.open(feed, "w", encoding="utf-8", newline="").write(json.dumps(data))
        r = run(feed_code, tmp)
        expect("duplicate item ids fail", r.returncode != 0)
        io.open(feed, "w", encoding="utf-8", newline="").write(orig_feed)

        print("metadata block")
        r = run(meta_code, tmp)
        expect("clean public passes", r.returncode == 0, r.stdout.strip()[-80:])

        post = os.path.join(tmp, "public", "posts", "what-can-change", "index.html")
        if not os.path.exists(post):
            post = sorted(
                os.path.join(dp, f)
                for dp, _, fs in os.walk(os.path.join(tmp, "public"))
                for f in fs if f == "index.html" and "/posts/" in dp
            )[0]
        orig_post = io.open(post, encoding="utf-8").read()

        # 6. broken JSON-LD
        idx = orig_post.find('{"@context":"https://schema.org","@type":"BlogPosting"')
        assert idx != -1, "BlogPosting block not found"
        mutated = orig_post[:idx] + orig_post[idx:].replace("}", "", 1)
        io.open(post, "w", encoding="utf-8", newline="").write(mutated)
        r = run(meta_code, tmp)
        expect("broken JSON-LD fails", r.returncode != 0)
        io.open(post, "w", encoding="utf-8", newline="").write(orig_post)

        # 7. target=_blank without rel
        mutated = re.sub(r'<a [^>]*target=_blank[^>]*>',
                         lambda m: re.sub(r"\s*rel=['\"][^'\"]*['\"]", "", m.group(0)),
                         orig_post, count=1)
        io.open(post, "w", encoding="utf-8", newline="").write(mutated)
        r = run(meta_code, tmp)
        expect("target=_blank without rel fails", r.returncode != 0)
        io.open(post, "w", encoding="utf-8", newline="").write(orig_post)

        # 8. post-content external link loses sg-ext
        mutated = orig_post.replace("class=sg-ext", "", 1).replace('class="sg-ext"', "", 1)
        io.open(post, "w", encoding="utf-8", newline="").write(mutated)
        r = run(meta_code, tmp)
        expect("missing sg-ext fails", r.returncode != 0)
        io.open(post, "w", encoding="utf-8", newline="").write(orig_post)

        # 9. internal link wrongly tagged sg-ext: take a real sg-ext
        # anchor inside post content and point it back at the site host.
        # The host comes from the page canonical so this survives a baseURL
        # change (the harness must not hard-code the demo domain).
        canon = re.search(r'<link rel=canonical href=["\']?(https://[^/"\' >]+)', orig_post)
        assert canon, "no canonical link on the post page"
        site_origin = canon.group(1)
        hit = re.search(r'<a href=(https://[^/ >]+)([^ >]*) class=sg-ext>', orig_post)
        assert hit, "no sg-ext anchor to repoint"
        mutated = orig_post.replace(
            hit.group(0),
            "<a href=%s%s class=sg-ext>" % (site_origin, hit.group(2)),
            1,
        )
        io.open(post, "w", encoding="utf-8", newline="").write(mutated)
        r = run(meta_code, tmp)
        expect("internal link with sg-ext fails", r.returncode != 0)
        io.open(post, "w", encoding="utf-8", newline="").write(orig_post)

        # 10. non-schema.org @context
        mutated = orig_post.replace('"@context":"https://schema.org"', '"@context":"https://example.com"', 1)
        io.open(post, "w", encoding="utf-8", newline="").write(mutated)
        r = run(meta_code, tmp)
        expect("wrong @context fails", r.returncode != 0)
        io.open(post, "w", encoding="utf-8", newline="").write(orig_post)

        # 11. the post block loses its id — the anchor every selector relies on
        assert "id=ld-post" in orig_post, "post block has no id=ld-post to remove"
        mutated = orig_post.replace("id=ld-post", "", 1)
        io.open(post, "w", encoding="utf-8", newline="").write(mutated)
        r = run(meta_code, tmp)
        expect("missing JSON-LD id fails", r.returncode != 0)
        io.open(post, "w", encoding="utf-8", newline="").write(orig_post)

        # 12. the homepage block is still an Organization but under another id
        home = os.path.join(tmp, "public", "index.html")
        orig_home = io.open(home, encoding="utf-8").read()
        assert "id=ld-org" in orig_home, "homepage block has no id=ld-org to rename"
        io.open(home, "w", encoding="utf-8", newline="").write(orig_home.replace("id=ld-org", "id=ld-home", 1))
        r = run(meta_code, tmp)
        expect("wrong homepage JSON-LD id fails", r.returncode != 0)
        io.open(home, "w", encoding="utf-8", newline="").write(orig_home)

        # 13. wordCount demoted back to a string
        mutated, hits = re.subn(r'"wordCount":(\d+)', r'"wordCount":"\1"', orig_post, count=1)
        assert hits == 1, "post block has no numeric wordCount to quote"
        io.open(post, "w", encoding="utf-8", newline="").write(mutated)
        r = run(meta_code, tmp)
        expect("quoted wordCount fails", r.returncode != 0)
        io.open(post, "w", encoding="utf-8", newline="").write(orig_post)

        print("llms-full block")
        r = run(llms_code, tmp)
        expect("clean public passes", r.returncode == 0, r.stdout.strip()[-80:])

        full = os.path.join(tmp, "public", "llms-full.txt")
        index = os.path.join(tmp, "public", "llms.txt")
        orig_full = io.open(full, encoding="utf-8").read()
        orig_index = io.open(index, encoding="utf-8").read()

        # 14. llms-full.txt removed entirely
        os.remove(full)
        r = run(llms_code, tmp)
        expect("missing llms-full.txt fails", r.returncode != 0)
        io.open(full, "w", encoding="utf-8", newline="").write(orig_full)

        # 15. a post section is missing from the full text
        headings = re.findall(r"^## (.+)$", orig_full, re.M)
        assert headings, "llms-full.txt has no post sections"
        victim = [h for h in headings if not h.startswith("Pages")][0]
        mutated = orig_full.replace("## " + victim, "## " + victim + " (renamed)", 1)
        io.open(full, "w", encoding="utf-8", newline="").write(mutated)
        r = run(llms_code, tmp)
        expect("missing per-post section fails", r.returncode != 0)
        io.open(full, "w", encoding="utf-8", newline="").write(orig_full)

        # 16. llms.txt stops advertising the full text
        mutated = re.sub(r"^- \[llms-full\.txt\].*\n", "", orig_index, count=1, flags=re.M)
        assert mutated != orig_index, "llms.txt has no llms-full link to remove"
        io.open(index, "w", encoding="utf-8", newline="").write(mutated)
        r = run(llms_code, tmp)
        expect("llms.txt without the llms-full link fails", r.returncode != 0)
        io.open(index, "w", encoding="utf-8", newline="").write(orig_index)

        # 17. an HTML entity survives into the plain-text body
        mutated = orig_full.replace("\n\n", "\n\n&#34;quoted&#34; ", 1)
        assert mutated != orig_full, "llms-full.txt has no blank line to seed"
        io.open(full, "w", encoding="utf-8", newline="").write(mutated)
        r = run(llms_code, tmp)
        expect("HTML entity in llms-full fails", r.returncode != 0)
        io.open(full, "w", encoding="utf-8", newline="").write(orig_full)

        print("assets block")
        r = run(assets_code, tmp)
        expect("clean public passes", r.returncode == 0, r.stdout.strip()[-80:])

        # 18. a stray console.log reaches the shipped bundle
        bundle = sorted(glob_mod.glob(os.path.join(tmp, "public", "assets", "js", "*.js")))[0]
        orig_bundle = io.open(bundle, encoding="utf-8").read()
        io.open(bundle, "w", encoding="utf-8", newline="").write(orig_bundle + "\nconsole.log(x);\n")
        r = run(assets_code, tmp)
        expect("console.log in a bundle fails", r.returncode != 0)
        io.open(bundle, "w", encoding="utf-8", newline="").write(orig_bundle)

        print("full-text RSS block")
        # Reproduce just enough of check.sh's overlay: turn the gate on in a
        # throwaway config and build once, so there is a real <content:encoded>
        # feed to mutate. Without a build the block would only ever see
        # gate-closed output and pass vacuously.
        ft_dir = os.path.join(tmp, "fulltext")
        cfg = os.path.join(tmp, "hugo.fulltext-check.toml")
        democonf = io.open(os.path.join(REPO, "exampleSite", "hugo.toml"),
                           encoding="utf-8").read()
        assert "[params]" in democonf, "demo config lost its [params] table"
        io.open(cfg, "w", encoding="utf-8", newline="").write(
            democonf.replace("[params]", "[params]\nShowFullTextinRSS = true", 1))
        build = subprocess.run(
            ["hugo", "--themesDir", "../..", "--minify", "--quiet",
             "--baseURL", "https://example.org/",
             "--config", cfg, "--destination", ft_dir],
            cwd=os.path.join(REPO, "exampleSite"),
            capture_output=True, text=True, encoding="utf-8", errors="replace")
        assert build.returncode == 0, "overlay build failed: " + build.stderr[-400:]
        env_ft = {"SG_FULLTEXT_DIR": ft_dir}

        r = run(fulltext_code, tmp, env_ft)
        expect("clean overlay passes", r.returncode == 0, r.stdout.strip()[-80:])

        feed_path = os.path.join(ft_dir, "index.xml")
        orig_ft = io.open(feed_path, encoding="utf-8").read()

        # 19. the content: namespace goes missing — the unbound-prefix bug
        assert "xmlns:content=" in orig_ft, "full-text feed declares no xmlns:content"
        io.open(feed_path, "w", encoding="utf-8", newline="").write(
            re.sub(r'\s+xmlns:content="[^"]*"', "", orig_ft, count=1))
        r = run(fulltext_code, tmp, env_ft)
        expect("undeclared content: namespace fails", r.returncode != 0)
        io.open(feed_path, "w", encoding="utf-8", newline="").write(orig_ft)

        # 20. one item loses its body
        mutated = re.sub(r"<content:encoded>.*?</content:encoded>", "", orig_ft,
                         count=1, flags=re.S)
        assert mutated != orig_ft, "no content:encoded element to drop"
        io.open(feed_path, "w", encoding="utf-8", newline="").write(mutated)
        r = run(fulltext_code, tmp, env_ft)
        expect("missing content:encoded fails", r.returncode != 0)
        io.open(feed_path, "w", encoding="utf-8", newline="").write(orig_ft)

        # 21. the gate degrades to re-emitting the summary as "full text"
        saved = {}
        for path in glob_mod.glob(os.path.join(ft_dir, "**", "index.xml"),
                                   recursive=True):
            text = io.open(path, encoding="utf-8").read()
            saved[path] = text

            def shrink(item):
                desc = re.search(r"<description>(.*?)</description>", item, re.S)
                body = desc.group(1) if desc else ""
                return re.sub(
                    r"(<content:encoded><!\[CDATA\[).*?(\]\]></content:encoded>)",
                    lambda m: m.group(1) + body + m.group(2), item, flags=re.S)

            io.open(path, "w", encoding="utf-8", newline="").write(
                re.sub(r"<item>.*?</item>", lambda m: shrink(m.group(0)), text, flags=re.S))
        r = run(fulltext_code, tmp, env_ft)
        expect("body degraded to the summary fails", r.returncode != 0)
        for path, text in saved.items():
            io.open(path, "w", encoding="utf-8", newline="").write(text)

        print("search index block")
        r = run(search_code, tmp)
        expect("clean public passes", r.returncode == 0, r.stdout.strip()[-80:])

        idx_path = os.path.join(tmp, "public", "index.json")
        orig_idx = io.open(idx_path, encoding="utf-8").read()
        entries = json.loads(orig_idx)

        def write_idx(data):
            io.open(idx_path, "w", encoding="utf-8", newline="").write(
                json.dumps(data, ensure_ascii=False))

        # 22. an entity survives into the plain-text body (the .Plain bug)
        data = json.loads(orig_idx)
        data[0]["content"] = "theme&rsquo;s contract " + data[0]["content"]
        write_idx(data)
        r = run(search_code, tmp)
        expect("HTML entity in index content fails", r.returncode != 0,
               r.stderr.strip().splitlines()[-1][:90] if r.stderr.strip() else "")

        # 23. a required field disappears from an entry
        data = json.loads(orig_idx)
        del data[0]["permalink"]
        write_idx(data)
        r = run(search_code, tmp)
        expect("missing permalink in an entry fails", r.returncode != 0)

        # 24. two entries claim the same permalink
        data = json.loads(orig_idx)
        data[1]["permalink"] = data[0]["permalink"]
        write_idx(data)
        r = run(search_code, tmp)
        expect("duplicate permalink fails", r.returncode != 0)

        # 25. the file stops being JSON at all
        io.open(idx_path, "w", encoding="utf-8", newline="").write(orig_idx.rstrip()[:-1])
        r = run(search_code, tmp)
        expect("truncated index.json fails", r.returncode != 0)
        io.open(idx_path, "w", encoding="utf-8", newline="").write(orig_idx)

        # 26. one language loses its index entirely
        ja = os.path.join(tmp, "public", "ja", "index.json")
        orig_ja = io.open(ja, encoding="utf-8").read()
        os.remove(ja)
        r = run(search_code, tmp)
        expect("missing per-language index fails", r.returncode != 0)
        io.open(ja, "w", encoding="utf-8", newline="").write(orig_ja)

    print("font hash manifest")
    font_script = os.path.join(REPO, "scripts", "ci", "check-font-hashes.py")
    font_build = io.open(os.path.join(REPO, "scripts", "build-fonts.sh"), encoding="utf-8").read()
    font_manifest = io.open(os.path.join(REPO, "scripts", "ci", "fonts.sha256"), encoding="utf-8").read()
    version = re.search(r'^IBM_PLEX_VERSION="([^"]+)"', font_build, re.MULTILINE).group(1)

    with tempfile.TemporaryDirectory() as ftmp:
        fbuild = os.path.join(ftmp, "build-fonts.sh")
        fman = os.path.join(ftmp, "fonts.sha256")

        def run_font(build_text, manifest_text):
            io.open(fbuild, "w", encoding="utf-8", newline="").write(build_text)
            io.open(fman, "w", encoding="utf-8", newline="").write(manifest_text)
            return subprocess.run(
                [PY, font_script, "--build-script", fbuild, "--manifest", fman],
                capture_output=True, text=True, encoding="utf-8", errors="replace")

        first = next(line for line in font_manifest.splitlines()
                     if line and not line.startswith("#"))

        r = run_font(font_build, font_manifest)
        expect("pinned manifest passes", r.returncode == 0, r.stdout.strip()[-80:])

        # 27. a version bump that forgets the manifest
        bumped = font_build.replace('IBM_PLEX_VERSION="%s"' % version,
                                    'IBM_PLEX_VERSION="99.0.0"', 1)
        r = run_font(bumped, font_manifest)
        expect("version bump without a hash fails", r.returncode != 0,
               (r.stdout.strip().splitlines() or [""])[0][:90])

        # 28. a package loses its line
        r = run_font(font_build, font_manifest.replace(first + "\n", "", 1))
        expect("missing package hash fails", r.returncode != 0)

        # 29. the previous version is left behind after a bump
        r = run_font(font_build, font_manifest + "0" * 64 + "  plex-sans-0.9.0.tgz\n")
        expect("stale version line fails", r.returncode != 0)

        # 30. a truncated hash
        r = run_font(font_build, font_manifest.replace(first[0:64], first[0:63], 1))
        expect("truncated hash fails", r.returncode != 0)

    design_contracts(design_code, expect)

    print()
    if failures:
        print("NEGATIVE TESTS FAILED: " + ", ".join(failures))
        return 1
    print("all negative tests pass")
    return 0


if __name__ == "__main__":
    sys.exit(main())
