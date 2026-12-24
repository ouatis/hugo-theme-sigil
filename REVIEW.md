# Review instructions

Failure in this repo means breaking the frozen public API (`docs/api.md` params, `sg-*` classes, outputs), breaking zero-config Hugo installs, regressing WCAG contrast / keyboard focus / reduced-motion rules, or leaking private paths/vault names into public files. Treat any of those as **Important**.

- Every claim about behavior must cite an exact file path and line number.
- If a bug is part of a pattern (e.g., partial path resolution, `jsonify | safeJS`, CSS concat order), flag the pattern so every instance gets fixed.
- When `layouts/` or `assets/css/` changes, check `AGENTS.md` Design rules and `docs/pitfalls.md` (especially Pitfalls 4, 10, 15, 16, 17).
- Skip lockfiles, generated font binaries, and anything `scripts/check.sh` or `scripts/smoke.sh` already enforces.
- Style and naming suggestions are a **Nit**. Report five of those at most.
