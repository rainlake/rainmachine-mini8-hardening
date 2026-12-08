# Hardening the RainMachine Mini-8

The **RainMachine Mini-8** (2nd generation, `hwVer 2`) is a wifi sprinkler controller.
It runs a vendor fork of OpenWrt Barrier Breaker on an Atheros AR9331-family SoC (it reports
`AR9330 rev 1`), with kernel 3.10.32. Firmware **4.0.1036** (2021-10-17) is the last release, and it exposes these
to the network:

| service | stock version | problem |
|---|---|---|
| dnsmasq | **2.66** | CVE-2017-14491 heap overflow, a remote code execution (CVSS 9.8), and the rest of the 2017 Google set. It answers DNS, recursion included, to the whole LAN |
| dropbear (ssh) | **2013.59** | CVE-2016-7406 (format string, RCE) and others. Password login is on. Its only kex is `diffie-hellman-group1-sha1` |
| OpenSSL | **1.0.1f** | the Heartbleed release (CVE-2014-0160), plus about 10 years of CVEs. Used by the web UI/API (lighttpd), the app's Python and the cloud client |

No fix is coming from the vendor. This repo replaces those three components **in place**,
leaving RainMachine's closed app and drivers untouched:

| service | after |
|---|---|
| dnsmasq | **2.93** (static, soft-float musl) |
| dropbear | **2026.94** (static, soft-float musl), **key-only**. Negotiates `sntrup761x25519` / `rsa-sha2-256` / `chacha20-poly1305` |
| OpenSSL | **1.0.2u + the 23 Debian stretch-security patches** (through CVE-2022-0778), same `libssl/libcrypto.so.1.0.0` ABI |

All three were installed on a real Mini-8 (firmware 4.0.1036, hwVer 2) on 2026-12-07. After
a reboot, the app, its local API, the cloud client and the Home Assistant `rainmachine`
integration all kept working.

> **Use at your own risk.** This is unofficial and modifies a device that waters your
> garden. The procedure keeps a revert path at every step, and nothing touches the kernel,
> bootloader or flash layout. But you are writing to the root filesystem of a device whose
> only full recovery path is a serial console. **Take the backup first.**

## What is not fixed

