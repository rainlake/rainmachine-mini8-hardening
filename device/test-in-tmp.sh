#!/bin/sh
# Try the staged binaries from /tmp (RAM) against the live system WITHOUT
# installing anything. Every run is under a kill timer: an FPU instruction would
# spin forever instead of crashing.     ssh root@<device> sh -s < device/test-in-tmp.sh
D=/tmp/rmh
run() { ( "$@" > /tmp/rmh.out 2>&1; echo "rc=$?" >> /tmp/rmh.out ) & p=$!; i=0
  while kill -0 $p 2>/dev/null && [ $i -lt 20 ]; do sleep 1; i=$((i+1)); done
  if kill -0 $p 2>/dev/null; then kill -9 $p; echo "HUNG (killed): $*"; return 1; fi
  echo "== $*"; tail -3 /tmp/rmh.out; }
run sh -c "$D/dnsmasq --version | head -1"
run $D/dnsmasq --test -C /var/etc/dnsmasq.conf
run $D/dropbearmulti dropbear -V
export LD_LIBRARY_PATH=$D LD_BIND_NOW=1
run python -c "import ssl, OpenSSL, OpenSSL.SSL, OpenSSL.crypto, OpenSSL.rand; print 'python ssl:', ssl.OPENSSL_VERSION"
run python -c "import urllib2; print urllib2.urlopen('https://127.0.0.1:8080/api/4/apiVer', timeout=10).read()"
run /usr/sbin/lighttpd -t -f /etc/lighttpd/lighttpd.conf
LD_TRACE_LOADED_OBJECTS=1 /rainmachine-cloud/sprinklerDaemonLinux 2>&1 | grep -E 'ssl|crypto|not found'
LD_TRACE_LOADED_OBJECTS=1 /usr/sbin/lighttpd 2>&1 | grep -E 'ssl|crypto|not found'
rm -f /tmp/rmh.out
echo "expect: 2.93 / 'syntax check OK' / Dropbear v2026.94 / OpenSSL 1.0.2u / apiVer JSON / Syntax OK / libs resolved to /tmp/rmh"
