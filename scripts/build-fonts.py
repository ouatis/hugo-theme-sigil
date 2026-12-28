#!/usr/bin/env python3
"""Unified IBM Plex Sans font builder for SIGIL and downstream Hugo sites.

Modes:
  full    (default) Latin (4 styles) + official split SC + JP
  latin           Latin-only bootstrap (Regular, Italic, Bold, BoldItalic)
  corpus          Latin + corpus-subsetted SC and/or JP (with optional core/tail
                  tiering, bold-context subsetting, content hashing, and OG TTF)

Usage examples:
  python scripts/build-fonts.py latin
  python scripts/build-fonts.py corpus --site-dir exampleSite
  python scripts/build-fonts.py corpus --site-dir . --html-dir public --langs sc \\
      --data-file data/fonts.json --hash --preload-core \\
      --og-font assets/fonts/og/og-card.ttf
"""

from __future__ import annotations

import argparse
import collections
import concurrent.futures
import glob
import hashlib
import json
import os
import re
import shutil
import string
import subprocess
import sys
import tarfile
import tempfile
import urllib.request
from html.parser import HTMLParser
from pathlib import Path

IBM_PLEX_VERSION = "1.1.0"
PACKAGES = ("plex-sans", "plex-sans-sc", "plex-sans-jp")

REPO_ROOT = Path(__file__).resolve().parent.parent
MANIFEST_PATH = Path(__file__).resolve().parent / "ci" / "fonts.sha256"
DEFAULT_CORE_FILE = Path(__file__).resolve().parent / "ci" / "sc-core-1500.txt"
DEFAULT_LAYOUT_FEATURES = "kern,locl,halt,palt,cpct,chws"

# Strictly 4 styles across Latin & CJK (no SemiBold / SemiBoldItalic).
LATIN_STYLES = (
    ("Regular", "normal", 400),
    ("Italic", "italic", 400),
    ("Bold", "normal", 700),
    ("BoldItalic", "italic", 700),
)
CJK_WEIGHTS = (("Regular", 400), ("Bold", 700))

LANG_META = {
    "sc": {
        "pkg": "plex-sans-sc",
        "family": "IBM Plex Sans SC",
        "prefix": "IBMPlexSansSC",
    },
    "jp": {
        "pkg": "plex-sans-jp",
        "family": "IBM Plex Sans JP",
        "prefix": "IBMPlexSansJP",
    },
}

FALLBACK_CSS = """\
/* metric-adjusted fallbacks (computed against IBM Plex Sans 1.1.0 OS/2 & hhea metrics) */
@font-face {
  font-family: "IBM Plex Sans Fallback";
  src: local("Arial"), local("Helvetica Neue"), local("Segoe UI");
  font-style: normal;
  font-weight: 400;
  size-adjust: 103.29%;
  ascent-override: 99.23%;
  descent-override: 26.62%;
  line-gap-override: 0%;
}
@font-face {
  font-family: "IBM Plex Sans Fallback";
  src: local("Arial Italic"), local("Arial"), local("Helvetica Neue Italic"), local("Segoe UI Italic");
  font-style: italic;
  font-weight: 400;
  size-adjust: 103.29%;
  ascent-override: 99.23%;
  descent-override: 26.62%;
  line-gap-override: 0%;
}
@font-face {
  font-family: "IBM Plex Sans Fallback";
  src: local("Arial Bold"), local("Arial"), local("Helvetica Neue Bold"), local("Segoe UI Bold");
  font-style: normal;
  font-weight: 700;
  size-adjust: 103.29%;
  ascent-override: 99.23%;
  descent-override: 26.62%;
  line-gap-override: 0%;
}
@font-face {
  font-family: "IBM Plex Sans Fallback";
  src: local("Arial Bold Italic"), local("Arial"), local("Helvetica Neue Bold Italic"), local("Segoe UI Bold Italic");
  font-style: italic;
  font-weight: 700;
  size-adjust: 103.29%;
  ascent-override: 99.23%;
  descent-override: 26.62%;
  line-gap-override: 0%;
}
@font-face {
  font-family: "IBM Plex Sans SC Fallback";
  src: local("PingFang SC"), local("Microsoft YaHei"), local("Noto Sans CJK SC");
  font-style: normal;
  font-weight: 400;
  size-adjust: 100%;
  ascent-override: 88%;
  descent-override: 12%;
  line-gap-override: 0%;
}
@font-face {
  font-family: "IBM Plex Sans SC Fallback";
  src: local("PingFang SC Semibold"), local("Microsoft YaHei Bold"), local("Noto Sans CJK SC Bold");
  font-style: normal;
  font-weight: 700;
  size-adjust: 100%;
  ascent-override: 88%;
  descent-override: 12%;
  line-gap-override: 0%;
}
@font-face {
  font-family: "IBM Plex Sans JP Fallback";
  src: local("Hiragino Sans"), local("Yu Gothic"), local("Noto Sans CJK JP");
  font-style: normal;
  font-weight: 400;
  size-adjust: 100%;
  ascent-override: 88%;
  descent-override: 12%;
  line-gap-override: 0%;
}
@font-face {
  font-family: "IBM Plex Sans JP Fallback";
  src: local("Hiragino Sans W6"), local("Yu Gothic Bold"), local("Noto Sans CJK JP Bold");
  font-style: normal;
  font-weight: 700;
  size-adjust: 100%;
  ascent-override: 88%;
  descent-override: 12%;
  line-gap-override: 0%;
}
"""

