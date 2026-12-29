# Contributing to SIGIL

Issues and pull requests are welcome in English or Simplified Chinese.

SIGIL follows **Desk over panel**: prose primary, fixed three-ink roles, nine typographic steps, opinionated defaults over knob bloat, and heavy assets strictly opt-in. Before proposing new config parameters or layout chrome, open an issue to discuss scope.

## Reporting issues

Include your Hugo version (`hugo version`), operating system, minimal reproduction config or content, and browser details for visual issues. For security concerns, see [SECURITY.md](./SECURITY.md).

## Development setup

Requires Hugo Extended (>= 0.166.0) and Python 3.

```bash
python scripts/build-fonts.py corpus   # first-time font subsetting on fresh clones
bash scripts/check.sh                  # primary build & contract verification gate
python scripts/check-contracts-negative.py
```

For interactive preview:

```bash
cd exampleSite && hugo server --themesDir ../..
```

## Boundaries and review expectations

- Read [AGENTS.md](./AGENTS.md), [REVIEW.md](./REVIEW.md), and [docs/api.md](./docs/api.md) before modifying templates, CSS, or public parameters.
- Preserve the `1.x` frozen public API (`docs/api.md` / `scripts/ci/api-baseline.json`), zero-config installs, and the MIT / PaperMod attribution chain in `LICENSE` and `NOTICE.md`.
- Whenever you add an assertion to `scripts/check.sh`, add its matching mutation test in `scripts/check-contracts-negative.py`.

## License

Contributions are licensed under the MIT License (see [LICENSE](./LICENSE)).
