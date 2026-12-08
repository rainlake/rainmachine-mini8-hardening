#!/bin/sh
# Copy the binaries to the device's /tmp (RAM - nothing is written to flash) and
# verify them there by MD5 (busybox on the device has md5sum but no sha256sum).
#
#   host/push.sh <device> [dir]     (default: binaries/; use out/ for your own build)
set -eu
. "$(dirname "$0")/common.sh"
SRC=${2:-$REPO/binaries}
rm_ssh 'mkdir -p /tmp/rmh'
for f in dnsmasq dropbearmulti libcrypto.so.1.0.0 libssl.so.1.0.0; do
  rm_put "$SRC/$f" "/tmp/rmh/$f"
done
remote=$(rm_ssh 'chmod 755 /tmp/rmh/dnsmasq /tmp/rmh/dropbearmulti; cd /tmp/rmh && md5sum dnsmasq dropbearmulti libcrypto.so.1.0.0 libssl.so.1.0.0' | awk '{print $1"  "$2}')
if [ "$remote" = "$(cat "$REPO/binaries/MD5SUMS")" ]; then
  echo "staged in /tmp/rmh; MD5 matches binaries/MD5SUMS"
else
  echo "staged in /tmp/rmh; MD5 differs from binaries/MD5SUMS (expected only for your own build):"
  echo "$remote"
  [ "$SRC" = "$REPO/binaries" ] && { echo "the shipped binaries did not arrive intact - stop"; exit 1; }
fi
echo "The install scripts check these MD5s again before writing anything to flash."