HTML_COMMENT_RE = re.compile(r"<!--.*?-->", re.S)
SVG_BLOCK_RE = re.compile(r"<svg\b[\s\S]*?</svg>", re.I)

VOID_TAGS = {
    "area", "base", "br", "col", "embed", "hr", "img", "input",
    "link", "meta", "param", "source", "track", "wbr",
}
SKIP_TAGS = {"script", "style", "noscript", "svg", "head"}
BOLD_TAGS = {"h1", "h2", "h3", "h4", "h5", "h6", "strong", "b", "th", "dt", "summary", "figcaption"}
BOLD_CLASSES = {
    "logo",
    "post-title",
    "sg-kicker",
    "sg-hero",
    "sg-hero__title",
    "sg-entry__title",
    "sg-entry__number",
    "sg-entry__category",
    "sg-lang-badge",
    "sg-section-head__title",
    "sg-toc__toggle",
    "sg-toc__title",
    "sg-pagination__side",
    "sg-pagination__pages",
    "sg-pagination__current",
    "archive-year-header",
    "archive-month-header",
    "archive-entry-title",
    "sg-archive-year",
    "paginav",
    "related-posts-title",
    "sg-comments__title",
    "sg-series__title",
    "sg-series__item",
    "sg-series__volume",
    "sg-series-tab",
    "sg-index__name",
    "sg-index__group-title",
    "sg-index__group-heading",
    "sg-anatomy__title",
    "sg-anatomy__marker-number",
    "sg-bookshelf__number",
    "site-404",
    "site-404__mark",
    "terms-tags",
    "gs",
}


def die(msg: str) -> None:
    print(f"build-fonts: {msg}", file=sys.stderr)
    raise SystemExit(1)


