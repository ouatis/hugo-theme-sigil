#!/usr/bin/env bash
# Prepare the IBM Plex Sans family for the theme demo.
#
# Three modes:
#   full    (default) latin + SC + JP official split shards
#   latin           latin only — the bootstrap subset committed to the repo
#   corpus          latin + a small SC corpus subset scanned from the example
#                   site's own characters (the demo's CJK in real Plex,
#                   ~1/20th of the full-font weight)
#
# SC and JP keep their own unicode-range CSS so Japanese kanji do not
# accidentally use simplified-Chinese glyphs.
#
# A pure-python equivalent lives in build-fonts.py (no bash required); the
# corpus subsetting lives in build-fonts-corpus.py.
set -euo pipefail
cd "$(dirname "$0")/.."

# Python: see scripts/lib-python.sh (python3 on Windows is often the Store
# stub that exits 49 with no output).
# shellcheck source=scripts/lib-python.sh
. scripts/lib-python.sh
sg_resolve_python || { echo "build-fonts: no working python3 — set SG_PYTHON" >&2; exit 1; }
export SG_PY

IBM_PLEX_VERSION="1.1.0"
FONT_DIR="static/fonts/ibm-plex"
CACHE_DIR="${IBM_PLEX_CACHE_DIR:-.cache/ibm-plex}"
FONT_HASHES="scripts/ci/fonts.sha256"
MODE="${1:-full}"

case "$MODE" in
    full|latin|corpus) ;;
    *) echo "usage: $0 [full|latin|corpus]" >&2; exit 1 ;;
esac

mkdir -p "$CACHE_DIR" "$FONT_DIR"

command -v curl >/dev/null || { echo "curl is required" >&2; exit 1; }
command -v tar >/dev/null || { echo "tar is required" >&2; exit 1; }

# --wildcards is a GNU extension; macOS bsdtar matches patterns natively
# and rejects the flag. Detect once, use everywhere.
if tar --version 2>/dev/null | grep -q GNU; then
    TAR_WILDCARDS=(--wildcards)
else
    TAR_WILDCARDS=()
fi

# The bytes we ship are pinned: a restored CI cache, a proxy that rewrites
# bodies, or a re-published tarball must not change them silently. The hashes
# live in scripts/ci/fonts.sha256 and carry the version in the file name, so a
# deliberate IBM_PLEX_VERSION bump fails here until the manifest is updated on
# purpose (see the header of that file for the two commands that do it).
sha256_of() {
    "$SG_PY" - "$1" <<'PY'
import hashlib, sys
digest = hashlib.sha256()
with open(sys.argv[1], "rb") as handle:
    for chunk in iter(lambda: handle.read(1 << 20), b""):
        digest.update(chunk)
print(digest.hexdigest())
PY
}

expected_hash() {
    "$SG_PY" - "$FONT_HASHES" "$1" <<'PY'
import sys
manifest, name = sys.argv[1], sys.argv[2]
try:
    lines = open(manifest, encoding="utf-8").read().splitlines()
except OSError as exc:
    sys.exit("build-fonts: %s: %s" % (manifest, exc))
for line in lines:
    line = line.strip()
    if not line or line.startswith("#"):
        continue
    parts = line.split()
    if len(parts) == 2 and parts[1] == name:
        print(parts[0])
        break
PY
}

verify_package() {
    local name="$1" path="$2"
    local want actual
    want="$(expected_hash "$name")" || return 1
    if [ -z "$want" ]; then
        echo "build-fonts: ${FONT_HASHES} has no sha256 for ${name}." >&2
        echo "build-fonts: add one before downloading — see the header of that file." >&2
        return 1
    fi
    actual="$(sha256_of "$path")"
    if [ "$actual" != "$want" ]; then
        echo "build-fonts: ${name} does not match ${FONT_HASHES}" >&2
        echo "  expected sha256 ${want}" >&2
        echo "  actual   sha256 ${actual}" >&2
        return 1
    fi
}

fetch_package() {
    local pkg="$1"
    local name="${pkg}-${IBM_PLEX_VERSION}.tgz"
    local archive="${CACHE_DIR}/${name}"
    local url="https://registry.npmjs.org/@ibm/${pkg}/-/${name}"
    local tmp="${archive}.tmp.$$"

    if [ -s "$archive" ] && tar -tzf "$archive" >/dev/null 2>&1; then
        # Verify the cache too, not just the download: the CI cache is restored
        # from a key alone, so its warm path is exactly where a wrong tarball
        # would go unnoticed. A mismatched copy is thrown away and re-fetched.
        if verify_package "$name" "$archive"; then
            return
        fi
        echo "build-fonts: discarding the cached ${name} and downloading it again" >&2
    fi

    rm -f "$archive" "$tmp"
    echo "Downloading @ibm/${pkg}@${IBM_PLEX_VERSION}..."
    curl -fL --retry 3 --retry-all-errors --connect-timeout 20 -o "$tmp" "$url"
    tar -tzf "$tmp" >/dev/null
    if ! verify_package "$name" "$tmp"; then
        rm -f "$tmp"
        echo "build-fonts: refusing to keep ${name} — the download does not match ${FONT_HASHES}" >&2
        exit 1
    fi
    mv "$tmp" "$archive"
}

if [ "$MODE" = "latin" ]; then
    fetch_package "plex-sans"
elif [ "$MODE" = "corpus" ]; then
    fetch_package "plex-sans"
    fetch_package "plex-sans-sc"
    fetch_package "plex-sans-jp"
else
    for pkg in plex-sans plex-sans-sc plex-sans-jp; do
        fetch_package "$pkg"
    done
