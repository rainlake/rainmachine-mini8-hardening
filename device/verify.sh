#!/bin/sh
# Post-install / post-reboot checks.    ssh root@<device> sh -s < device/verify.sh
echo "uptime: $(cut -d' ' -f1 /proc/uptime)s"
strings /usr/lib/libcrypto.so.1.0.0 | grep -m1 '^OpenSSL 1'
python -c "import ssl; print 'python ssl:', ssl.OPENSSL_VERSION"
/usr/sbin/dnsmasq --version | head -1
/usr/sbin/dropbear -V 2>&1 | head -1
echo "PasswordAuth=$(uci get dropbear.@dropbear[0].PasswordAuth)"
for n in lighttpd python sprinklerDaemonLinux dnsmasq dropbear; do echo "$n: $(pidof $n)"; done
for p in $(pidof lighttpd python sprinklerDaemonLinux); do echo "$p maps $(grep -m1 libcrypto /proc/$p/maps | awk '{print $6}')"; done
netstat -lntu
df / | tail -1
logread | grep -iE 'segfault|illegal|error' | grep -viE 'wpa|deauth' | tail -5
echo "expect: OpenSSL 1.0.2u (twice), Dnsmasq 2.93, Dropbear v2026.94, PasswordAuth=off, all five running."
echo "The app takes ~90 s after boot before 127.0.0.1:18080 listens."
