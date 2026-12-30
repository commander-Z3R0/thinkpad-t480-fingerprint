#!/usr/bin/env bash
# Collect read-only diagnostics. Run it with sudo to include the logs.

section() { printf '\n=== %s ===\n' "$1"; }

section "System"
grep -E '^(PRETTY_NAME|VERSION_ID)=' /etc/os-release
echo "Debian base: $(cat /etc/debian_version 2>/dev/null)"
uname -r
python3 --version

section "Sensor"
lsusb | grep -Ei '06cb|138a' || echo "No supported sensor on the USB bus"

section "Packages"
dpkg-query -W -f '${db:Status-Abbrev} ${Package} ${Version}\n' \
    t480-fingerprint fprintd libpam-fprintd 2>/dev/null

section "Firmware"
ls -l /var/lib/python-validity/ 2>&1

section "Services"
systemctl --no-pager --lines=0 status open-fprintd python3-validity 2>&1

section "PAM"
grep -rn pam_fprintd /etc/pam.d || echo "pam_fprintd is not used in /etc/pam.d"

section "Driver log (current boot)"
journalctl --no-pager -b -n 60 -u python3-validity -u open-fprintd 2>&1
