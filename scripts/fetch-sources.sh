#!/bin/sh
# Download every source the builds need into ./dl and verify each one.
# A file whose checksum does not match is deleted, never used.
#
#   scripts/fetch-sources.sh            # from the repo root
#
# dnsmasq and dropbear are also GPG-signed upstream; scripts/build-all.sh
# verifies those signatures in a container (this Mac/Linux host may lack gpg).
set -eu
cd "$(dirname "$0")/.."
mkdir -p dl
cd dl

sha256() { if command -v sha256sum >/dev/null; then sha256sum "$1" | cut -d' ' -f1; else shasum -a 256 "$1" | cut -d' ' -f1; fi; }

get() { # file sha256 url...
  f=$1 want=$2; shift 2
  if [ -f "$f" ] && [ "$(sha256 "$f")" = "$want" ]; then echo "ok    $f"; return 0; fi
  for u in "$@"; do
    if curl -sfL --max-time 900 -o "$f.part" "$u" && [ "$(sha256 "$f.part")" = "$want" ]; then
      mv "$f.part" "$f"; echo "got   $f"; return 0
    fi
    echo "miss  $u" >&2
  done
  rm -f "$f.part"; echo "FAILED $f" >&2; return 1
}

# ---- what gets installed on the device
get dnsmasq-2.93.tar.xz 0c00d4e5c97c8306e5fb932b348b34269c9c29a0e7df0e8e82958b407092bc19 \
  https://thekelleys.org.uk/dnsmasq/dnsmasq-2.93.tar.xz
curl -sfLO https://thekelleys.org.uk/dnsmasq/dnsmasq-2.93.tar.xz.asc
get dropbear-2026.94.tar.bz2 e098034a843699200c8c977a991fff73159735bf795d5f72ef672c41a6b1ae81 \
  https://matt.ucc.asn.au/dropbear/releases/dropbear-2026.94.tar.bz2
curl -sfLO https://matt.ucc.asn.au/dropbear/releases/dropbear-2026.94.tar.bz2.asc
# OpenSSL 1.0.2u (sha256 matches openssl.org's published value) + Debian stretch-security patches
get openssl1.0_1.0.2u.orig.tar.gz ecd0c6ffb493dd06707d38b14bb4d8c2288bb7033735606569d8f90f89669d16 \
  http://archive.debian.org/debian/pool/main/o/openssl1.0/openssl1.0_1.0.2u.orig.tar.gz \
  https://www.openssl.org/source/old/1.0.2/openssl-1.0.2u.tar.gz
get 'openssl1.0_1.0.2u-1~deb9u7.debian.tar.xz' 5ae9f8274909202f77894d7909df4b76b5f5fd20edf5cb098725688f5e8eddb7 \
  'http://archive.debian.org/debian-security/pool/updates/main/o/openssl1.0/openssl1.0_1.0.2u-1~deb9u7.debian.tar.xz'
get 'openssl1.0_1.0.2u-1~deb9u7.dsc' ae5c98694b9e3124447c50db1527bb8c5ba8d8ed8850308f099c1def9c7d32c8 \
  'http://archive.debian.org/debian-security/pool/updates/main/o/openssl1.0/openssl1.0_1.0.2u-1~deb9u7.dsc'

# ---- Zig (cross compiler for the static soft-float dnsmasq/dropbear); pick your host
get zig-aarch64-linux-0.17.1.tar.xz a1546d5646eb184437918d6635ca6b762a0e889eac09cef720ee7a1ed3fe7795 \
  https://ziglang.org/download/0.17.1/zig-aarch64-linux-0.17.1.tar.xz || true
get zig-x86_64-linux-0.17.1.tar.xz 3581863e3cbcfd0fce0efc682ce7e9e93da96668a977791d356a26d2a7e9b17a \
  https://ziglang.org/download/0.17.1/zig-x86_64-linux-0.17.1.tar.xz || true

# ---- vendor toolchain sources that OpenWrt's mirrors no longer serve (the vendor
# Makefiles pin their MD5s; these SHA-256s are of copies that matched those MD5s)
mkdir -p toolchain && cd toolchain
get mpc-1.0.1.tar.gz ed5a815cfea525dc778df0cb37468b9c1b554aaf30d9328b1431ca705b7400ff \
  https://ftp.gnu.org/gnu/mpc/mpc-1.0.1.tar.gz
get binutils-2.22.tar.bz2 6c7af8ed1c8cf9b4b9d6e6fe09a3e1d3d479fe63984ba8b9b26bf356b6313ca9 \
  https://ftp.gnu.org/gnu/binutils/binutils-2.22.tar.bz2
get gcc-linaro-4.8-2014.01.tar.xz 8e997ff0ec835bfd8d23bf5cee77d7fd6080f2de7029fc0a2128c19c8ebd8460 \
  https://launchpad.net/gcc-linaro/4.8/4.8-2014.01/+download/gcc-linaro-4.8-2014.01.tar.xz
get uClibc-0.9.33.2.tar.bz2 988d2c777e0605fe253d12157f71ec68f25d1bb8428725d2b7460bf9977e1662 \
  https://www.uclibc.org/downloads/uClibc-0.9.33.2.tar.bz2
get linux-3.10.32.tar.xz 8ac6a70e82fe969ece841f68679c0567aea7e43d423663b81aaa9d3afc92965b \
  https://cdn.kernel.org/pub/linux/kernel/v3.x/linux-3.10.32.tar.xz
echo "all sources present and verified"
