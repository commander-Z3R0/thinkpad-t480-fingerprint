#!/usr/bin/env bash
# Build the t480-fingerprint package into dist/. Run it on the Debian release
# you are targeting (the CI workflow does this inside Debian containers).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
chmod 755 "$WORK"
SRC="$WORK/t480-fingerprint"

# Pinned upstream commits. Refresh the patches when changing these.
OPEN_FPRINTD_COMMIT=b7073730bccca36e84484e3fcb4f8253ea038d07
PYTHON_VALIDITY_COMMIT=a6bbc21dce7b8b3c3cd92378a0b2579a2fb45920

# Version suffix, for example "deb13" on Debian 13.
. /etc/os-release
SUITE=${SUITE_TAG:-deb${VERSION_ID%%.*}}

# fetch_source <upstream repo> <commit>
fetch_source() {
    local repo=$1 commit=$2 dir="$SRC/$1" patch

    git init -q "$dir"
    git -C "$dir" fetch -q --depth 1 "https://github.com/uunicorn/$repo.git" "$commit"
    git -C "$dir" checkout -q FETCH_HEAD
    for patch in "$ROOT/patches/$repo"/*.patch; do
        echo "Applying $repo/$(basename "$patch")"
        git -C "$dir" apply "$patch"
    done
}

mkdir -p "$SRC/prebuilt"
fetch_source open-fprintd "$OPEN_FPRINTD_COMMIT"
fetch_source python-validity "$PYTHON_VALIDITY_COMMIT"

# Upstream unit tests; they do not need the sensor. One of them checks the
# systemd unit, so give it the unit that is actually packaged.
cp "$ROOT/packaging/debian/t480-fingerprint.python3-validity.service" \
    "$SRC/python-validity/debian/python3-validity.service"
(cd "$SRC/python-validity" &&
    PYTHONDONTWRITEBYTECODE=1 python3 -m pytest -q -p no:cacheprovider)

# Take the client tools and the PAM module from the distribution's packages.
# The daemon and the pam-auth-update profile are left out on purpose.
(cd "$WORK" && apt-get download fprintd libpam-fprintd)
dpkg-deb -x "$WORK"/fprintd_*.deb "$WORK/orig"
dpkg-deb -x "$WORK"/libpam-fprintd_*.deb "$WORK/orig"
(cd "$WORK/orig" &&
    find . \( -path './usr/bin/fprintd-*' -o -path './usr/share/man/*' \
        -o -path './usr/share/locale/*' -o -name pam_fprintd.so \) \
        ! -type d -print0 |
    xargs -0 cp -a --parents -t "$SRC/prebuilt")
find "$SRC/prebuilt" -name pam_fprintd.so | grep -q . # Fail if it is missing.
install -Dm644 "$WORK/orig/usr/share/doc/fprintd/copyright" \
    "$SRC/prebuilt/usr/share/doc/t480-fingerprint/fprintd.copyright"

cp -r "$ROOT/packaging/debian" "$SRC/debian"
sed -i "s/@SUITE@/$SUITE/" "$SRC/debian/changelog"
(cd "$SRC" && dpkg-buildpackage -us -uc -b)

rm -rf "$ROOT/dist"
mkdir -p "$ROOT/dist"
mv "$WORK"/t480-fingerprint_*.deb "$ROOT/dist/"
(cd "$ROOT/dist" && sha256sum ./*.deb > SHA256SUMS)
ls -l "$ROOT/dist"
