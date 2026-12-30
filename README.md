# ThinkPad T480 fingerprint reader package for Debian 13 and Parrot 7

Builds one Debian package, `t480-fingerprint`, for the Synaptics Metallica MIS
reader (`06cb:009a`) with GitHub Actions. The stock `fprintd` does not support
this sensor.

The package contains:

- the sensor driver, from [python-validity](https://github.com/uunicorn/python-validity)
- the D-Bus service, from [open-fprintd](https://github.com/uunicorn/open-fprintd)
- the `fprintd-*` tools and `pam_fprintd.so`, unmodified from Debian

It never changes the PAM configuration.

## Build

Supported systems: Debian 13 and Parrot 7, on amd64.

Every push to `main` or `master` builds the package and tests its installation
and removal, without publishing it. Changes that only touch Markdown files do
not trigger a build.

To publish a release, open **Actions > Build Debian package > Run workflow** and
enter the tag, for example `1.2.0`. The workflow creates the tag `v1.2.0` and
the release. Use a higher number each time so that `apt` sees an upgrade.

## Install

Download the `.deb` from the latest release, then run:

```bash
sudo apt install ./t480-fingerprint_*.deb
```

Use `apt` rather than `dpkg -i`, which does not install dependencies. The
installation replaces the stock `fprintd` and `libpam-fprintd` if present,
downloads the sensor firmware from Lenovo (checked against a SHA-512 hash) and
starts the services.

Enroll and test a finger. Enrolling asks for your password, as the stock
`fprintd` does. Without a graphical session, for example over SSH, use
`sudo fprintd-enroll "$USER"` instead:

```bash
fprintd-enroll
fprintd-verify
```

## Enable it in PAM (optional, manual)

Do this only after `fprintd-verify` reports `verify-match`, and keep a root
shell open while testing. The safest use is unlocking the screen. Add this line
above `@include common-auth` in the `/etc/pam.d` file of your screen locker:

```
auth sufficient pam_fprintd.so max-tries=1 timeout=10
```

Use `sufficient`, never `required`, so that the password keeps working.

Adding the line to `/etc/pam.d/sudo` is not recommended: a finger touch could
approve a command you did not expect (CVE-2024-37408).

## Remove

```bash
sudo dpkg -r t480-fingerprint
```

This stops the services and deletes the files, the firmware and the driver
data. If you added `pam_fprintd` lines to `/etc/pam.d`, delete them first:
removal is refused while they exist, because `sudo` or login could break.

A package cannot undo two things:

- **Fingerprints stored in the sensor chip.** Run `fprintd-delete "$USER"`
  before removing the package to erase yours.
- **A stock `fprintd` that was replaced.** Reinstall it with
  `sudo apt install fprintd libpam-fprintd` if you had it.

Dependencies that nothing else needs are removed by `sudo apt autoremove`.

## Troubleshooting

Collect diagnostics with `sudo ./scripts/doctor.sh`.

**The firmware download failed during installation:**

```bash
sudo validity-sensors-firmware
sudo systemctl start python3-validity
```

**`No devices available`**: the driver is not running or is still starting.

```bash
sudo systemctl reset-failed python3-validity
sudo systemctl restart python3-validity
journalctl -b -u python3-validity
```

**`Signature validation failed`, or failures after using Windows**: the sensor
is paired with another system. A factory reset clears the pairing. **It also
erases every fingerprint stored in the sensor, including those of Windows.**

```bash
sudo systemctl stop python3-validity
sudo python3 /usr/share/python-validity/playground/factory-reset.py
sudo systemctl start python3-validity
```

## Changes to upstream

The sources are fetched at the commits pinned in `scripts/build.sh`. The files
in `patches/` are applied on top:

- Initialisation, resume and restart fixes for `06cb:009a`, from the open
  upstream pull request [python-validity#290](https://github.com/uunicorn/python-validity/pull/290).
- Firmware kept in `/var/lib/python-validity`, because `/run` is cleared on
  every boot.
- Suspend and resume handled through logind, based on open-fprintd pull
  requests #24 and #30.
- Driver-side D-Bus methods restricted to root. Upstream lets any local process
  register itself as the sensor, which would let it approve a PAM login.
- Enrolling and deleting fingers requires polkit authorization, as in the stock
  `fprintd`. Upstream allows both without a password.

## Security

The driver is reverse-engineered, experimental software, and its authors warn
that it lacks proper authorisation checks. Treat the fingerprint as a
convenience and keep a strong password and disk encryption.

The package requires `libdbus-1-3` 1.16.6 or later, which fixes CVE-2026-143951.
It bundles `pam_fprintd.so` and the `fprintd-*` tools, so publish a new release
whenever Debian updates its `fprintd` source package.

## Licences

The packaging and scripts are under the MIT licence (see `LICENSE`). Patches
follow the licence of the project they modify: MIT for python-validity (its
firmware helper is GPL-3+) and GPL-2+ for open-fprintd.
