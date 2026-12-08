# Prebuilt binaries

The target is the RainMachine Mini-8 hwVer 2: Atheros AR9331, MIPS32r2 24Kc, big-endian,
**no FPU**, uClibc 0.9.33.2, kernel 3.10.32. Built 2026-12-07.

| file | version | built with | size | notes |
|---|---|---|---|---|
| `dnsmasq` | 2.93 | Zig 0.17.1, `-target mips-linux-musleabi -mcpu=mips32r2+soft_float`, static | 488 KiB | `-DNO_DHCP6 -DNO_AUTH -DNO_IPSET -DNO_NFTSET -DNO_LOOP -DNO_INOTIFY -DNO_DUMPFILE -DNO_ID`. DHCP and TFTP stay in, as in the stock build |
| `dropbearmulti` | 2026.94 | same | 609 KiB | multi-call `dropbear dbclient dropbearkey scp`. DSS, `diffie-hellman-group1-sha1` and group14-sha1 are off. **One source change:** the default `authorized_keys_dir` is `/etc/dropbear` instead of `~/.ssh`, matching OpenWrt, because the stock init script passes no `-D` |
| `libcrypto.so.1.0.0` | OpenSSL 1.0.2u + Debian `1.0.2u-1~deb9u7` security patches | vendor toolchain: gcc 4.8-linaro, uClibc 0.9.33.2, `linux-mips32 -march=24kc` | 1.8 MB | the 23 patches from `CVE-2020-1968.patch` to `CVE-2022-0778.patch` |
| `libssl.so.1.0.0` | same | same | 403 KiB | built `enable-ssl2`, because the device's Python imports `SSLv2_method`. SSLv2 stays off in negotiation |

Every file has been checked for:
- **0 FPU instructions** (`objdump -d`)
- the right SONAMEs and `NEEDED` entries (`libc.so.0`, `libdl.so.0`, `libgcc_s.so.1`)
- all **615** symbols the device's binaries import (`tools/check-symbols.py`)

Static musl is used for dnsmasq and dropbear because the vendor's uClibc was built
**without IPv6**, and current dnsmasq cannot compile IPv6 out. A static binary doesn't depend
on the device's libc at all. OpenSSL has to be a uClibc shared library, because the device's
existing binaries link against it.

## Sources

All source checksums are in `scripts/fetch-sources.sh`:
- dnsmasq 2.93: GPG-signed by Simon Kelley, `D6EA CBD6 EE46 B834 248D 1112 15CD DA6A E191 35A2`
- dropbear 2026.94: signed by Matt Johnston's release key, `F734 7EF2 EE2E 07A2 6762 8CA9 4493 1494 F29C 6773`
- OpenSSL 1.0.2u: the orig tarball matches openssl.org's published SHA-256
- Debian deb9u7 patches: the `.dsc` is signed by a Debian developer key from the Debian keyring

## Reproduce

```sh
scripts/fetch-sources.sh && scripts/build-all.sh   # output in ./out
```

This rebuilds from the same pinned sources with the same compilers and options. Byte-identical
output has **not** been verified: the toolchains may embed timestamps, so a rebuild can differ
from `SHA256SUMS` and still be correct. `build-all.sh` checks what matters on the device (no FPU
instructions, the SONAMEs, and the 615 required OpenSSL symbols).

The exact source tarballs used are also attached to the
[`v2026.12.07` release](https://github.com/rainlake/rainmachine-mini8-hardening/releases/tag/v2026.12.07).

The Zig and gcc builds are not guaranteed to be bit-for-bit reproducible across hosts.
`build-all.sh` re-runs the FPU, SONAME and symbol checks on whatever it produces.
