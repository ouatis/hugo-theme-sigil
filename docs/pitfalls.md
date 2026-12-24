# SIGIL Pitfalls (Historical Debugging Log)

Moved out of `AGENTS.md` so cold-start context stays lean. Consult on demand when modifying fonts, Hugo templates, feeds, JSON-LD, Playwright smoke tests, or CI workflows.

1. **Hugo's processed-image cache (`resources/_gen`) does not key on `images.Text` font bytes.** Clear `resources/_gen` after changing a font (`check.sh` does this automatically). Downloaded font tarballs have the same risk, which is why `scripts/ci/fonts.sha256` pins their bytes.
2. **pyftsubset output flavor defaults to the input's.** Subsetting a `.woff2` into a `.ttf` filename still writes `wOF2` bytes, which Go's sfnt parser rejects (`sfnt: invalid font`). Always pass `--flavor=none`.
3. **goldmark passthrough config key is `enable`, not `enabled`** — the wrong key is a silent no-op and inline `\(...\)` math gets eaten by Markdown.
4. **Partial names must be full paths** from `partials/`, including the `templates/` prefix (`templates/_funcs/get-page-images`). Short names resolve inconsistently.
5. **IBM Plex has no U+2234 (∴) glyph**, so `images.Text` cannot render ∴ in Plex.
6. **`check.sh` asserts uncommitted `static/fonts/` artifacts** — on a fresh clone run `python scripts/build-fonts.py corpus` first.
7. **Never grep raw HTML/XML for date or URL formats.** Hugo escapes `+` to `&#43;` without `--minify` and drops attribute quotes (`class=sg-ext`) with `--minify`. Parse with `xml.etree` / `html.parser` and assert on decoded text.
8. **Python output in `check.sh` needs `PYTHONIOENCODING=utf-8`** ahead of any heredoc printing non-ASCII (avoids cp936 `??` on Chinese Windows).
9. **`llms-full.txt` output format & entity unescaping:** any new output format must be registered in `exampleSite/hugo.toml` `[outputs] home` the same day; pipe `plainify` through `htmlUnescape` so entities (`&#34;`, `&rsquo;`) do not leak into plain text.
10. **JSON-LD strings must use `{{ ... | jsonify | safeJS }}`** (never hand-quoted inside `<script>`), with `plainify | htmlUnescape` beforehand.
11. **XML namespaces & opt-in branches:** declare `xmlns:content` in the same edit that emits `<content:encoded>`, and build every opt-in feature (such as `ShowFullTextinRSS`) at least once in CI (`check.sh` uses a throwaway `hugo.fulltext-check.toml`).
12. **axe-core timing & third-party DOM injections:** inject `*, *::before, *::after { transition: none !important; animation: none !important; }` before auditing so mid-fade colours do not cause false `color-contrast` failures; audit both light and dark palettes; keep `.skip-link` in its own zero-height `nav` so Cloudflare's injected anchor does not trigger a `region` violation.
13. **YAML `run: |` heredocs inherit block indentation:** keep heredoc bodies in `scripts/ci/*.sh` or use `printf` instead of inline heredocs in workflow YAML.
14. **Frozen API check uses a committed JSON snapshot (`scripts/ci/api-baseline.json`), not a git tag:** history rewrites move tags onto the new root commit, making tag diffs compare a file with itself. Regenerate the snapshot only when intentionally raising the frozen surface.
15. **Hugo logs deprecations at `INFO` first, and parses every dot in a template filename:** build with `--logLevel info` and fail on `WARN`, `ERROR`, or `INFO  deprecated:`. Never use internal dots in partial names (e.g. `head.custom.html` resolves to `head` and can recurse infinitely); use hyphens or underscores.
16. **`eastAsianLineBreaks = true` glues English words** before inline links/emphasis/code. Keep it off and write each CJK paragraph on one line (`check.sh` enforces both).
17. **Duplicate `view-transition-name` cancels every transition:** target exactly one element (`.logo > a`, not `.logo a`).
18. **Playwright reports uncaught exceptions as `pageerror`, not `console`:** listen to both in `smoke.sh`; `<head>` scripts touching `document.body` must wait for `DOMContentLoaded`.
19. **A deprecation only shows up on a template path some build takes:** because the demo has no cover, label icon or page keywords, `check.sh` builds a fixture site with a WebP cover, a WebP label icon and page keywords to catch version-dependent deprecations (such as `hugo.IsExtended`, or `.Params.keywords` since Hugo 0.169).