fi

rm -rf "static/fonts/split" "static/fonts/charset.txt" "${FONT_DIR}"
mkdir -p "${FONT_DIR}/latin"
if [ "$MODE" = "full" ]; then
    mkdir -p "${FONT_DIR}/sc" "${FONT_DIR}/jp"
fi
if [ "$MODE" = "corpus" ]; then
    # pyftsubset 的源:SC complete hinted woff2(Regular/Bold)
    mkdir -p "${CACHE_DIR}/work"
    for weight in Regular Bold; do
        tar -xzf "${CACHE_DIR}/plex-sans-sc-${IBM_PLEX_VERSION}.tgz" \
            -C "${CACHE_DIR}/work" --strip-components=5 ${TAR_WILDCARDS[@]+"${TAR_WILDCARDS[@]}"} \
            "package/fonts/complete/woff2/hinted/IBMPlexSansSC-${weight}.woff2"
    done
    for weight in Regular Bold; do
        tar -xzf "${CACHE_DIR}/plex-sans-jp-${IBM_PLEX_VERSION}.tgz" \
            -C "${CACHE_DIR}/work" --strip-components=5 ${TAR_WILDCARDS[@]+"${TAR_WILDCARDS[@]}"} \
            "package/fonts/complete/woff2/hinted/IBMPlexSansJP-${weight}.woff2"
    done
fi

for weight in Regular SemiBold Bold; do
    tar -xzf "${CACHE_DIR}/plex-sans-${IBM_PLEX_VERSION}.tgz" \
        -C "${FONT_DIR}/latin" --strip-components=4 ${TAR_WILDCARDS[@]+"${TAR_WILDCARDS[@]}"} \
        "package/fonts/split/woff2/IBMPlexSans-${weight}*.css" \
        "package/fonts/split/woff2/IBMPlexSans-${weight}*.woff2"
    if [ "$MODE" = "full" ]; then
        tar -xzf "${CACHE_DIR}/plex-sans-sc-${IBM_PLEX_VERSION}.tgz" \
            -C "${FONT_DIR}/sc" --strip-components=5 ${TAR_WILDCARDS[@]+"${TAR_WILDCARDS[@]}"} \
            "package/fonts/split/woff2/hinted/IBMPlexSansSC-${weight}*.css" \
            "package/fonts/split/woff2/hinted/IBMPlexSansSC-${weight}*.woff2"
        tar -xzf "${CACHE_DIR}/plex-sans-jp-${IBM_PLEX_VERSION}.tgz" \
            -C "${FONT_DIR}/jp" --strip-components=5 ${TAR_WILDCARDS[@]+"${TAR_WILDCARDS[@]}"} \
            "package/fonts/split/woff2/hinted/IBMPlexSansJP-${weight}*.css" \
            "package/fonts/split/woff2/hinted/IBMPlexSansJP-${weight}*.woff2"
    fi
done

# 每条 @font-face 补 font-display: swap——官方分片 css 没有这一行,
# 字体加载期文字会按浏览器默认策略隐身(Speed Index 杀手)
"$SG_PY" - <<'PY'
import glob, re
for path in glob.glob("static/fonts/ibm-plex/*/*.css"):
    css = open(path, encoding="utf-8").read()
    if "font-display" in css:
        continue
    # The official split css ends each @font-face on a property with no
    # trailing semicolon (usually unicode-range). Appending font-display
    # without one would merge the two: the CSS parser reads
    # "unicode-range: U+... font-display: swap" as one declaration, so the
    # range is ignored and font-display never applies. Ensure the captured
    # body ends with a semicolon before appending.
    def _semi(m):
        body = m.group(1).rstrip()
        if not body.endswith(";"):
            body += ";"
        return f"{body}\n  font-display: swap;\n}}"
    css, n = re.subn(r'(@font-face\s*\{[^}]*?)\}', _semi, css)
    open(path, "w", encoding="utf-8").write(css)
    print(f"font-display: swap -> {path} ({n} faces)")
PY

if [ "$MODE" = "corpus" ]; then
    "$SG_PY" scripts/build-fonts-corpus.py
fi

{
    printf '%s\n' "/* IBM Plex Sans family, generated from @ibm/plex-sans ${IBM_PLEX_VERSION} packages. */"
    printf '%s\n' '@import url("./latin/IBMPlexSans-Regular.css");'
    printf '%s\n' '@import url("./latin/IBMPlexSans-SemiBold.css");'
    printf '%s\n' '@import url("./latin/IBMPlexSans-Bold.css");'
    if [ "$MODE" = "full" ]; then
        printf '%s\n' '@import url("./sc/IBMPlexSansSC-Regular.css");'
        printf '%s\n' '@import url("./sc/IBMPlexSansSC-SemiBold.css");'
        printf '%s\n' '@import url("./sc/IBMPlexSansSC-Bold.css");'
        printf '%s\n' '@import url("./jp/IBMPlexSansJP-Regular.css");'
        printf '%s\n' '@import url("./jp/IBMPlexSansJP-SemiBold.css");'
        printf '%s\n' '@import url("./jp/IBMPlexSansJP-Bold.css");'
    elif [ "$MODE" = "corpus" ]; then
        printf '%s\n' '@import url("./sc/corpus.css");'
        printf '%s\n' '@import url("./jp/corpus.css");'
    fi
} > "${FONT_DIR}/result.css"

find "${FONT_DIR}" -type f -name '*.bin' -delete
printf 'IBM Plex assets (%s mode): ' "$MODE"
find "${FONT_DIR}" -type f | wc -l
