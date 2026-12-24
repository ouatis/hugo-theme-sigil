#!/usr/bin/env python3
"""Check that scripts/ci/fonts.sha256 covers the font packages we download.

scripts/build-fonts.py pins the IBM Plex tarball bytes by hash before it
extracts anything, so a restored CI cache, a rewriting proxy, or a
re-published tarball cannot change what the theme ships. That check is only
as good as the manifest: a version bump that skips it would leave the
pipeline failing at download time, deep inside a build log.

This script is the cheap, build-free half:

  * the manifest has an entry for every package build-fonts.py fetches, at
    the version build-fonts.py pins;
  * no other version of those packages is still listed (a bump leaves
    stale lines behind otherwise);
  * every line is well formed and no package is listed twice.

Optional extras:

  --cache DIR   also hash the cached tarballs and compare (skips missing
                files: the cache is optional, its bytes are not);
  --print       print manifest lines for the pinned version, read from
                --cache. Use it after a deliberate IBM_PLEX_VERSION bump.

Exit code 0 means the manifest is in sync; anything else prints the reason.
"""

import argparse
import hashlib
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
BUILD_SCRIPT = REPO / "scripts" / "build-fonts.py"
MANIFEST = REPO / "scripts" / "ci" / "fonts.sha256"

VERSION_RE = re.compile(r'^IBM_PLEX_VERSION\s*=\s*"([^"]+)"$', re.MULTILINE)
PACKAGES_RE = re.compile(r'^PACKAGES\s*=\s*\(([^)]+)\)', re.MULTILINE | re.DOTALL)
FETCH_RE = re.compile(r'^\s*fetch_package\s+"([^"]+)"\s*$', re.MULTILINE)
LOOP_RE = re.compile(
    r"for\s+(\w+)\s+in\s+([^;\n]+);\s*do(.*?)done", re.DOTALL
)
LINE_RE = re.compile(r"^([0-9a-f]{64})[ \t]+(\S+)$")


def die(message):
    print(message, file=sys.stderr)
    raise SystemExit(1)


def read(path):
    try:
        return path.read_text(encoding="utf-8")
    except OSError as exc:
        die("check-font-hashes: %s" % exc)


def pinned_version(build_text):
    match = VERSION_RE.search(build_text)
    if not match:
        die('check-font-hashes: %s has no IBM_PLEX_VERSION = "..." line' % BUILD_SCRIPT)
    return match.group(1)


def fetched_packages(build_text):
    """Packages pinned in build-fonts.py (or legacy shell build-fonts.sh)."""
    seen = []
    tuple_match = PACKAGES_RE.search(build_text)
    if tuple_match:
        for name in re.findall(r'["\']([^"\']+)["\']', tuple_match.group(1)):
            if name not in seen:
                seen.append(name)
    for name in FETCH_RE.findall(build_text):
        if "$" in name:
            continue
        if name not in seen:
            seen.append(name)
    for var, words, body in LOOP_RE.findall(build_text):
        if 'fetch_package "$%s"' % var not in body:
            continue
        for name in words.split():
            if name not in seen:
                seen.append(name)
    if not seen:
        die("check-font-hashes: %s declares no packages" % BUILD_SCRIPT)
    return seen


def parse_manifest(text):
    """Return [(name, digest)] for real lines; die on anything malformed."""
    entries = []
    seen = {}
    for number, raw in enumerate(text.splitlines(), start=1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = LINE_RE.match(line)
        if not match:
            die(
                "check-font-hashes: %s:%d is not '<sha256>  <file>': %r"
                % (MANIFEST, number, raw)
            )
        digest, name = match.groups()
        if name in seen:
            die(
                "check-font-hashes: %s lists %s twice (%d and %d)"
                % (MANIFEST, name, seen[name], number)
            )
        seen[name] = number
        entries.append((name, digest))
    if not entries:
        die("check-font-hashes: %s has no entries" % MANIFEST)
    return entries


def sha256_of(path):
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1 << 20), b""):
            digest.update(chunk)
    return digest.hexdigest()


def check(entries, packages, version):
    problems = []
    by_name = dict(entries)
    wanted = []
    for package in packages:
        name = "%s-%s.tgz" % (package, version)
        wanted.append(name)
        if name not in by_name:
            problems.append(
                "%s is missing — add the sha256 for %s@%s"
                % (name, package, version)
            )
    for package in packages:
        # A version bump leaves the previous tarball line behind. Match
        # "<package>-<digit...>" so plex-sans does not claim plex-sans-jp.
        stale_re = re.compile(r"^%s-\d[^/]*\.tgz$" % re.escape(package))
        for name in by_name:
            if stale_re.match(name) and name not in wanted:
                problems.append(
                    "%s is stale — %s pins %s, so only %s-%s.tgz belongs here"
                    % (name, BUILD_SCRIPT.name, version, package, version)
                )
    return problems


def main(argv):
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--build-script", default=str(BUILD_SCRIPT))
    parser.add_argument("--manifest", default=str(MANIFEST))
    parser.add_argument("--cache", default=None, help="also verify cached tarballs")
    parser.add_argument("--print", dest="print_lines", action="store_true",
                        help="print manifest lines for the pinned version")
    args = parser.parse_args(argv)

    build_text = read(pathlib.Path(args.build_script))
    version = pinned_version(build_text)
    packages = fetched_packages(build_text)
    entries = parse_manifest(read(pathlib.Path(args.manifest)))

    if args.print_lines:
        if not args.cache:
            die("check-font-hashes: --print needs --cache DIR")
        cache = pathlib.Path(args.cache)
        for package in packages:
            name = "%s-%s.tgz" % (package, version)
            archive = cache / name
            if not archive.is_file():
                die("check-font-hashes: %s not in %s" % (name, cache))
            print("%s  %s" % (sha256_of(archive), name))
        return 0

    problems = check(entries, packages, version)

    if args.cache:
        cache = pathlib.Path(args.cache)
        by_name = dict(entries)
        for package in packages:
            name = "%s-%s.tgz" % (package, version)
            archive = cache / name
            if not archive.is_file():
                continue
            actual = sha256_of(archive)
            expected = by_name.get(name)
            if expected and actual != expected:
                problems.append(
                    "%s does not match the manifest\n"
                    "    expected sha256 %s\n"
                    "    actual   sha256 %s"
                    % (archive, expected, actual)
                )

    if problems:
        for problem in problems:
            print("  FAIL  %s" % problem)
        print(
            "\ncheck-font-hashes: %s is out of sync with %s"
            % (args.manifest, args.build_script)
        )
        return 1

    print(
        "font hashes OK (%d package(s) pinned at %s)" % (len(packages), version)
    )
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
