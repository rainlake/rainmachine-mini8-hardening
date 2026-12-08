#!/bin/sh
# Confirm the dropbear swap started by device/install-dropbear.sh - or let it
# roll back by doing nothing for 90 s.
#
#   host/confirm-dropbear.sh <device>
#
# The trap this guards against: copying a 600 KB binary to jffs2 takes seconds.
# A confirmation sent too early lands on the OLD dropbear, and the swap script
# deletes the confirm file right before restarting. So: wait for the script to
# say it is waiting, then confirm only from a session whose banner is the NEW
# dropbear.
set -eu
. "$(dirname "$0")/common.sh"
i=0
until rm_ssh 'grep -q "waiting for confirm" /tmp/db-swap.log' 2>/dev/null; do
  i=$((i+1)); [ $i -gt 30 ] && { echo "swap script never reached the wait state"; exit 1; }
  sleep 2
done
v=$(ssh -v $SSH_OPTS -o BatchMode=yes "root@$DEV" true 2>&1 | sed -n 's/.*remote software version \(dropbear_[0-9.]*\).*/\1/p' | head -1)
echo "server banner: $v"
case "$v" in
  dropbear_2026.94)
    rm_ssh 'touch /tmp/db-confirm; sleep 2; cat /tmp/db-swap.log' ;;
  *)
    echo "NOT the new dropbear - not confirming; the device reverts on its own in <90 s"; exit 1 ;;
esac
