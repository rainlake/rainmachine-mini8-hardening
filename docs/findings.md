# What is inside a RainMachine Mini-8 (hwVer 2, firmware 4.0.1036)

These facts were read from one device on 2026-12-07. Re-check them on yours with
`device/preflight.sh`.

## Platform

- **SoC:** Atheros **AR9331** family; `/proc/cpuinfo` says `Atheros AR9330 rev 1`. MIPS32r2 24Kc, big-endian, **no FPU**, 64 MB RAM (61880 kB
  usable), 16 MiB SPI NOR.
- **OS:** OpenWrt **Barrier Breaker r39917** (`DISTRIB_RELEASE="Bleeding Edge"`), target
  `ar71xx/generic`, profile `RAINMACHINE`.
  - kernel `3.10.32 #2 Wed Jun 7 01:16:56 PDT 2017`
  - uClibc 0.9.33.2
  - busybox 1.19.4
  - 140 packages installed
- **Flash layout (`/proc/mtd`):**

  | partition | name | size |
  |---|---|---|
  | `mtd0` | u-boot | 128 KiB |
  | `mtd1` | kernel | 960 KiB |
  | `mtd2` | rootfs | 15232 KiB |
  | `mtd3` | firmware | kernel + rootfs |
  | `mtd4` | **art** | 64 KiB; radio calibration, irreplaceable |
- **The root filesystem is jffs2, written in place, with no overlay.** 14.9 MB, about 1.7 MB
  free, and Python 2.7 alone takes 11.4 MB.
- **Serial console:** `ttyATH0` at 115200. The stock image runs `askfirst ttyATH0 /bin/ash --login`,
  so a root shell is on serial.

## Source

The vendor publishes its tree at
[sprinkler/rainmachine-openwrt-os](https://github.com/sprinkler/rainmachine-openwrt-os)
(last commit 2017-02-28, `4801c78`), with packages at
[sprinkler/rainmachine-openwrt-packages](https://github.com/sprinkler/rainmachine-openwrt-packages).

- The tree's dropbear version matches the device. It pins OpenSSL 1.0.1f with no security
  patches, dnsmasq 2.66, gcc 4.8-linaro, uClibc 0.9.33.2, and `# CONFIG_IPV6 is not set`.
- Board support is `target/linux/ar71xx/files/arch/mips/ath79/mach-rainmachine.c`.
- A community post reports that the GitHub code does not fully match what is deployed, so
  trust the device over the tree.

**Not published:** the irrigation app (Python 2 bytecode in `/rainmachine-app`), the cloud
client (`/rainmachine-cloud/sprinklerDaemonLinux`, a native uClibc binary), and four kernel
modules. See [reverse-engineering.md](reverse-engineering.md).

## Running services (stock)

| port | process | notes |
|---|---|---|
| tcp 22 | dropbear 2013.59 | password and key auth; kex `diffie-hellman-group1-sha1` only; host keys RSA and DSS |
| tcp+udp 53 | dnsmasq 2.66 (as `nobody`) | **answers recursive queries from the LAN**; `version.bind` reports `dnsmasq-2.66` |
| tcp 80, 443, 8080, 8081 | lighttpd 1.4.46 | web UI and REST API. The cert is the vendor's self-signed `CN=rainmachine.com`, valid to 2036. TLS 1.2 only. Advertises the heartbeat extension |
| tcp 127.0.0.1:18080, udp 15800 | `python main.pyc` | the app: local REST, plus LAN discovery on 15800 |
| (none) | `sprinklerDaemonLinux 18080` | cloud client; calls `https://%s:8000/getCerts` |
| (none) | `rainmachine-watchdog` | polls `127.0.0.1:18080/api/apiVer` every 20 s, with a 180 s timeout |

### What dnsmasq is for (don't remove it)

- **It is the device's own resolver.** `/etc/resolv.conf` points to `127.0.0.1`, and dnsmasq
  forwards to the upstream from `/tmp/resolv.conf.auto`. The cloud client, weather and time
  lookups go through it.
- **In normal wifi-client mode it serves no DHCP.** `dhcp.lan` names `wlan0`, but `wlan0` is
  itself a DHCP client, so nothing listens on port 67.
- **It is the DHCP server for setup mode.** The app (`RMOSGlue/OpenWRT/rmWirelessOpenWRT.pyc`,
  `setOpenAPMode`) turns `wlan0` into an open access point at a static `192.168.13.1` for first
  setup or after a wifi reset, and dnsmasq gives the phone its address. Remove dnsmasq and
  wifi recovery needs a serial console.
- Its recursive DNS on port 53 to the LAN is not needed by anything. With 2.93 that is no
  longer exploitable. If you want it closed, firewall port 53 on `wlan0`, but keep port 67 and
  the loopback resolver.

`/etc/rc.d/S50telnet` exists, but nothing listens on 23: a 2015 vendor commit removed the
port binding.

The unauthenticated `GET https://DEVICE:8080/api/4/apiVer` returns
`{"apiVer": "4.6.1", "hwVer": 2, "swVer": "4.0.1036"}`.

## OpenSSL consumers

The binaries that link `libssl`/`libcrypto.so.1.0.0`:
- `/usr/sbin/lighttpd` and `/usr/lib/lighttpd/mod_openssl.so`
- `/usr/lib/libcurl.so.4.3.0`
- `/usr/lib/python2.7/lib-dynload/_ssl.so`
- pyOpenSSL 0.10's `crypto.so`, `rand.so` and `SSL.so`
- `/rainmachine-cloud/sprinklerDaemonLinux`

They import **615** symbols (`data/openssl-required-symbols.txt`), among them **`SSLv2_method`
and `SSLv2_client_method`**. The binaries are `sstrip`ped, with no section headers, so `nm`
shows nothing. `tools/dynsyms.py` reads the symbols from the dynamic segment instead
(`DT_MIPS_SYMTABNO`).

## The 2018 app CVEs

All four are in the closed app:
- **CVE-2018-6012**: an uploaded weather source runs arbitrary Python (9.8)
- **CVE-2018-6908**: auth bypass with `Host: 127.0.0.1`
- **CVE-2018-6011**: the TOTP is derived from the password hash
- **CVE-2018-6907**: CSRF on the REST API

NVD lists them through 4.0.975, and whether 4.0.1036 fixed them is unconfirmed.

## Watering state during maintenance

The OpenSSL swap stops the app and reboots the device. Do it when no zone or program is
running and none is due within a few minutes. The app's own schedule survives a reboot.
