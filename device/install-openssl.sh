#!/bin/sh
# Replace libssl/libcrypto.so.1.0.0 with the 1.0.2u build from /tmp/rmh, then
# REBOOT. Make sure no zone or program is running first (the app is stopped).
#     ssh root@<device> sh -s < device/install-openssl.sh
#
# Traps handled here:
# - The stock init scripts do NOT stop the services: `lighttpd stop` relies on a
#   pid file that does not exist, and the app's stop is `killall -2 python`,
#   which takes seconds. So the processes are signalled directly, and nothing
#   is written until no process maps the libraries any more.
# - jffs2 does not free a deleted file while a process still maps it; with only
#   ~1.2 MB free, swapping under running services can fill the flash.
# - If anything fails before the reboot, the old libraries are restored from a
#   RAM copy and only the services that are not running are started (starting a
#   still-running app launches a second instance).
set -u
log() { echo "$(date +%T) $*"; }
restart_missing() { pidof lighttpd >/dev/null || /etc/init.d/lighttpd start
                    pidof python >/dev/null || /etc/init.d/rainmachine-app start
                    pidof sprinklerDaemonLinux >/dev/null || /etc/init.d/rainmachine-cloud-client start; }
holders() { grep -l "/usr/lib/lib\(ssl\|crypto\).so.1.0.0" /proc/[0-9]*/maps 2>/dev/null | while read m; do
              d=${m%/maps}; echo "${d#/proc/}:$(cat $d/comm 2>/dev/null)"; done; }
C=793bcc28ed7f2a1f635b0818f8447676; S=c59901f865a35cdde7ce8f193bffecdd
[ "$(md5sum /tmp/rmh/libcrypto.so.1.0.0 | cut -c1-32)" = $C ] && [ "$(md5sum /tmp/rmh/libssl.so.1.0.0 | cut -c1-32)" = $S ] \
  || { log "staged libraries missing or wrong MD5 - run host/push.sh"; exit 1; }
mkdir -p /tmp/oldssl && cp /usr/lib/libcrypto.so.1.0.0 /usr/lib/libssl.so.1.0.0 /tmp/oldssl/ || { log "cannot stage old libs"; exit 1; }
log "holders before: $(holders | tr '\n' ' ')"
killall sprinklerDaemonLinux 2>/dev/null; killall -2 python 2>/dev/null; kill $(pidof lighttpd) 2>/dev/null
i=0; while [ $i -lt 40 ] && [ -n "$(holders)" ]; do sleep 1; i=$((i+1)); done
if [ -n "$(holders)" ]; then log "still mapped after ${i}s: $(holders | tr '\n' ' ') - SIGKILL"
  for h in $(holders); do kill -9 ${h%%:*} 2>/dev/null; done; sleep 2; fi
h=$(holders); if [ -n "$h" ]; then log "ABORT: still mapped by: $h"; restart_missing; exit 1; fi
log "no process maps the libraries (${i}s); flash free: $(df / | tail -1 | awk '{print $4}')K"
rm -f /usr/lib/libcrypto.so.1.0.0 /usr/lib/libssl.so.1.0.0
# the .old copies left by the dnsmasq/dropbear steps are freed here too (keep your backup!)
rm -f /usr/sbin/dnsmasq.old /usr/sbin/dropbear.old
sync
if cp /tmp/rmh/libcrypto.so.1.0.0 /usr/lib/ && cp /tmp/rmh/libssl.so.1.0.0 /usr/lib/ \
   && chmod 644 /usr/lib/libcrypto.so.1.0.0 /usr/lib/libssl.so.1.0.0 && sync \
   && [ "$(md5sum /usr/lib/libcrypto.so.1.0.0 | cut -c1-32)" = $C ] && [ "$(md5sum /usr/lib/libssl.so.1.0.0 | cut -c1-32)" = $S ]; then
  log "new libraries on flash, MD5 verified; flash free: $(df / | tail -1 | awk '{print $4}')K"
else
  log "COPY FAILED - restoring the old libraries"; cp /tmp/oldssl/* /usr/lib/ && sync; restart_missing; exit 1
fi
log "rebooting (ssh back in ~30 s, the app in ~90 s); then run device/verify.sh"
sleep 1; reboot
