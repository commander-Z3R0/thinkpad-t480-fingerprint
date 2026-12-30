#!/usr/bin/env bash
# Check that the package installs over the stock fprintd, that its modules
# load, and that removing it leaves nothing behind. Meant for disposable
# containers such as CI jobs.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)

step() { printf '\n--- %s\n' "$1"; }
pam_state() { find /etc/pam.d -type f -exec sha256sum {} + | sort; }

step "Install over the stock fprintd"
apt-get install -y --no-install-recommends fprintd
# The stock PAM package manages its own PAM profile, so drop it before taking
# the reference snapshot.
apt-get purge -y libpam-fprintd
pam_before=$(pam_state)
apt-get install -y --no-install-recommends "$ROOT"/dist/*.deb
apt-get check

step "Import every module with the system Python"
/usr/bin/python3 - <<'PY'
import importlib
import pkgutil

for name in ('validitysensor', 'openfprintd'):
    package = importlib.import_module(name)
    for module in pkgutil.iter_modules(package.__path__):
        importlib.import_module(name + '.' + module.name)
        print('ok', name + '.' + module.name)
PY
/usr/lib/python-validity/dbus-service --help >/dev/null
/usr/lib/open-fprintd/open-fprintd --help >/dev/null

step "Check the libraries of the bundled binaries"
binaries=$(dpkg -L t480-fingerprint | grep -E '/fprintd-[a-z]+$|/pam_fprintd\.so$')
for file in $binaries; do
    if ldd "$file" | grep 'not found'; then
        echo "$file has missing libraries" >&2
        exit 1
    fi
done

step "Remove the package and look for leftovers"
files=$(dpkg -L t480-fingerprint)
dpkg -r t480-fingerprint
leftovers=0
while read -r file; do
    if [ -f "$file" ] || [ -L "$file" ] && [ ! -d "$file" ]; then
        echo "Left behind: $file" >&2
        leftovers=1
    fi
done <<< "$files"
for dir in /var/lib/python-validity /usr/lib/open-fprintd /usr/lib/python-validity \
    /usr/lib/python3/dist-packages/{validitysensor,openfprintd}; do
    if [ -e "$dir" ]; then
        echo "Left behind: $dir" >&2
        leftovers=1
    fi
done
[ "$leftovers" -eq 0 ]

step "Check that the PAM configuration never changed"
[ "$pam_before" = "$(pam_state)" ]

step "All checks passed"