- **The 2018 CVEs in RainMachine's own app**: CVE-2018-6012 (code execution through an uploaded
  weather source), CVE-2018-6908 (auth bypass with `Host: 127.0.0.1`), CVE-2018-6011
  and CVE-2018-6907. NVD lists them through 4.0.975, and whether 4.0.1036 fixed them is
  unconfirmed. The app is closed source, so it cannot be rebuilt. Mitigate:
  - keep the device on an **internet-blocked VLAN**
  - turn **cloud/remote access off** if you don't need it
  - **never use "add weather source"** (the vendor's own workaround for 6012)
- **The kernel** (3.10.32) and **Python 2.7.3**. A newer kernel would need the four closed
  driver modules reimplemented; see [docs/reverse-engineering.md](docs/reverse-engineering.md).
- dnsmasq still answers recursive DNS to the LAN, as stock does. It's no longer exploitable
  that way, but you can firewall port 53 to the device if nothing needs it. **Don't remove
  dnsmasq**: it is the device's own resolver and the DHCP server for setup mode
  ([findings](docs/findings.md#what-dnsmasq-is-for-dont-remove-it)).

## Quick start

```sh
# 0. Your public key on the device (it becomes key-only in step 4). The stock
#    dropbear needs legacy algorithms; host/common.sh adds them for you.
ssh -o KexAlgorithms=+diffie-hellman-group1-sha1 -o HostKeyAlgorithms=+ssh-rsa \
    -o PubkeyAcceptedAlgorithms=+ssh-rsa root@DEVICE \
    "cat >> /etc/dropbear/authorized_keys; chmod 600 /etc/dropbear/authorized_keys" < ~/.ssh/id_rsa.pub
#    (RSA: the stock dropbear does not know ed25519 keys)

host/backup.sh DEVICE                              # 1. full backup (SECRET; mode 600)
host/push.sh DEVICE                                # 2. stage binaries in /tmp (RAM), MD5-checked
ssh root@DEVICE sh -s < device/preflight.sh        #    read-only checks
ssh root@DEVICE sh -s < device/test-in-tmp.sh      #    try everything from /tmp first
ssh root@DEVICE sh -s < device/install-dnsmasq.sh  # 3. self-reverting in 15 s on failure
ssh root@DEVICE sh -s < device/install-dropbear.sh # 4. dead-man switch, then within 90 s:
host/confirm-dropbear.sh DEVICE                    #    confirms only via the NEW dropbear
host/push.sh DEVICE                                # 5. re-stage if /tmp was cleared, then with
ssh root@DEVICE sh -s < device/install-openssl.sh  #    NO zone running: swap + reboot
ssh root@DEVICE sh -s < device/verify.sh           # 6. after ~90 s
```

(`ssh root@DEVICE` above needs the legacy options until step 4 is done. The `host/`
scripts add them automatically.)

Read [docs/install.md](docs/install.md) before you start. It explains each step, the traps
behind it, and how to roll back.

## Repository layout

| path | what |
|---|---|
| `binaries/` | prebuilt `dnsmasq`, `dropbearmulti`, `libcrypto.so.1.0.0` and `libssl.so.1.0.0`, with `SHA256SUMS`, `MD5SUMS` and [build info](binaries/README.md) |
| `device/` | scripts that run **on** the device, via `ssh root@DEVICE sh -s < …` |
| `host/` | scripts that run on your computer: backup, push and confirm |
| `scripts/` | fetch (checksum-verified) and the reproducible docker builds |
| `tools/` | `dynsyms.py`, which reads symbols from `sstrip`ped MIPS ELF files, and `check-symbols.py`, which checks the OpenSSL ABI |
| `data/` | the 615 OpenSSL symbols the device's binaries import |
| `docs/` | [findings](docs/findings.md), [install](docs/install.md), [build](docs/build.md), [reverse engineering](docs/reverse-engineering.md) |
| `licenses/` | upstream licenses of the shipped binaries |

## The five things most likely to bite you

1. **The AR9331 has no FPU and the stock kernel does not emulate one.** A binary with a
   single floating-point instruction doesn't crash: it spins forever at 100 % CPU. Most
   prebuilt MIPS toolchains are hard-float. Everything here is soft-float, and the build
   fails if any FPU instruction appears.
2. **The app imports `SSLv2_method`.** OpenSSL ≥ 1.0.2g removes it unless built `enable-ssl2`,
   and without it Python's `ssl` module, and so the whole app, fails to load.
3. **The stock init scripts don't stop lighttpd or the app.** The OpenSSL swap signals the
   processes itself and waits until nothing maps the libraries.
4. **Confirm the ssh swap only from the new dropbear.** An early confirmation can land on
   the old one.
5. **The root filesystem is jffs2 with about 1.7 MB free and no overlay.** There is no
   "factory reset" layer underneath your changes, so the backup is your rollback.

## License

The scripts and docs in this repo are MIT-licensed (see `LICENSE`). The binaries in `binaries/`
are built unmodified from upstream sources, except for one one-line default change in dropbear
described in [binaries/README.md](binaries/README.md). They remain under their own licenses:
dnsmasq GPL-2.0, dropbear MIT-style, OpenSSL the OpenSSL/SSLeay license (`licenses/`).

**Corresponding source:** the exact tarballs the binaries were built from (dnsmasq, dropbear,
OpenSSL and the Debian patch set, each matching the SHA-256 pinned in
`scripts/fetch-sources.sh`) are attached to the
[`v2026.12.07` release](https://github.com/rainlake/rainmachine-mini8-hardening/releases/tag/v2026.12.07).
Together with the build scripts in this repo, they are the complete corresponding source. The
only source change, to dropbear, is the `sed` in `scripts/build-static.sh`.

RainMachine is a trademark of Green Electronics LLC. This project is not affiliated with or
endorsed by them.
