#!/bin/bash
# Builds STATIC, SOFT-FLOAT musl dnsmasq and dropbear for the RainMachine Mini-8
# (Atheros AR9331, MIPS 24Kc, big-endian, NO FPU).
#
# Runs inside a debian:bookworm-slim container (see scripts/build-all.sh):
#   /dl   verified sources from scripts/fetch-sources.sh (read-only)
#   /out  output directory
#   /w    scratch (a docker volume, so Zig's cache survives)
#
# Why soft-float: the stock 3.10 kernel has no FPU emulator. A binary containing
# even one FPU instruction does not crash - it traps and re-executes that
# instruction forever at 100% CPU. The guard at the end refuses any FPU code.
set -euo pipefail
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq && apt-get install -y -qq make xz-utils bzip2 file binutils-multiarch >/dev/null
mkdir -p /w /out && cd /w

case "$(uname -m)" in
  aarch64) Z=zig-aarch64-linux-0.17.1 ;;
  x86_64)  Z=zig-x86_64-linux-0.17.1 ;;
  *) echo "unsupported build host $(uname -m)"; exit 1 ;;
esac
[ -d $Z ] || tar xJf /dl/$Z.tar.xz
export PATH=/w/$Z:$PATH
export ZIG_GLOBAL_CACHE_DIR=/w/zcache ZIG_LOCAL_CACHE_DIR=/w/zcache
TGT="-target mips-linux-musleabi -mcpu=mips32r2+soft_float"
printf '#!/bin/sh\nexec zig cc %s "$@"\n' "$TGT" > /w/zcc
printf '#!/bin/sh\nexec zig ar "$@"\n' > /w/zar
printf '#!/bin/sh\nexec zig ranlib "$@"\n' > /w/zranlib
chmod +x /w/zcc /w/zar /w/zranlib
OPT="-Os -ffunction-sections -fdata-sections"
LDF="-static -Wl,--gc-sections -s"

# ---- dnsmasq: DHCP + TFTP like the stock 2.66 build. IPv6 can no longer be
# compiled out (which is also why the vendor uClibc toolchain, built without
# IPv6, cannot build it). NO_ID: do not answer version.bind.
rm -rf dnsmasq-2.93 && tar xJf /dl/dnsmasq-2.93.tar.xz && cd dnsmasq-2.93
make -s CC=/w/zcc CFLAGS="$OPT" LDFLAGS="$LDF" \
  COPTS="-DNO_DHCP6 -DNO_AUTH -DNO_IPSET -DNO_NFTSET -DNO_LOOP -DNO_INOTIFY -DNO_DUMPFILE -DNO_ID" >/dev/null
cp src/dnsmasq /out/dnsmasq && cd ..

# ---- dropbear: multi-call (dropbear, dbclient, dropbearkey, scp), as stock.
rm -rf dropbear-2026.94 && tar xjf /dl/dropbear-2026.94.tar.bz2 && cd dropbear-2026.94
# OpenWrt keeps root's keys in /etc/dropbear/authorized_keys; upstream reads
# ~/.ssh. The stock init script passes no -D, so change the compiled default.
sed -i 's|svr_opts.authorized_keys_dir = "~/.ssh";|svr_opts.authorized_keys_dir = "/etc/dropbear";|' src/svr-runopts.c
grep -q 'authorized_keys_dir = "/etc/dropbear"' src/svr-runopts.c
cat > localoptions.h <<'EOF'
#define DSS_PRIV_FILENAME "/etc/dropbear/dropbear_dss_host_key"
#define RSA_PRIV_FILENAME "/etc/dropbear/dropbear_rsa_host_key"
#define ECDSA_PRIV_FILENAME "/etc/dropbear/dropbear_ecdsa_host_key"
#define ED25519_PRIV_FILENAME "/etc/dropbear/dropbear_ed25519_host_key"
#define DROPBEAR_X11FWD 0
#define DROPBEAR_SVR_AGENTFWD 0
#define DROPBEAR_CLI_AGENTFWD 0
#define DROPBEAR_DSS 0
#define DROPBEAR_DH_GROUP1 0
#define DROPBEAR_DH_GROUP14_SHA1 0
#define DO_MOTD 0
#define DEFAULT_PATH "/usr/sbin:/usr/bin:/sbin:/bin"
EOF
./configure -q --host=mips-linux-musl --disable-zlib --enable-static \
  --disable-lastlog --disable-utmp --disable-utmpx --disable-wtmp --disable-wtmpx \
  --disable-pututline --disable-pututxline \
  CC=/w/zcc AR=/w/zar RANLIB=/w/zranlib CFLAGS="$OPT" LDFLAGS="$LDF"
make -s PROGRAMS="dropbear dbclient dropbearkey scp" MULTI=1 STATIC=1 -j4 >/dev/null
cp dropbearmulti /out/dropbearmulti && cd ..

# ---- guard: zero FPU instructions, and prove the disassembly actually ran
cd /out
for f in dnsmasq dropbearmulti; do
  objdump -d $f > /tmp/$f.dis
  t=$(grep -cE '^\s+[0-9a-f]+:' /tmp/$f.dis)
  [ "$t" -gt 1000 ] || { echo "disassembly of $f failed ($t lines)"; exit 1; }
  n=$(grep -cE '\s(lwc1|swc1|ldc1|sdc1|mtc1|mfc1|ctc1|cfc1|add\.[sd]|sub\.[sd]|mul\.[sd]|div\.[sd]|cvt\.|c\.[a-z]+\.[sd]|bc1[tf]|mov\.[sd]|mthc1|mfhc1)\s' /tmp/$f.dis || true)
  echo "$f: $t instructions, $n FPU"
  [ "$n" = 0 ] || { echo "FPU CODE PRESENT in $f - refusing"; exit 1; }
done
file dnsmasq dropbearmulti
echo STATIC_OK
