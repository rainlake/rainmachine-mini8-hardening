#!/bin/bash
# Builds the vendor's own OpenWrt toolchain (gcc 4.8-linaro, uClibc 0.9.33.2,
# ar71xx / mips_34kc, soft-float) from sprinkler/rainmachine-openwrt-os.
# Only needed for OpenSSL, which must be a uClibc shared library because the
# device's existing binaries link against it.
#
# Runs inside ubuntu:14.04, linux/amd64 (see scripts/build-all.sh):
#   /work  docker volume (persists across runs, so a restart resumes)
#   /dl    verified sources from scripts/fetch-sources.sh (read-only)
# Under amd64 emulation on an Apple-silicon Mac this takes hours; keep -j2 if the
# VM has ~6 GB, since gcc at -j4 can get the container killed.
set -euxo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq
apt-get install -y -qq build-essential subversion git-core libncurses5-dev zlib1g-dev \
  gawk flex quilt libssl-dev xsltproc libxml-parser-perl mercurial bzr ecj cvs unzip \
  wget python file ca-certificates rsync bc xz-utils >/dev/null
useradd -m b 2>/dev/null || true
cd /work
[ -d os ] || { git clone -q https://github.com/sprinkler/rainmachine-openwrt-os.git os; \
               git -C os checkout -q 4801c7812b51866efd20614c9642952153dc6928; }
mkdir -p os/dl
# Sources OpenWrt's mirrors no longer serve (verified by fetch-sources.sh)
cp -n /dl/toolchain/* os/dl/ 2>/dev/null || true
chown -R b /work
su b -c '
set -eux
cd /work/os
make defconfig >/dev/null
# gdb-linaro is also gone from its mirror and is not needed
sed -i "s/^CONFIG_GDB=y/# CONFIG_GDB is not set/" .config
make -j2 tools/install toolchain/install V=s >> /work/toolchain.log 2>&1
echo TOOLCHAIN_OK
'
