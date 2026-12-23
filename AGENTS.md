# AGENTS.md

Maintainer cheat sheet for AI agents working on **SIGIL** (`hugo-theme-sigil`), a restrained literary Hugo theme (≥ 0.166, deep fork of PaperMod). The MIT license and PaperMod attribution chain in `LICENSE` / `NOTICE.md` must survive every change.

Design philosophy: **Desk over panel** (https://ouatis.com/2026/11/desk-over-panel/) — prose primary, three-ink roles fixed, opinionated defaults over knob bloat, heavy assets opt-in.

## Build & verify

```bash
# interactive preview
cd exampleSite && hugo server --themesDir ../..

# primary verification gate (clears caches, builds with --minify, asserts contracts)
bash scripts/check.sh

# negative contract suite (proves check.sh assertions actually bite)
python scripts/check-contracts-negative.py
```

- A clean exit from `scripts/check.sh` is the definition of "works". Fresh clones need `python scripts/build-fonts.py corpus` first (`static/fonts/` is uncommitted).
- Whenever you add an assertion to `check.sh`, add its mutation case to `scripts/check-contracts-negative.py` so the check is verified.
- Browser verification (`scripts/smoke.sh`, Playwright + `axe-playwright-python` across 17 routes × 2 palettes) runs in CI.
- Font tarballs are pinned by SHA-256 in `scripts/ci/fonts.sha256`; bumping `IBM_PLEX_VERSION` requires updating hashes via `python scripts/ci/check-font-hashes.py --cache .cache/ibm-plex --print`.
- Python scripts source `scripts/lib-python.sh` (set `SG_PYTHON` to pin an interpreter; avoids Windows Store `python3` stubs). Never pipe a foreground `hugo server` into `head` (SIGPIPE kills it).

## Design rules (change rule here before changing its guard)

| Rule | Meaning | Guard |
| --- | --- | --- |
| Three inks, three roles | Vermilion (`--sg-red`) = interactive/chosen; ink-green (`--sg-green`) = navigation/"you are here"/progress; amber (`--sg-amber-rgb`) = light (`∴`, seal, `mark`, never a control). | `smoke.sh` |
| Nine type steps | `--sg-step--2`…`--sg-step-6` (12–132px desktop, 12–72px ≤640px). Every `font-size` names a step; code, SVG, print exempt. `h3` is step 1 except archive rows (step 0). | `check.sh`, `smoke.sh` |
| Motion only on request | Entrance motion lives inside `@media (prefers-reduced-motion: no-preference)`. Homepage status line pauses on hover/focus/button and starts paused under reduced motion. | `smoke.sh` |
| Two named exceptions | Seal ripple on hover and pointer-following seal eye stay intentionally (still under reduced motion; eye requires fine pointer). | — |
| Flush left | Never justify body text. Footnote numbers bind with U+2060; a lone `∴` paragraph gets the end-mark class. | `check.sh` |
| Grain under the text | The 2.8% paper grain lives in the `body` and `.header` backgrounds, on screen only; no fixed layer covers text or images. | `smoke.sh` |
| CJK as written | Locale-native dates, CJK character counts, CJK table cell wrapping; each CJK paragraph stays on one source line (`eastAsianLineBreaks` stays off). | `check.sh`, `smoke.sh` |
| Defaults decided | Reading aids default on in theme `hugo.toml` (site opts out with `false`); `TocOpen` stays off. | `zero-config` CI job |
| Demo tells the truth | Demo copy matches `sigil.css`; `exampleSite/content/api.md` mirrors `docs/api.md`. | `check.sh` |

## Non-obvious contracts & boundaries

- **CSS concat order**: `head.html` concatenates theme `sigil.css`/`fonts.css` first and site `assets/css/extended/*.css` last so site overrides always win ties without `html:root` specificity hacks.
- **Site override hooks**: sites customize via `extend_head.html`, `extend_footer.html`, `comments.html`, `_default/_markup/`, or `assets/css/extended/` — never edit core theme templates for site-specific tweaks.
- **Full partial paths & no internal dots**: always call partials with full paths (`templates/_funcs/get-page-images`), and never put internal dots in partial filenames (Hugo parses after the first dot).
- **Frozen public API**: `docs/api.md` (checked against `scripts/ci/api-baseline.json` in `compatibility.yml`) freezes params, `sg-*` classes, outputs, and data shapes. Renames require a deprecation window; removals wait for a major.
- **Two manually synced versions**: when raising the Hugo floor (`0.166.0`), sync `hugo.toml`, `theme.toml`, `.github/workflows/demo.yml`, and `README*.md`; also check the actionlint URL in `workflow-lint.yml`.
- **CI write guard**: any workflow step that writes to the repo (deploy, run pruning, failure issues) must carry `if: github.event_name != 'pull_request'`. `main` rejects force pushes and deletion.
- **Conventions**: i18n fills `en`, `zh-CN`, `zh`, `ja`; third-party assets are vendored with attribution in `NOTICE.md`; `exampleSite` keeps **exactly three posts** (fold feature demos into `posts/typography/`).
- **Historical pitfalls (1–19)**: moved to `docs/pitfalls.md` — read before touching fonts, feeds, JSON-LD, Playwright smoke tests, or workflow heredocs.

## v1.0.0 gate (defined 2026-10-24, revised 2026-12-23)

Tag annotated `v1.0.0` on `main` only when all four hold (pure additive releases and `ci:` / `docs:` / `test:` commits do not reset gate 1):

- [ ] **Compressed pre-1.0 quiet window without a regression** *(shortened from 14 days by explicit 2026-12-23 decision to ship 1.0 before year-end with a 3-day buffer)*: SIGIL's last `fix:` landed `2026-12-22` (paper grain under the text, guarded by 204 `smoke.sh` checks; page keywords through `.Keywords`, guarded by negative cases 62–63) and Scriptorium's last `fix:` (`59c73af`) landed `2026-12-23`, so the shared earliest date is **`2026-12-28`** (SIGIL 6 days / Scriptorium 5 days; buffer `2026-12-29`–`2026-12-31`) with Demo / Install modes / Compatibility green.
- [ ] **Gallery healthy**: no new red items from hugoThemesSiteBuilder; themes.gohugo.io card reflects current tag.
- [ ] **Contract intact**: `scripts/ci/check-api-identifiers.py` passes (the four 0.15.0 `retirable` params already left `main` on 2026-12-05).
- [ ] **Design holds**: every rule in "Design rules" passes its guard with no unnamed exceptions.

**Until the tag, `main` takes only `docs:` and `test:` commits** (from 2026-12-23). The 2026-12-21 `style:` commit `8fd8b15` needed a `fix:` (`25cb38a`) the next day; by explicit 2026-12-23 decision, the shared target date with Scriptorium `1.0.0` is **`2026-12-28`** (SIGIL 6 days / Scriptorium 5 days; buffer `2026-12-29`–`2026-12-31`) so both themes ship before year-end with a 3-day buffer. Anything that changes what the theme renders waits for `v1.0.0`. If CI turns red for a reason outside the repo (a new Hugo release, a retired action), land the smallest change that turns it green under its honest type; a `fix:` reopens gate 1. Release-day check (run before the final single-root squash), which must print nothing: `git log --no-merges --format=%s 34910c0..origin/main | grep -Ev '^(docs|test)(\([^)]*\))?: '`.
