#!/bin/sh
# Install dropbear 2026.94 from /tmp/rmh and make ssh KEY-ONLY, behind a
# dead-man switch: a detached script swaps the binary, restarts dropbear and
# reverts everything (old binary + password auth back on) unless
# /tmp/db-confirm appears within 90 s. Confirm with host/confirm-dropbear.sh,
# which only confirms from a session that really runs the NEW dropbear.
#
#     ssh root@<device> sh -s < device/install-dropbear.sh
#     host/confirm-dropbear.sh <device>
#
# Before running: /etc/dropbear/authorized_keys must hold your public key, or
# you lock yourself out once the switch is confirmed (preflight.sh checks).
set -u
WANT=cd4628d5ba5bc944636c38b9eb260ea5
[ "$(md5sum /tmp/rmh/dropbearmulti | cut -c1-32)" = $WANT ] || { echo "staged dropbearmulti missing or wrong MD5 - run host/push.sh"; exit 1; }
[ -s /etc/dropbear/authorized_keys ] || { echo "no /etc/dropbear/authorized_keys - refusing (key-only would lock you out)"; exit 1; }
cat > /tmp/db-swap.sh <<'EOF'
#!/bin/sh
L=/tmp/db-swap.log; echo "start $(date)" > $L
cd /usr/sbin || exit 1
mv dropbear dropbear.old && cp /tmp/rmh/dropbearmulti dropbear.new && chmod 755 dropbear.new && mv dropbear.new dropbear \
  || { echo "COPY FAILED" >> $L; [ -f dropbear ] || mv dropbear.old dropbear; exit 1; }
sync
uci set dropbear.@dropbear[0].PasswordAuth=off
uci set dropbear.@dropbear[0].RootPasswordAuth=off
uci commit dropbear
rm -f /tmp/db-confirm
/etc/init.d/dropbear restart >> $L 2>&1
echo "restarted, waiting for confirm" >> $L
i=0
while [ $i -lt 90 ]; do
  [ -f /tmp/db-confirm ] && { echo "CONFIRMED after ${i}s" >> $L; exit 0; }
  sleep 1; i=$((i+1))
done
echo "NO CONFIRM - reverting" >> $L
mv /usr/sbin/dropbear.old /usr/sbin/dropbear
uci set dropbear.@dropbear[0].PasswordAuth=on
uci set dropbear.@dropbear[0].RootPasswordAuth=on
uci commit dropbear
/etc/init.d/dropbear restart >> $L 2>&1
echo "REVERTED $(date)" >> $L
EOF
chmod 755 /tmp/db-swap.sh
# detached, so it survives this ssh session ending (and dropbear restarting)
start-stop-daemon -S -b -x /tmp/db-swap.sh
sleep 1
cat /tmp/db-swap.log
echo "now run: host/confirm-dropbear.sh <device>   (within 90 s; doing nothing reverts)"
