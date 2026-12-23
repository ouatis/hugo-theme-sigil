#!/usr/bin/env python3
"""Fail if a backtick identifier vanished from docs/api.md since the baseline.

docs/api.md is the frozen public contract. This guard answers one question:
does every inline-code identifier in the baseline still appear somewhere in
the current document? Renaming an identifier usually means editing it in
place; in a diff that looks harmless, and no build breaks. Here it is a CI
failure, with the old name printed so the reviewer can see the rename.

The document is prose, so this is deliberately an *identifier-presence*
check, not a contract-shape parser: an identifier may move between sections
and sentences may change freely. Only removal fails.

The baseline is a committed snapshot, ``scripts/ci/api-baseline.json``,
captured from the pre-rewrite ``v0.12.0`` tag (commit 45ef3cf). It is not a
git ref any more: the 2026-11-03 history rewrite moved every tag onto the new
root commit, so ``git show v0.12.0:docs/api.md`` would now return the current
file and the guard would compare the document with itself. A file cannot be
re-pointed by a force push.

Updating the snapshot is a deliberate act, not a way to make a red build
green: regenerate it only when the frozen surface is intentionally raised
(the snapshot grows), never to absorb an identifier that just disappeared.

One exception is written into the snapshot itself. ``retirable`` names the
deprecated identifiers that may leave the document and the release that may
remove them (1.0.0). While one of them is still in the document it must sit
in the ``### Deprecated`` section, and it may disappear only together with
every mention of it in the theme's layouts/, assets/ and hugo.toml, so the
contract and the code never disagree. Any other identifier still fails the
moment it goes missing.

``--source git`` remains for ad-hoc checks against another ref; the default
``--source snapshot`` is what CI runs.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys

DEFAULT_SNAPSHOT = "scripts/ci/api-baseline.json"
DEFAULT_REF = "v0.12.0"
DEFAULT_DOC = "docs/api.md"
DEFAULT_THEME_ROOT = "."
# A retired identifier must be gone from the theme's code as well.
THEME_CODE = ("layouts", "assets", "hugo.toml")
TEXT_SUFFIXES = {
    ".html", ".css", ".js", ".json", ".toml", ".xml", ".txt", ".md", ".yaml", ".yml", ".svg",
}
DEPRECATED_HEADING_RE = re.compile(r"^#{2,6}\s+Deprecated\s*$")
HEADING_RE = re.compile(r"^#{1,6}\s")

FENCE_RE = re.compile(r"^(```|~~~).*?^\1[^\n]*$", re.DOTALL | re.MULTILINE)
INLINE_CODE_RE = re.compile(r"(?<!`)(`+)(?P<code>[^`\n]+?)\1(?!`)")
# Prose punctuation and doc examples that are not frozen API identifiers.
PROSE_NOISE = {"...", "…", "%", "<", "false", "deprecated", "zerthimon"}


def read_snapshot(path: str) -> tuple[list[str], dict]:
    """Return the frozen identifiers and the retirable exception from the snapshot."""
    try:
        with open(path, encoding="utf-8") as handle:
            payload = json.load(handle)
    except OSError as exc:
        raise SystemExit(f"api-guard: cannot read snapshot {path}: {exc}")
    except json.JSONDecodeError as exc:
        raise SystemExit(f"api-guard: {path} is not valid JSON: {exc}")
    identifiers = payload.get("identifiers")
    if not isinstance(identifiers, list) or not identifiers:
        raise SystemExit(
            f"api-guard: {path} has no non-empty 'identifiers' list — "
            "a missing baseline must fail loudly rather than compare against an empty set"
        )
    origin = payload.get("captured_from", "an unknown revision")
    commit = payload.get("captured_commit", "")
    if commit:
        # ASCII only: this also runs on Windows consoles with a legacy code page,
        # where an em dash prints as mojibake.
        print(f"api-guard: baseline snapshot from {origin} ({commit[:7]}) at {path}")
    retirable = payload.get("retirable") or {}
    if retirable:
        names = retirable.get("identifiers") if isinstance(retirable, dict) else None
        if not isinstance(names, list) or not names or not all(isinstance(n, str) for n in names):
            raise SystemExit(
                f"api-guard: {path} has a 'retirable' entry without a non-empty "
                "'identifiers' list of names"
            )
        unknown = sorted(set(names) - {str(item) for item in identifiers})
        if unknown:
            raise SystemExit(
                f"api-guard: {path} lets names retire that are not frozen identifiers: "
                + ", ".join(unknown)
            )
    return [str(item) for item in identifiers], retirable


def read_document(ref: str, path: str, source: str) -> str:
    """Return the baseline document from a git ref or from the filesystem."""
    if source == "git":
        try:
            return subprocess.run(
                ["git", "show", f"{ref}:{path}"],
                check=True,
                capture_output=True,
                text=True,
                encoding="utf-8",
            ).stdout
        except (OSError, subprocess.CalledProcessError) as exc:
            detail = getattr(exc, "stderr", "") or str(exc)
            raise SystemExit(f"api-guard: cannot read {path} from {ref}: {detail.strip()}")
    try:
        with open(path, encoding="utf-8") as handle:
            return handle.read()
    except OSError as exc:
        raise SystemExit(f"api-guard: cannot read local baseline {path}: {exc}")


def identifiers(text: str) -> list[str]:
    """Inline-code spans outside fenced blocks, in stable document order."""
    spans = [m.group("code").strip() for m in INLINE_CODE_RE.finditer(FENCE_RE.sub("", text))]
    return [span for span in spans if span and span not in PROSE_NOISE]


def deprecated_identifiers(text: str) -> set[str]:
    """Identifiers inside the document's Deprecated section (none if it has no such section)."""
    section: list[str] = []
    inside = False
    for line in FENCE_RE.sub("", text).splitlines():
        if DEPRECATED_HEADING_RE.match(line):
            inside = True
        elif inside and HEADING_RE.match(line):
            break
        elif inside:
            section.append(line)
    return set(identifiers("\n".join(section)))


