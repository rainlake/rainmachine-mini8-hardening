#!/bin/sh
# Rebuild everything in binaries/ from source, with docker (Docker Desktop,
# Rancher Desktop, or plain docker on Linux). Output goes to ./out; compare it
# with binaries/SHA256SUMS or use it instead.
#
#   scripts/fetch-sources.sh && scripts/build-all.sh
set -eu
cd "$(dirname "$0")/.."
ROOT=$(pwd)
mkdir -p out

echo "== verify upstream GPG signatures (dnsmasq, dropbear, Debian .dsc)"
docker run --rm -v "$ROOT/dl:/dl:ro" debian:bookworm-slim bash -c '
set -e
apt-get update -qq >/dev/null && apt-get install -y -qq gnupg dirmngr ca-certificates debian-keyring >/dev/null 2>&1
export GNUPGHOME=$(mktemp -d); cd /dl
gpg -q --keyserver hkps://keyserver.ubuntu.com --recv-keys D6EACBD6EE46B834248D111215CDDA6AE19135A2 F7347EF2EE2E07A267628CA944931494F29C6773
gpg --verify dnsmasq-2.93.tar.xz.asc dnsmasq-2.93.tar.xz 2>&1 | grep -q "Good signature" && echo "dnsmasq: good signature (Simon Kelley)"
gpg --verify dropbear-2026.94.tar.bz2.asc dropbear-2026.94.tar.bz2 2>&1 | grep -q "Good signature" && echo "dropbear: good signature (Matt Johnston)"
gpg --verify --keyring /usr/share/keyrings/debian-keyring.gpg "openssl1.0_1.0.2u-1~deb9u7.dsc" 2>&1 | grep -q "Good signature" && echo "debian dsc: good signature (Debian keyring)"'

echo "== static soft-float dnsmasq + dropbear (native arch, Zig)"
docker run --rm -v "$ROOT/dl:/dl:ro" -v "$ROOT/scripts:/scripts:ro" -v "$ROOT/out:/out" \
  -v rm-hardening-zig:/w debian:bookworm-slim bash /scripts/build-static.sh

echo "== vendor uClibc toolchain (amd64; hours under emulation)"
docker run --rm --platform linux/amd64 -v rm-hardening-build:/work -v "$ROOT/dl:/dl:ro" \
  -v "$ROOT/scripts:/scripts:ro" ubuntu:14.04 bash /scripts/build-toolchain.sh

echo "== OpenSSL 1.0.2u + Debian CVE patches"
docker run --rm --platform linux/amd64 -v rm-hardening-build:/work -v "$ROOT/dl:/dl:ro" \
  -v "$ROOT/scripts:/scripts:ro" -v "$ROOT/out:/out" ubuntu:14.04 bash /scripts/build-openssl.sh

echo "== checks: FPU-free and ABI-complete"
docker run --rm -v "$ROOT/out:/o:ro" debian:bookworm-slim bash -c '
apt-get update -qq >/dev/null; apt-get install -y -qq binutils-multiarch >/dev/null 2>&1
for f in /o/libcrypto.so.1.0.0 /o/libssl.so.1.0.0; do
  objdump -d $f > /tmp/d; t=$(grep -cE "^\s+[0-9a-f]+:" /tmp/d)
  n=$(grep -cE "\s(lwc1|swc1|ldc1|sdc1|mtc1|mfc1|ctc1|cfc1|add\.[sd]|sub\.[sd]|mul\.[sd]|div\.[sd]|cvt\.|c\.[a-z]+\.[sd]|bc1[tf]|mov\.[sd]|mthc1|mfhc1)\s" /tmp/d || true)
  echo "$(basename $f): $t instructions, $n FPU"; [ "$t" -gt 1000 ] && [ "$n" = 0 ]
done'
python3 -I tools/check-symbols.py out/libssl.so.1.0.0 out/libcrypto.so.1.0.0
(cd out && shasum -a 256 dnsmasq dropbearmulti libcrypto.so.1.0.0 libssl.so.1.0.0 2>/dev/null || sha256sum dnsmasq dropbearmulti libcrypto.so.1.0.0 libssl.so.1.0.0)
echo "BUILD_ALL_OK"
