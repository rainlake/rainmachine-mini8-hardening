#!/bin/bash
# OpenSSL 1.0.2u + Debian stretch-security (1.0.2u-1~deb9u7) CVE patches, built
# with the vendor uClibc toolchain, keeping the libssl/libcrypto.so.1.0.0 ABI.
#
# Runs inside ubuntu:14.04 linux/amd64 after build-toolchain.sh:
#   /work  the toolchain volume      /dl  verified sources      /out  output
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq >/dev/null && apt-get install -y -qq build-essential xz-utils perl >/dev/null
TC=/work/os/staging_dir/toolchain-mips_34kc_gcc-4.8-linaro_uClibc-0.9.33.2
export PATH=$TC/bin:$PATH STAGING_DIR=/work/os/staging_dir
CROSS=mips-openwrt-linux-uclibc-
command -v ${CROSS}gcc

rm -rf /work/openssl && mkdir -p /work/openssl && cd /work/openssl
tar xzf /dl/openssl1.0_1.0.2u.orig.tar.gz
tar xJf '/dl/openssl1.0_1.0.2u-1~deb9u7.debian.tar.xz'
cd openssl-1.0.2u

# Only the security patches: Debian's series from CVE-2020-1968 onward (23).
# The packaging patches before it (soname.patch, version-script.patch, targets)
# are skipped on purpose: they would change the ABI the device's binaries expect.
sed -n '/^CVE-2020-1968.patch$/,$p' ../debian/patches/series | grep -v '^\s*$' | grep -v '^#' > ../security-series
echo "applying $(wc -l < ../security-series) patches"
while read -r p; do patch -p1 --forward --no-backup-if-mismatch -s < "../debian/patches/$p" || { echo "PATCH FAILED: $p"; exit 1; }; done < ../security-series

# Same options as the vendor build, plus enable-ssl2: Python's _ssl and pyOpenSSL
# on the device import SSLv2_method/SSLv2_client_method, and 1.0.2g+ removes those
# symbols by default - the app would fail to load. SSLv2 itself stays disabled in
# negotiation by default since 1.0.2g. (zlib-dynamic dropped: nothing imports it.)
CC=${CROSS}gcc ./Configure linux-mips32 --prefix=/usr --openssldir=/etc/ssl \
  shared enable-ssl2 no-err no-hw no-sse2 no-engines no-ec2m \
  no-idea no-md2 no-mdc2 no-rc5 no-sha0 no-smime no-aes192 no-camellia no-ans1 no-krb5 \
  -Os -march=24kc -mtune=24kc -fno-caller-saves -fhonour-copts
# MAKEDEPPROG must be the cross gcc, or `make depend` runs the host gcc and fails
make CC=${CROSS}gcc MAKEDEPPROG=${CROSS}gcc AR="${CROSS}ar r" RANLIB=${CROSS}ranlib depend >/dev/null
make CC=${CROSS}gcc AR="${CROSS}ar r" RANLIB=${CROSS}ranlib -j4 build_libs > /work/openssl/build.log 2>&1 || { tail -40 /work/openssl/build.log; exit 1; }
mkdir -p /out
cp libcrypto.so.1.0.0 libssl.so.1.0.0 /out/
${CROSS}strip --strip-unneeded /out/libcrypto.so.1.0.0 /out/libssl.so.1.0.0
ls -l /out/lib*.so.1.0.0
echo OPENSSL_OK
