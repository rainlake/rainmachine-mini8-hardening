# Building from source

```sh
scripts/fetch-sources.sh     # everything into ./dl, each file checked by SHA-256
scripts/build-all.sh         # docker; output in ./out
```

`build-all.sh` runs five stages:

1. **GPG check:** dnsmasq (Simon Kelley), dropbear (Matt Johnston) and the Debian `.dsc`
   (Debian keyring), in a throwaway container.
2. **`build-static.sh`:** Zig 0.17.1 cross-compiles static soft-float musl dnsmasq and
   dropbear, natively on arm64 or x86_64, in minutes. It fails if any FPU instruction is
   present.
3. **`build-toolchain.sh`:** the vendor's own OpenWrt toolchain from
   `sprinkler/rainmachine-openwrt-os` at `4801c78`, in `ubuntu:14.04` on **linux/amd64**.
   That takes hours under emulation on Apple silicon, and the state lives in the docker volume
   `rm-hardening-build`, so a re-run resumes.
4. **`build-openssl.sh`:** OpenSSL 1.0.2u plus Debian's security patches, using that toolchain.
5. **Checks:** FPU scan, SONAMEs and `tools/check-symbols.py` against the 615 required symbols.

## Things that went wrong, so you don't repeat them

- **Hard-float binaries hang the device.** The first dnsmasq was built with Bootlin's
  `mips32--musl--stable` toolchain, which is hard-float. It sat at 100 % CPU forever on
  `--version`. Reading `/proc/PID/stat` field 30 (the user-space PC) and running `addr2line`
  on a debug build pointed at `sdc1 $f22` in `main()`'s prologue. OpenWrt's ar71xx kernel
  assumes soft-float userland and has no FPU emulator, so the trap just re-executes the
  instruction. dropbear from the same toolchain passed `-V`, but contained 375 FPU
  instructions, waiting on some other code path.
- **Make sure the FPU guard can fail.** An early version called `mips-linux-gnu-objdump`,
  which didn't exist; its error went to `/dev/null`, so it counted 0 FPU instructions.
  binutils-multiarch's plain `objdump` disassembles MIPS. The guard now also requires
  thousands of disassembled lines.
- **The vendor toolchain can't build dnsmasq ≥ 2.80.** It has no IPv6, and dnsmasq can no
  longer compile IPv6 out. That is why dnsmasq and dropbear are static musl.
- **Dead mirrors.** `mpc-1.0.1`, `binutils-2.22`, `gcc-linaro-4.8-2014.01`, `uClibc-0.9.33.2`
  and `linux-3.10.32` are no longer on OpenWrt's mirrors. `fetch-sources.sh` takes them from
  ftp.gnu.org, launchpad, uclibc.org and kernel.org. The vendor Makefiles pin their MD5s,
  which these copies matched. gdb-linaro is gone too, so `build-toolchain.sh` disables gdb.
- **Memory.** gcc at `-j4` under amd64 emulation in a 6 GB VM got the container killed
  (exit 137). `-j2` finished.
- **OpenSSL `make depend`** runs `$(MAKEDEPPROG)`, which defaults to the *host* gcc and then
  chokes on MIPS flags. Pass `MAKEDEPPROG=${CROSS}gcc`.
- **Don't apply all of Debian's patches.** `soname.patch`, `version-script.patch` and the
  target patches change the ABI. Only the CVE patches from `CVE-2020-1968.patch` onward are
  applied (23).
- **Don't diff symbol lists with `comm` on macOS.** It compares in locale order while the
  lists are byte-sorted. That reported 231 required symbols instead of 615, and 44
  "missing" exports instead of 25. `tools/check-symbols.py` compares sets.

## What the 25 dropped OpenSSL exports are

The 1.0.2u build exports 4618 symbols, and 25 that 1.0.1f had are gone. None of them is
imported by anything on the device:
- 22 internal DTLS/SSL3 helpers (`dtls1_send_*`, `ssl3_check_*`, …)
- `ENGINE_load_rsax` (x86-only)
- `BIO_f_zlib` and the `cms_CompressedData_*` helpers (built without `zlib-dynamic`)
