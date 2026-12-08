#!/bin/sh
# Back up the whole device BEFORE changing anything: every flash partition plus a
# tar of the live filesystem. Read-only on the device.
#
#   host/backup.sh <device> [outdir]      (default ~/backups/rainmachine/<date>)
#
# THE OUTPUT IS SECRET: it holds your wifi passphrase, the dropbear host private
# keys, password hashes and the app's database. It is written mode 600 into a
# mode 700 directory. Never commit it, never share it, never paste it anywhere.
# mtd4 "art" holds the radio calibration data - it cannot be recreated if lost.
set -eu
. "$(dirname "$0")/common.sh"
OUT=${2:-$HOME/backups/rainmachine/$(date +%F)}
umask 077; mkdir -p "$OUT"; chmod 700 "$OUT"
rm_ssh 'cat /proc/mtd' | tee "$OUT/proc-mtd.txt"
for n in 0 1 2 4; do          # mtd3 "firmware" is just kernel+rootfs again
  rm_ssh "cat /dev/mtd$n" > "$OUT/mtd$n.bin"
done
# busybox tar has no --exclude: pass an explicit list of top-level directories
rm_ssh 'cd / && tar cf - $(ls / | grep -vE "^(proc|sys|dev|tmp|var|overlay|rom)$") 2>/dev/null' > "$OUT/rootfs-live.tar"
chmod 600 "$OUT"/*
ls -l "$OUT"
echo "Backed up to $OUT  (mtd sizes must match /proc/mtd above)"
