#!/bin/sh
# Read-only checks. Changes nothing.   ssh root@<device> sh -s < device/preflight.sh
echo "== identity"
grep -E 'DISTRIB_(DESCRIPTION|REVISION)' /etc/openwrt_release
uname -r
grep -m1 -E '^machine|^system type' /proc/cpuinfo
echo "== versions"
strings /usr/lib/libcrypto.so.1.0.0 2>/dev/null | grep -m1 '^OpenSSL 1'
/usr/sbin/dnsmasq --version 2>/dev/null | head -1
/usr/sbin/dropbear -V 2>&1 | head -1
echo "== flash (jffs2, no overlay - everything below is written in place)"
df / | tail -1
echo "== services that map libssl/libcrypto (these must be stopped for the OpenSSL swap)"
for p in $(pidof lighttpd python sprinklerDaemonLinux); do echo "$p $(cat /proc/$p/comm)"; done
echo "== listening"
netstat -lntu
echo "== dropbear config"
uci show dropbear
ls /etc/dropbear/
[ -s /etc/dropbear/authorized_keys ] && echo "authorized_keys: present ($(wc -l < /etc/dropbear/authorized_keys) keys)" \
  || echo "authorized_keys: MISSING - add your public key before the dropbear step, it makes ssh key-only"
echo "== staged files"
[ -d /tmp/rmh ] && (cd /tmp/rmh && md5sum *) || echo "nothing staged in /tmp/rmh (run host/push.sh)"
echo "== FPU (expected: none; this is why every binary here is soft-float)"
grep -iE 'fpu|FPU' /proc/cpuinfo || echo "no FPU line in /proc/cpuinfo"