def theme_mentions(root: str, ident: str) -> list[str]:
    """Lines in the theme's code that still name an identifier, ignoring case."""
    needle = ident.removesuffix(".*").lower()
    found: list[str] = []
    for entry in THEME_CODE:
        top = os.path.join(root, entry)
        if not os.path.exists(top):
            raise SystemExit(f"api-guard: {root} has no {entry}; is --theme-root the theme?")
        if os.path.isfile(top):
            paths = [top]
        else:
            paths = sorted(
                os.path.join(folder, name)
                for folder, _, names in os.walk(top)
                for name in names
                if os.path.splitext(name)[1].lower() in TEXT_SUFFIXES
            )
        for path in paths:
            try:
                with open(path, encoding="utf-8", errors="replace") as handle:
                    for number, line in enumerate(handle, 1):
                        if needle in line.lower():
                            where = os.path.relpath(path, root).replace(os.sep, "/")
                            found.append(f"{where}:{number}")
            except OSError as exc:
                raise SystemExit(f"api-guard: cannot read {path}: {exc}")
    return found


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument(
        "--source",
        choices=("snapshot", "git", "local"),
        default="snapshot",
        help="where the baseline comes from (default: snapshot, the committed file)",
    )
    parser.add_argument("--snapshot", default=DEFAULT_SNAPSHOT, help="baseline snapshot path")
    parser.add_argument(
        "--ref",
        default=os.environ.get("API_BASELINE_REF", DEFAULT_REF),
        help="git ref for --source git (default: v0.12.0)",
    )
    parser.add_argument("--baseline-doc", default=DEFAULT_DOC, help="baseline document path")
    parser.add_argument("--current-doc", default=DEFAULT_DOC, help="current document path")
    parser.add_argument(
        "--theme-root",
        default=DEFAULT_THEME_ROOT,
        help="theme checkout a retired identifier must be gone from (default: .)",
    )
    args = parser.parse_args()

    retirable: dict = {}
    if args.source == "snapshot":
        old_ids, retirable = read_snapshot(args.snapshot)
        origin = f"snapshot {args.snapshot}"
    else:
        old_ids = identifiers(read_document(args.ref, args.baseline_doc, args.source))
        origin = f"{args.source} {args.ref}:{args.baseline_doc}"

    try:
        with open(args.current_doc, encoding="utf-8") as handle:
            new_text = handle.read()
    except OSError as exc:
        raise SystemExit(f"api-guard: cannot read current document {args.current_doc}: {exc}")

    new_ids = set(identifiers(new_text))
    retirable_ids = set(retirable.get("identifiers", []))
    removable_in = str(retirable.get("removable_in", "the next major release"))
    missing = sorted({ident for ident in old_ids if ident not in new_ids})
    retired = [ident for ident in missing if ident in retirable_ids]
    removed = [ident for ident in missing if ident not in retirable_ids]
    failed = False
    if removed:
        print(f"FAIL: {args.current_doc} dropped {len(removed)} identifier(s) from {origin}:")
        for ident in removed:
            print(f"  - {ident}")
        print(
            "The API is frozen: renames need a deprecation window, removals a major "
            "release. Restore the old identifier or document the deprecation. Do not "
            f"regenerate {args.snapshot} to silence this."
        )
        failed = True

    still_named = {ident: theme_mentions(args.theme_root, ident) for ident in retired}
    still_named = {ident: lines for ident, lines in still_named.items() if lines}
    if still_named:
        print(
            f"FAIL: {args.current_doc} dropped {len(still_named)} deprecated identifier(s) "
            "that the theme still names:"
        )
        for ident, lines in still_named.items():
            more = f" and {len(lines) - 3} more" if len(lines) > 3 else ""
            print(f"  - {ident} ({', '.join(lines[:3])}{more})")
        print(
            f"A deprecated identifier leaves {args.current_doc} in {removable_in}, together "
            "with every mention in layouts/, assets/ and hugo.toml. Until then keep its row "
            "in the Deprecated section."
        )
        failed = True

    deprecated = deprecated_identifiers(new_text)
    undeclared = sorted(
        ident for ident in retirable_ids if ident in new_ids and ident not in deprecated
    )
    if undeclared:
        print(
            f"FAIL: {args.snapshot} lets {len(undeclared)} identifier(s) retire that "
            f"{args.current_doc} does not deprecate:"
        )
        for ident in undeclared:
            print(f"  - {ident}")
        print(
            "Only an identifier listed under '### Deprecated' may retire. Deprecate it "
            "there first, or take it off the retirable list."
        )
        failed = True

    if failed:
        return 1

    print(
        f"OK: {len(set(old_ids)) - len(retired)} baseline identifiers still present "
        f"({origin} -> {args.current_doc})"
    )
    if retired:
        print(f"api-guard: retired in {removable_in} with their code: {', '.join(retired)}")
    pending = sorted(retirable_ids & new_ids)
    if pending:
        print(
            f"api-guard: {len(pending)} of them are deprecated and may leave in {removable_in} "
            f"with their code: {', '.join(pending)}"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
