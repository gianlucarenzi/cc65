#!/bin/bash
# build-cc65-deb.sh — rebuild cc65 as a proper .deb from a pinned
# upstream git commit, with the include/lib/cfg search paths compiled in
# (-DCA65_INC etc., derived from PREFIX=/usr by src/Makefile), so the
# result works standalone on any Debian machine without CC65_HOME.
#
# Background: the cc65 package shipped in Debian 13 (2.19-2, self-reports
# as "V2.18") produces a linker (ld65) chunk-header bug that corrupts the
# AUTORUN.SYS RUNAD/INITAD trailer for the ATARI_PBI project's
# TESTPLR.COM (crashes on real DOS boot). The upstream git snapshot at
# c720c3c48 (already in production use on the project's Debian 11 box)
# does not have this bug. This script reproduces that exact build as an
# installable .deb, from a plain upstream cc65 git clone, on any Debian
# release recent enough to have a compatible cc65 source package.
#
# Usage:
#   ./build-cc65-deb.sh [commit] [debian-src-version]
#
#   commit               git commit/tag to build (default: c720c3c48)
#   debian-src-version   Debian cc65 source package to borrow debian/
#                         packaging from (default: 2.19-2)
#
# Run from anywhere inside this cc65 git clone. Produces
# ../cc65_<version>_amd64.deb (+ cc65-doc, cc65-dbgsym) one directory
# above the repo. Needs no root privileges except to install missing
# build dependencies (asked interactively, see check_build_deps below).

set -euo pipefail

COMMIT="${1:-c720c3c48}"
DEBIAN_SRC_VERSION="${2:-2.19-2}"
MIRROR="${DEBIAN_MIRROR:-http://deb.debian.org/debian}"

REPO_ROOT="$(cd "$(dirname "$(readlink -f "$0")")" && git rev-parse --show-toplevel)"
cd "$REPO_ROOT"

if [ ! -f src/ca65/incpath.c ]; then
    echo "error: $REPO_ROOT doesn't look like a cc65 source checkout" >&2
    exit 1
fi

check_build_deps() {
    local need=() pkgs=(dpkg-dev debhelper fakeroot linuxdoc-tools)
    for p in "${pkgs[@]}"; do
        dpkg -s "$p" >/dev/null 2>&1 || need+=("$p")
    done
    if [ "${#need[@]}" -gt 0 ]; then
        echo "Missing build dependencies: ${need[*]}"
        read -r -p "Install them now with 'sudo apt-get install -y ${need[*]}'? [y/N] " ans
        case "$ans" in
            [yY]*) sudo apt-get install -y "${need[@]}" ;;
            *) echo "Cannot continue without them." >&2; exit 1 ;;
        esac
    fi
}

require_clean_tree() {
    if ! git diff --quiet || ! git diff --cached --quiet; then
        echo "error: tracked files have uncommitted changes — commit or stash first." >&2
        exit 1
    fi
}

echo "== 1/5: checking build dependencies =="
check_build_deps

echo "== 2/5: checking out cc65 @ $COMMIT =="
require_clean_tree
git fetch --quiet origin 2>/dev/null || true
git checkout "$COMMIT"

echo "== 3/5: fetching Debian packaging (cc65 $DEBIAN_SRC_VERSION) =="
rm -rf debian
WORKDIR="$(mktemp -d)"
trap 'rm -rf "$WORKDIR"' EXIT
curl -sf -o "$WORKDIR/cc65.debian.tar.xz" \
    "$MIRROR/pool/main/c/cc65/cc65_${DEBIAN_SRC_VERSION}.debian.tar.xz"
tar xf "$WORKDIR/cc65.debian.tar.xz"

# The "package-version" quilt patch touches src/Makefile and
# src/common/version.c with context lines tied to the exact release the
# Debian packaging was cut from; on an arbitrary newer commit it may not
# apply. It's cosmetic (controls the --V banner string) so just drop it —
# the resulting binary reports its real git commit instead, which is more
# useful for this use case anyway.
: > debian/patches/series

# Debian's debian/rules runs the whole dh sequence (build + regression
# test suite) with --no-parallel. Dropping it lets dh_auto_build and
# dh_auto_test use all cores (~2.5x faster on a 4-core box: 16m56s -> 6m43s
# in testing, same test results either way).
sed -i 's/dh \$@ --no-parallel/dh $@/' debian/rules

echo "== 4/5: changelog entry =="
export DEBFULLNAME="${DEBFULLNAME:-$(git config user.name || echo 'Unknown')}"
export DEBEMAIL="${DEBEMAIL:-$(git config user.email || echo 'unknown@localhost')}"
dch --newversion "2.19.0+git.${COMMIT}-0local1" --distribution unstable \
    "Local rebuild from upstream git commit ${COMMIT}, packaged with Debian ${DEBIAN_SRC_VERSION}'s debian/ rules (PREFIX=/usr, so CA65_INC/CC65_INC/etc. are compiled in — no CC65_HOME needed at runtime)."

echo "== 5/5: building =="
JOBS="$(nproc)"
dpkg-buildpackage -us -uc -b -j"$JOBS"

echo
echo "Done. Packages in $(dirname "$REPO_ROOT"):"
ls -1 "$(dirname "$REPO_ROOT")"/cc65{,-doc,-dbgsym}_"2.19.0+git.${COMMIT}-0local1"_*.deb 2>/dev/null
echo
echo "Install with:"
echo "  sudo dpkg -i $(dirname "$REPO_ROOT")/cc65_2.19.0+git.${COMMIT}-0local1_amd64.deb $(dirname "$REPO_ROOT")/cc65-doc_2.19.0+git.${COMMIT}-0local1_all.deb"