def sha256_bytes(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def load_manifest(manifest_path: Path) -> dict[str, str]:
    if not manifest_path.is_file():
        die(f"hash manifest not found: {manifest_path}")
    hashes: dict[str, str] = {}
    for line in manifest_path.read_text(encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        parts = line.split()
        if len(parts) == 2:
            hashes[parts[1]] = parts[0]
    return hashes


def verify_archive(archive: Path, name: str, expected: str) -> bool:
    if not archive.is_file() or archive.stat().st_size == 0:
        return False
    actual = sha256_file(archive)
    if actual != expected:
        print(
            f"build-fonts: {name} sha256 mismatch (expected {expected}, actual {actual})",
            file=sys.stderr,
        )
        return False
    return True


def fetch_package(pkg: str, cache_dir: Path, manifest: dict[str, str]) -> Path:
    name = f"{pkg}-{IBM_PLEX_VERSION}.tgz"
    expected = manifest.get(name)
    if not expected:
        die(f"{MANIFEST_PATH} has no sha256 for {name}")

    archive = cache_dir / name
    if verify_archive(archive, name, expected):
        return archive

    if archive.exists():
        print(f"build-fonts: discarding cached {name} and downloading again", file=sys.stderr)
        archive.unlink()

    cache_dir.mkdir(parents=True, exist_ok=True)
    url = f"https://registry.npmjs.org/@ibm/{pkg}/-/{name}"
    tmp = archive.with_suffix(".tgz.tmp")
    if tmp.exists():
        tmp.unlink()
    print(f"Downloading @ibm/{pkg}@{IBM_PLEX_VERSION}...")
    try:
        with urllib.request.urlopen(url, timeout=120) as resp, tmp.open("wb") as out:
            shutil.copyfileobj(resp, out)
    except Exception as exc:
        if tmp.exists():
            tmp.unlink()
        die(f"failed to download {url}: {exc}")

    if not verify_archive(tmp, name, expected):
        tmp.unlink(missing_ok=True)
        die(f"refusing to keep {name} — download does not match {MANIFEST_PATH}")

    tmp.replace(archive)
    return archive


def compress_ranges(chars: set[str] | list[str]) -> str:
    ords = sorted({ord(c) for c in chars})
    if not ords:
        return ""
    runs: list[str] = []
    start = prev = ords[0]
    for cp in ords[1:]:
        if cp == prev + 1:
            prev = cp
            continue
        runs.append(f"U+{start:X}" if start == prev else f"U+{start:X}-{prev:X}")
        start = prev = cp
    runs.append(f"U+{start:X}" if start == prev else f"U+{start:X}-{prev:X}")
    return ",".join(runs)


def cmap_unicode_range(woff2_path: Path, min_cp: int = 0) -> str:
    from fontTools.ttLib import TTFont

    font = TTFont(str(woff2_path))
    try:
        cmap = font.getBestCmap() or {}
        chars = [chr(cp) for cp in cmap if cp >= min_cp]
        return compress_ranges(chars)
    finally:
        font.close()


def extract_latin(archive: Path, latin_dir: Path, use_hash: bool) -> tuple[list[str], list[str]]:
    """Extract the 4 IBM Plex Sans Latin styles cleanly into merged CSS blocks."""
    latin_dir.mkdir(parents=True, exist_ok=True)
    raw_css: dict[str, str] = {}
    woff2_bytes: dict[str, bytes] = {}

    wanted_css = {f"package/fonts/split/woff2/IBMPlexSans-{st}.css" for st, _, _ in LATIN_STYLES}
    wanted_prefixes = tuple(f"package/fonts/split/woff2/IBMPlexSans-{st}-" for st, _, _ in LATIN_STYLES)

    with tarfile.open(archive, "r:gz") as tar:
        for member in tar.getmembers():
            if not member.isfile():
                continue
            if member.name in wanted_css:
                raw_css[Path(member.name).name] = tar.extractfile(member).read().decode("utf-8")
            elif member.name.startswith(wanted_prefixes) and member.name.endswith(".woff2"):
                woff2_bytes[Path(member.name).name] = tar.extractfile(member).read()

    # Write each woff2 (hashed or clean), tracking name mapping
    name_map: dict[str, str] = {}
    latin1_regular_name = ""
    for orig_name, data in sorted(woff2_bytes.items()):
        if use_hash:
            stem, ext = os.path.splitext(orig_name)
            out_name = f"{stem}-{sha256_bytes(data)[:8]}{ext}"
        else:
            out_name = orig_name
        (latin_dir / out_name).write_bytes(data)
        name_map[orig_name] = out_name
        if orig_name.startswith("IBMPlexSans-Regular-Latin1."):
            latin1_regular_name = out_name

    blocks: list[str] = ["/* latin: IBM Plex Sans (Regular, Italic, Bold, BoldItalic) */"]
    preload_files: list[str] = []
    if latin1_regular_name:
        preload_files.append(f"latin/{latin1_regular_name}")

    for style_name, font_style, font_weight in LATIN_STYLES:
        css_name = f"IBMPlexSans-{style_name}.css"
        text = raw_css.get(css_name)
        if text is None:
            die(f"missing {css_name} in plex-sans tarball")
        for m in re.finditer(r"@font-face\s*\{([^}]*)\}", text, re.S):
            body = m.group(1)
            src_m = re.search(r"src:\s*([^;\n]+)", body)
            ur_m = re.search(r"unicode-range:\s*([^;\n]+)", body)
            if not src_m:
                continue
            src_val = src_m.group(1).strip()
            # Rewrite url("IBMPlexSans-...woff2") -> url("./latin/<mapped>")
            def _repl(um: re.Match[str]) -> str:
                fname = Path(um.group(1)).name
                mapped = name_map.get(fname, fname)
                return f'url("./latin/{mapped}")'

            src_val = re.sub(r'url\(["\']?([^"\')]+\.woff2)["\']?\)', _repl, src_val)
            lines = [
                "@font-face {",
                '  font-family: "IBM Plex Sans";',
                f"  font-style: {font_style};",
                f"  font-weight: {font_weight};",
                "  font-display: swap;",
                f"  src: {src_val};",
            ]
            if ur_m:
                lines.append(f"  unicode-range: {ur_m.group(1).strip()};")
            lines.append("}")
            blocks.append("\n".join(lines))

    return blocks, preload_files


def extract_cjk_full(archive: Path, lang: str, dest_dir: Path, use_hash: bool) -> list[str]:
    meta = LANG_META[lang]
    prefix = meta["prefix"]
    family = meta["family"]
    dest_dir.mkdir(parents=True, exist_ok=True)

    raw_css: dict[str, str] = {}
    woff2_bytes: dict[str, bytes] = {}
    wanted_css = {f"package/fonts/split/woff2/hinted/{prefix}-{w}.css" for w, _ in CJK_WEIGHTS}
    wanted_prefixes = tuple(f"package/fonts/split/woff2/hinted/{prefix}-{w}-" for w, _ in CJK_WEIGHTS)

    with tarfile.open(archive, "r:gz") as tar:
        for member in tar.getmembers():
            if not member.isfile():
                continue
            if member.name in wanted_css:
                raw_css[Path(member.name).name] = tar.extractfile(member).read().decode("utf-8")
            elif member.name.startswith(wanted_prefixes) and member.name.endswith(".woff2"):
                woff2_bytes[Path(member.name).name] = tar.extractfile(member).read()

    name_map: dict[str, str] = {}
    for orig_name, data in sorted(woff2_bytes.items()):
        if use_hash:
            stem, ext = os.path.splitext(orig_name)
            out_name = f"{stem}-{sha256_bytes(data)[:8]}{ext}"
        else:
            out_name = orig_name
        (dest_dir / out_name).write_bytes(data)
        name_map[orig_name] = out_name

    blocks: list[str] = [f"/* {lang}: official split */"]
    for weight_name, weight_num in CJK_WEIGHTS:
        css_name = f"{prefix}-{weight_name}.css"
        text = raw_css.get(css_name)
        if text is None:
            die(f"missing {css_name} in {meta['pkg']} tarball")
        for m in re.finditer(r"@font-face\s*\{([^}]*)\}", text, re.S):
            body = m.group(1)
            src_m = re.search(r"src:\s*([^;\n]+)", body)
            ur_m = re.search(r"unicode-range:\s*([^;\n]+)", body)
            if not src_m:
                continue
            src_val = re.sub(
                r'url\(["\']?([^"\')]+\.woff2)["\']?\)',
                lambda um: f'url("./{lang}/{name_map.get(Path(um.group(1)).name, Path(um.group(1)).name)}")',
                src_m.group(1).strip(),
            )
            lines = [
                "@font-face {",
                f'  font-family: "{family}";',
                "  font-style: normal;",
                f"  font-weight: {weight_num};",
                "  font-display: swap;",
                f"  src: {src_val};",
            ]
            if ur_m:
                lines.append(f"  unicode-range: {ur_m.group(1).strip()};")
            lines.append("}")
            blocks.append("\n".join(lines))
    return blocks


def extract_cjk_complete_woff2(archive: Path, lang: str, work_dir: Path, expected_sha: str) -> dict[str, Path]:
    meta = LANG_META[lang]
    prefix = meta["prefix"]
    work_dir.mkdir(parents=True, exist_ok=True)
    wanted = {f"package/fonts/complete/woff2/hinted/{prefix}-{w}.woff2": w for w, _ in CJK_WEIGHTS}
    stamp = work_dir / f".{lang}.sha256"
    cached_paths = {w: work_dir / f"{prefix}-{w}.woff2" for w, _ in CJK_WEIGHTS}
    if stamp.is_file() and stamp.read_text(encoding="utf-8").strip() == expected_sha:
        if all(p.is_file() and p.stat().st_size > 0 for p in cached_paths.values()):
            return cached_paths

    out_paths: dict[str, Path] = {}
    tar_bin = shutil.which("tar")
    if tar_bin:
        cmd = [tar_bin, "-xzf", str(archive), "-C", str(work_dir), "--strip-components=5"]
        cmd.extend(wanted.keys())
        res = subprocess.run(cmd, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        if res.returncode == 0 and all(p.is_file() and p.stat().st_size > 0 for p in cached_paths.values()):
            stamp.write_text(expected_sha + "\n", encoding="utf-8")
            return cached_paths

    with tarfile.open(archive, "r:gz") as tar:
        for member in tar:
            if member.isfile() and member.name in wanted:
                weight = wanted[member.name]
                out = work_dir / f"{prefix}-{weight}.woff2"
                out.write_bytes(tar.extractfile(member).read())
                out_paths[weight] = out
                if len(out_paths) == len(wanted):
                    break
    if len(out_paths) != len(CJK_WEIGHTS):
        die(f"incomplete CJK complete woff2 in {meta['pkg']}")
    stamp.write_text(expected_sha + "\n", encoding="utf-8")
    return out_paths


class _HTMLCorpusParser(HTMLParser):
    def __init__(self, is_ja: bool, out_sc: set[str], out_sc_bold: set[str], out_jp: set[str], out_jp_bold: set[str]) -> None:
        super().__init__(convert_charrefs=True)
        self.is_ja = is_ja
        self.out_sc = out_sc
        self.out_sc_bold = out_sc_bold
        self.out_jp = out_jp
        self.out_jp_bold = out_jp_bold
        self.skip_depth = 0
        self.bold_depth = 0
        self.stack: list[tuple[str, bool, bool]] = []
        self.lang_stack: list[str] = ["ja" if is_ja else "default"]

    def handle_starttag(self, tag: str, attrs: list[tuple[str, str | None]]) -> None:
        if tag in VOID_TAGS:
            return
        attr_map = dict(attrs)
        if tag == "html" and attr_map.get("lang"):
            self.is_ja = attr_map["lang"].lower().startswith("ja")
        cls = set((attr_map.get("class") or "").split())
        is_skip = tag in SKIP_TAGS
        is_bold = (tag in BOLD_TAGS) or bool(cls & BOLD_CLASSES)
        if not is_bold:
            style = (attr_map.get("style") or "").lower()
            if re.search(r"font-weight\s*:\s*(bold|[6-9]00)", style):
                is_bold = True
        self.stack.append((tag, is_skip, is_bold))
        if is_skip:
            self.skip_depth += 1
        if is_bold:
            self.bold_depth += 1

    def handle_endtag(self, tag: str) -> None:
        for i in range(len(self.stack) - 1, -1, -1):
            if self.stack[i][0] == tag:
                for _, is_skip, is_bold in self.stack[i:]:
                    if is_skip:
                        self.skip_depth = max(0, self.skip_depth - 1)
                    if is_bold:
                        self.bold_depth = max(0, self.bold_depth - 1)
                del self.stack[i:]
                break

    def handle_data(self, data: str) -> None:
        if self.skip_depth:
            return
        chars = {c for c in data if ord(c) >= 0x2000}
        if not chars:
            return
        self.out_sc |= chars
        if self.bold_depth > 0:
            self.out_sc_bold |= chars
        if self.is_ja:
            self.out_jp |= chars
            if self.bold_depth > 0:
                self.out_jp_bold |= chars


def scan_html_corpus(html_dir: Path, exclude_dirs: list[str]) -> dict[str, dict[str, set[str]]]:
    sc_all, sc_bold, jp_all, jp_bold = set(), set(), set(), set()
    excl = [e.strip("/\\") for e in exclude_dirs if e.strip("/\\")]
    for root, dirs, files in os.walk(html_dir):
        rel = os.path.relpath(root, html_dir).replace("\\", "/")
        if rel == ".":
            rel = ""
        # Prune excluded directories
        dirs[:] = [
            d for d in dirs
            if not any(
                (f"{rel}/{d}" if rel else d) == e or d == e
                for e in excl
            )
        ]
        for fname in files:
            if not fname.endswith(".html"):
                continue
            fpath = Path(root) / fname
            raw = fpath.read_text(encoding="utf-8", errors="ignore")
            raw = SVG_BLOCK_RE.sub("", raw)
            is_ja = rel == "ja" or rel.startswith("ja/")
            parser = _HTMLCorpusParser(is_ja, sc_all, sc_bold, jp_all, jp_bold)
            parser.feed(raw)
            parser.close()

    for s in (sc_all, sc_bold):
        s |= set("↩…")
    if jp_all:
        jp_all |= set("↩…")
        jp_bold |= set("↩…")
    return {
        "sc": {"all": sc_all, "bold": sc_bold},
        "jp": {"all": jp_all, "bold": jp_bold},
    }


def _strip_comments(path: Path, text: str) -> str:
    if path.suffix == ".toml":
        return "\n".join(line for line in text.splitlines() if not line.strip().startswith("#"))
    return HTML_COMMENT_RE.sub("", text)


def _extract_source_bold(text: str, suffix: str) -> set[str]:
    bold: set[str] = set()
    if suffix == ".md":
        # YAML / TOML frontmatter titles, categories, tags, series
        fm = re.match(r"(?s)^---\r?\n(.*?)\r?\n---", text)
        if fm:
            blk = fm.group(1)
            for m in re.finditer(r'(?m)^(?:title|categories|tags|series)\s*:\s*(.+)$', blk):
                bold |= set(m.group(1))
            for m in re.finditer(r'(?m)^\s*-\s*(.+)$', blk):
                bold |= set(m.group(1))
        # Markdown headings, bold emphasis, table header rows
        for m in re.finditer(r"(?m)^#{1,6}\s+(.+)$", text):
            bold |= set(m.group(1))
        for m in re.finditer(r"\*\*(.+?)\*\*|__(.+?)__", text, re.S):
            bold |= set(m.group(1) or m.group(2))
        for m in re.finditer(r"(?m)^\|([^\n]+)\|\r?\n\|[\s:|-]+\|", text):
            bold |= set(m.group(1))
        for m in re.finditer(r"<(?:h[1-6]|strong|b|th|dt|summary|figcaption)\b[^>]*>(.*?)</(?:h[1-6]|strong|b|th|dt|summary|figcaption)>", text, re.S | re.I):
            bold |= set(m.group(1))
    elif suffix == ".toml":
        for m in re.finditer(r'(?m)^\s*(?:title|name|sgHomeTitle|sgKicker)\s*=\s*(.+)$', text):
            bold |= set(m.group(1))
    elif suffix == ".html":
        for m in re.finditer(r"<(?:h[1-6]|strong|b|th|dt|summary|figcaption)\b[^>]*>(.*?)</(?:h[1-6]|strong|b|th|dt|summary|figcaption)>", text, re.S | re.I):
            bold |= set(m.group(1))
    elif suffix in (".yaml", ".yml"):
        bold |= set(text)
    return {c for c in bold if ord(c) >= 0x2000}


def scan_source_corpus(site_dir: Path) -> dict[str, dict[str, set[str]]]:
    sc_all, sc_bold, jp_all, jp_bold = set(), set(), set(), set()
    scan_globs = [
        "content/**/*.md",
        "hugo.toml",
        "layouts/**/*.html",
        "i18n/**/*",
    ]
    for pat in scan_globs:
        for path_str in sorted(glob.glob(str(site_dir / pat), recursive=True)):
            path = Path(path_str)
            if not path.is_file():
                continue
            try:
                raw = path.read_text(encoding="utf-8")
            except UnicodeDecodeError:
                continue
            text = _strip_comments(path, raw)
            chars = {c for c in text if ord(c) >= 0x2000}
            bold = _extract_source_bold(text, path.suffix.lower())
            sc_all |= chars
            sc_bold |= bold
            name = path.name.lower()
            is_i18n = "i18n" in path.parts
            if name.endswith(".ja.md") or (is_i18n and name.startswith("ja.")):
                jp_all |= chars
                jp_bold |= bold
            elif path.name == "hugo.toml":
                # Include Japanese language section titles/menus
                for m in re.finditer(r"(?s)\[languages\.ja\b.*?(?=\n\[languages\.|\Z)", text):
                    ja_toml = m.group(0)
                    jp_all |= {c for c in ja_toml if ord(c) >= 0x2000}
                    jp_bold |= _extract_source_bold(ja_toml, ".toml")

    for s in (sc_all, sc_bold):
        s |= set("↩…")
    if jp_all:
        jp_all |= set("↩…")
        jp_bold |= set("↩…")
    return {
        "sc": {"all": sc_all, "bold": sc_bold},
        "jp": {"all": jp_all, "bold": jp_bold},
    }


def load_core_chars(core_file: Path) -> set[str]:
    if not core_file.is_file():
        die(f"SC core file not found: {core_file}")
    chars: set[str] = set()
    for line in core_file.read_text(encoding="utf-8").splitlines():
        if line.startswith("#"):
            continue
        for ch in line.strip():
            if ord(ch) >= 0x2000 and not ch.isspace():
                chars.add(ch)
    return chars


def tail_band_of(ch: str) -> int:
    cp = ord(ch)
    if 0x4E00 <= cp <= 0x9FFF:
        return 1 + min(7, (cp - 0x4E00) * 8 // (0x9FFF - 0x4E00 + 1))
    return 0


def run_subset(src: Path, out: Path, chars: set[str], layout_features: str, flavor: str = "woff2") -> None:
    out.parent.mkdir(parents=True, exist_ok=True)
    ordered = "".join(sorted(chars))
    with tempfile.NamedTemporaryFile("w", encoding="utf-8", suffix=".txt", delete=False) as tf:
        tf.write(ordered)
        text_file = tf.name
    try:
        cmd = [
            sys.executable, "-m", "fontTools.subset",
            str(src),
            f"--text-file={text_file}",
            f"--flavor={flavor}",
            f"--output-file={out}",
            f"--layout-features={layout_features}",
        ]
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, text=True)
    except subprocess.CalledProcessError as exc:
        die(f"fontTools.subset failed for {out.name}: {exc.stderr}")
    finally:
        try:
            os.unlink(text_file)
        except OSError:
            pass


def emit_subset_face(
    src: Path,
    dest_dir: Path,
    base_name: str,
    family: str,
    weight_num: int,
    lang_sub: str,
    chars: set[str],
    layout_features: str,
    use_hash: bool,
) -> tuple[str | None, str | None]:
    if not chars:
        return None, None
    tmp_out = dest_dir / f"{base_name}.tmp.woff2"
    run_subset(src, tmp_out, chars, layout_features, flavor="woff2")
    data = tmp_out.read_bytes()
    if use_hash:
        out_name = f"{base_name}-{sha256_bytes(data)[:8]}.woff2"
    else:
        out_name = f"{base_name}.woff2"
    final_out = dest_dir / out_name
    tmp_out.replace(final_out)
    ur = cmap_unicode_range(final_out, min_cp=0x2000)
    if not ur:
        final_out.unlink(missing_ok=True)
        return None, None
    face = "\n".join([
        "@font-face {",
        f'  font-family: "{family}";',
        "  font-style: normal;",
        f"  font-weight: {weight_num};",
        "  font-display: swap;",
        f'  src: url("./{lang_sub}/{out_name}") format("woff2");',
        f"  unicode-range: {ur};",
        "}",
    ])
    return face, f"{lang_sub}/{out_name}"


def build_cjk_corpus(
    lang: str,
    complete_woff2: dict[str, Path],
    dest_dir: Path,
    reg_chars: set[str],
    bold_chars: set[str],
    layout_features: str,
    use_hash: bool,
    core_chars: set[str] | None,
    core_threshold: int,
) -> tuple[list[str], list[str]]:
    meta = LANG_META[lang]
    family = meta["family"]
    prefix = meta["prefix"]
    if not reg_chars:
        print(f"corpus: {family} has 0 glyphs, skipping")
        return [], []

    dest_dir.mkdir(parents=True, exist_ok=True)
    blocks: list[str] = [f"/* {lang}: corpus subset (all={len(reg_chars)}, bold={len(bold_chars)}) */"]
    preload_paths: list[str] = []

    jobs: list[tuple[bool, Path, str, int, set[str]]] = []
    if lang == "sc" and core_chars and len(reg_chars) > core_threshold:
        tail_chars = reg_chars - core_chars
        jobs.append((True, complete_woff2["Regular"], f"{prefix}-Regular-core", 400, core_chars))
        bands: dict[int, set[str]] = collections.defaultdict(set)
        for ch in tail_chars:
            bands[tail_band_of(ch)].add(ch)
        for band_id in sorted(bands):
            jobs.append((False, complete_woff2["Regular"], f"{prefix}-Regular-tail-{band_id}", 400, bands[band_id]))
    else:
        jobs.append((lang == "sc", complete_woff2["Regular"], f"{prefix}-Regular-corpus", 400, reg_chars))

    if bold_chars:
        jobs.append((False, complete_woff2["Bold"], f"{prefix}-Bold-corpus", 700, bold_chars))

    def _run(job: tuple[bool, Path, str, int, set[str]]) -> tuple[bool, str | None, str | None]:
        is_preload, src, base_name, weight_num, chars = job
        face, rel = emit_subset_face(
            src, dest_dir, base_name, family, weight_num, lang, chars, layout_features, use_hash
        )
        return is_preload, face, rel

    workers = min(len(jobs), min(4, os.cpu_count() or 2))
    if workers > 1:
        with concurrent.futures.ThreadPoolExecutor(max_workers=workers) as pool:
            results = list(pool.map(_run, jobs))
    else:
        results = [_run(j) for j in jobs]

    for is_preload, face, rel in results:
        if face:
            blocks.append(face)
        if is_preload and rel:
            preload_paths.append(rel)

    return blocks, preload_paths


def build_og_font(sc_regular_woff2: Path, site_dir: Path, og_out: Path) -> None:
    title_corpus: set[str] = set()
    for path_str in sorted(glob.glob(str(site_dir / "content" / "**" / "*.md"), recursive=True)):
        try:
            text = Path(path_str).read_text(encoding="utf-8")
        except UnicodeDecodeError:
            continue
        m = re.search(r"(?m)^title:\s*(.+?)\s*$", text)
        if m:
            title_corpus |= set(m.group(1).strip().strip("\"'"))
        for m2 in re.finditer(r'(?m)^title\s*=\s*"([^"]+)"', text):
            title_corpus |= set(m2.group(1))
        fm = re.match(r"(?s)^---\r?\n(.*?)\r?\n---", text)
        if fm:
            block = fm.group(1)
            for m3 in re.finditer(r'(?m)^\s*-\s*["\']?([^"\'\n]+?)["\']?\s*$', block):
                title_corpus |= set(m3.group(1).strip())
            for m4 in re.finditer(r"\[([^\]]+)\]", block):
                for item in m4.group(1).split(","):
                    title_corpus |= set(item.strip().strip("\"'"))
            for m5 in re.finditer(r"(?m)^(title|categories|tags|series)\s*:\s*(.+?)\s*$", block):
                title_corpus |= set(m5.group(2).strip().strip("\"'").strip("[]"))

    hugo_toml = site_dir / "hugo.toml"
    if hugo_toml.is_file():
        cfg = hugo_toml.read_text(encoding="utf-8")
        for m in re.finditer(r'(?m)^\s*title\s*=\s*"([^"]+)"', cfg):
            title_corpus |= set(m.group(1))
        for m in re.finditer(r"(?m)^\s*title\s*=\s*'([^']+)'", cfg):
            title_corpus |= set(m.group(1))

    title_corpus |= set("…·")
    title_corpus |= set(string.ascii_letters + string.digits + string.punctuation)
    subset_chars = {c for c in title_corpus if not c.isspace()}
    # Bare sfnt (--flavor=none) required for Hugo's Go sfnt parser in images.Text
    run_subset(sc_regular_woff2, og_out, subset_chars, "kern,locl,halt,palt", flavor="none")
    print(f"OG title font: {og_out} ({og_out.stat().st_size} B, {len(subset_chars)} chars)")


def resolve_site_rel(out_dir: Path, site_dir: Path) -> str:
    """Compute URL prefix relative to site's static/ (e.g. 'fonts/ibm-plex')."""
    try:
        rel = out_dir.resolve().relative_to((site_dir / "static").resolve())
        return rel.as_posix().strip("/")
    except ValueError:
        return "fonts/ibm-plex"


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("mode", nargs="?", choices=("full", "latin", "corpus"), default=None,
                        help="font build mode (default: full)")
    parser.add_argument("--latin", action="store_true", help="legacy alias for 'latin' mode")
    parser.add_argument("--site-dir", default=None,
                        help="site directory containing content/ and hugo.toml")
    parser.add_argument("--html-dir", default=None,
                        help="built public HTML directory for exact visible & bold-context scanning")
    parser.add_argument("--exclude-dir", action="append", default=[],
                        help="relative directory under --html-dir to skip (repeatable)")
    parser.add_argument("--langs", default="sc,jp",
                        help="comma-separated CJK languages to build in corpus/full mode (default: sc,jp)")
    parser.add_argument("--out-dir", default=None,
                        help="output directory (default: <repo>/static/fonts/ibm-plex)")
    parser.add_argument("--cache-dir", default=os.environ.get("IBM_PLEX_CACHE_DIR"),
                        help="tarball cache directory")
    parser.add_argument("--data-file", default=None,
                        help="optional Hugo data JSON output path (e.g. data/fonts.json)")
    parser.add_argument("--hash", action="store_true",
                        help="append SHA-256 content hashes to emitted CSS and WOFF2 filenames")
    parser.add_argument("--preload-core", action="store_true",
                        help="include SC core/regular WOFF2 in data-file preload list")
    parser.add_argument("--layout-features", default=DEFAULT_LAYOUT_FEATURES,
                        help=f"OpenType features to retain (default: {DEFAULT_LAYOUT_FEATURES})")
    parser.add_argument("--core-file", default=str(DEFAULT_CORE_FILE),
                        help="fixed SC core character list path")
    parser.add_argument("--core-threshold", type=int, default=1800,
                        help="SC character count threshold above which core+tail sharding activates (default: 1800)")
    parser.add_argument("--no-tiering", action="store_true",
                        help="disable core+tail sharding even when corpus exceeds threshold")
    parser.add_argument("--og-font", default=None,
                        help="optional path to emit subsetted bare TTF for titleCardFont")
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)
    mode = "latin" if args.latin else (args.mode or "full")

    site_dir = Path(args.site_dir).resolve() if args.site_dir else (
        (REPO_ROOT / "exampleSite") if (REPO_ROOT / "exampleSite").is_dir() else Path.cwd()
    )
    out_dir = Path(args.out_dir).resolve() if args.out_dir else (REPO_ROOT / "static" / "fonts" / "ibm-plex")
    cache_dir = Path(args.cache_dir).resolve() if args.cache_dir else (Path.cwd() / ".cache" / "ibm-plex")

    langs = [x.strip().lower() for x in args.langs.split(",") if x.strip()]
    for lang in langs:
        if lang not in LANG_META:
            die(f"unsupported CJK lang {lang!r} (allowed: {', '.join(LANG_META)})")

    needed_pkgs = ["plex-sans"]
    if mode in ("corpus", "full"):
        for lang in langs:
            needed_pkgs.append(LANG_META[lang]["pkg"])

    manifest = load_manifest(MANIFEST_PATH)
    archives = {pkg: fetch_package(pkg, cache_dir, manifest) for pkg in needed_pkgs}

    # Build in staging directory so a failure never leaves out_dir half-deleted (Pitfall 6)
    staging = out_dir.parent / f".{out_dir.name}.staging.{os.getpid()}"
    shutil.rmtree(staging, ignore_errors=True)
    staging.mkdir(parents=True, exist_ok=True)

    try:
        css_blocks: list[str] = [
            f"/* IBM Plex Sans family (@ibm/plex-sans {IBM_PLEX_VERSION}, {mode} mode). */",
            FALLBACK_CSS.rstrip(),
        ]
        latin_blocks, preload_rels = extract_latin(archives["plex-sans"], staging / "latin", args.hash)
        css_blocks.extend(latin_blocks)

        if mode == "full":
            for lang in langs:
                cjk_blocks = extract_cjk_full(archives[LANG_META[lang]["pkg"]], lang, staging / lang, args.hash)
                css_blocks.extend(cjk_blocks)
        elif mode == "corpus":
            work_dir = cache_dir / "work"
            complete_by_lang = {
                lang: extract_cjk_complete_woff2(
                    archives[LANG_META[lang]["pkg"]],
                    lang,
                    work_dir,
                    manifest[f"{LANG_META[lang]['pkg']}-{IBM_PLEX_VERSION}.tgz"],
                )
                for lang in langs
            }
            if args.html_dir:
                html_dir = Path(args.html_dir).resolve()
                if not html_dir.is_dir():
                    die(f"--html-dir does not exist: {html_dir}")
                corpus = scan_html_corpus(html_dir, args.exclude_dir)
            else:
                corpus = scan_source_corpus(site_dir)

            core_chars = None if args.no_tiering else load_core_chars(Path(args.core_file))
            for lang in langs:
                cjk_blocks, cjk_preload = build_cjk_corpus(
                    lang,
                    complete_by_lang[lang],
                    staging / lang,
                    corpus[lang]["all"],
                    corpus[lang]["bold"],
                    args.layout_features,
                    args.hash,
                    core_chars,
                    args.core_threshold,
                )
                css_blocks.extend(cjk_blocks)
                if args.preload_core:
                    preload_rels.extend(cjk_preload)

            if args.og_font:
                sc_reg = complete_by_lang.get("sc", {}).get("Regular")
                if not sc_reg:
                    # Extract SC Regular solely for OG TTF if 'sc' wasn't in --langs
                    sc_arc = fetch_package("plex-sans-sc", cache_dir, manifest)
                    sc_reg = extract_cjk_complete_woff2(
                        sc_arc, "sc", work_dir, manifest[f"plex-sans-sc-{IBM_PLEX_VERSION}.tgz"]
                    )["Regular"]
                build_og_font(sc_reg, site_dir, Path(args.og_font).resolve())

        merged_css = "\n\n".join(css_blocks).rstrip() + "\n"
        if args.hash:
            css_name = f"ibm-plex-{sha256_bytes(merged_css.encode('utf-8'))[:10]}.css"
        else:
            css_name = "ibm-plex.css"
        (staging / css_name).write_text(merged_css, encoding="utf-8", newline="\n")

        shutil.rmtree(out_dir, ignore_errors=True)
        out_dir.parent.mkdir(parents=True, exist_ok=True)
        staging.replace(out_dir)
    finally:
        shutil.rmtree(staging, ignore_errors=True)

    url_base = resolve_site_rel(out_dir, site_dir)
    if args.data_file:
        df = Path(args.data_file).resolve()
        df.parent.mkdir(parents=True, exist_ok=True)
        payload = {
            "css": f"{url_base}/{css_name}",
            "preload": [f"{url_base}/{p}" for p in preload_rels],
        }
        df.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8", newline="\n")

    n_files = sum(1 for _ in out_dir.rglob("*") if _.is_file())
    css_kb = (out_dir / css_name).stat().st_size / 1024.0
    print(f"IBM Plex assets ({mode} mode): {n_files} files, {css_name} ({css_kb:.1f} KB) -> {out_dir}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
