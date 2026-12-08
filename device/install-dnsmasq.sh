#!/bin/sh
# Install dnsmasq 2.93 from /tmp/rmh. Keeps the old binary as dnsmasq.old and
# reverts on its own if the new one is not serving within 15 s.
#     ssh root@<device> sh -s < device/install-dnsmasq.sh
set -u
WANT=6fe2be492b9efebce6e25fc4df021adc
[ "$(md5sum /tmp/rmh/dnsmasq | cut -c1-32)" = $WANT ] || { echo "staged dnsmasq missing or wrong MD5 - run host/push.sh"; exit 1; }
cd /usr/sbin
# rename, don't overwrite: the running process keeps its old inode
mv dnsmasq dnsmasq.old && cp /tmp/rmh/dnsmasq dnsmasq.new && chmod 755 dnsmasq.new && mv dnsmasq.new dnsmasq \
  || { echo "COPY FAILED"; [ -f dnsmasq ] || mv dnsmasq.old dnsmasq; exit 1; }
sync
/etc/init.d/dnsmasq restart
ok=0; i=0
while [ $i -lt 15 ]; do
  sleep 1; i=$((i+1))
  if pidof dnsmasq >/dev/null && netstat -lnu | grep -q ':53 ' && /usr/sbin/dnsmasq --version | grep -q 2.93 \
     && nslookup localhost 127.0.0.1 >/dev/null 2>&1; then ok=1; break; fi
done
if [ $ok = 1 ]; then
  echo "DNSMASQ_OK after ${i}s: $(/usr/sbin/dnsmasq --version | head -1)"
else
  echo "DNSMASQ_FAILED - reverting"; mv /usr/sbin/dnsmasq.old /usr/sbin/dnsmasq; /etc/init.d/dnsmasq restart; exit 1
fi
df / | tail -1
