# Installing, step by step

The order is chosen so that each step keeps a way back:

1. back up
2. stage in RAM and test
3. dnsmasq, which reverts itself
4. dropbear, behind a dead-man switch
5. OpenSSL, which needs a reboot
6. verify

`DEVICE` is the device's IP address or hostname.

## 0. ssh access

The stock dropbear 2013.59 only offers `diffie-hellman-group1-sha1` and `ssh-rsa`. With
current OpenSSH:

```sh
SSH_LEGACY="-o KexAlgorithms=+diffie-hellman-group1-sha1 -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa"
ssh $SSH_LEGACY root@DEVICE
```

The `host/` scripts add these options themselves (`host/common.sh`). You need root's
password once, to install your key. Use an **RSA** key, because 2013.59 doesn't know Ed25519:

```sh
ssh $SSH_LEGACY root@DEVICE \
  "cat >> /etc/dropbear/authorized_keys; chmod 600 /etc/dropbear/authorized_keys" < ~/.ssh/id_rsa.pub
ssh $SSH_LEGACY -o BatchMode=yes root@DEVICE true && echo key works
```

If you go through a jump host, pipe through it: `ssh jump 'ssh root@DEVICE "…"' < key.pub`.
Run that from a real terminal, not a wrapper without a tty, or the password prompt can't
appear.

## 1. Back up (mandatory)

```sh
host/backup.sh DEVICE            # → ~/backups/rainmachine/<date>/, mode 600
```

This copies `mtd0` (u-boot), `mtd1` (kernel), `mtd2` (rootfs), `mtd4` (**art**, the radio
calibration) and a tar of the live filesystem.

**The backup contains secrets:** the wifi passphrase, the ssh host private keys, password
hashes and the app's database. Keep it private, and never commit it. It is also the only way
to roll back a library, because the device has no room to keep old copies of everything.

## 2. Stage and test from RAM

```sh
host/push.sh DEVICE                                 # → /tmp/rmh on the device, MD5-checked
ssh root@DEVICE sh -s < device/preflight.sh         # read-only
ssh root@DEVICE sh -s < device/test-in-tmp.sh       # runs everything from /tmp, under kill timers
```

`test-in-tmp.sh` checks five things:
- dnsmasq 2.93 against your live config (`--test`)
- `dropbear -V`
- Python `ssl` and pyOpenSSL with the new OpenSSL, with `LD_BIND_NOW=1` so a missing symbol fails now, not later
- an HTTPS fetch of the local API
- lighttpd's config test, plus library resolution for lighttpd and the cloud client

Nothing is written to flash. **If anything here hangs or fails, stop.** `/tmp` is RAM and
is emptied by a reboot.

## 3. dnsmasq

```sh
ssh root@DEVICE sh -s < device/install-dnsmasq.sh
```

The script renames the old binary to `dnsmasq.old`, which is safe while it runs because the
process keeps its inode. Then it copies the new one in and restarts. If the new one isn't
serving 2.93 within 15 s, it puts the old one back. Check from another machine with
`dig @DEVICE example.com`. `version.bind` no longer answers: the build uses `NO_ID`.

## 4. dropbear, key-only, with a dead-man switch

```sh
ssh root@DEVICE sh -s < device/install-dropbear.sh
host/confirm-dropbear.sh DEVICE                     # within 90 s
```

The install script refuses to run if `/etc/dropbear/authorized_keys` is empty. Otherwise it
starts a **detached** script that does four things:
1. swaps the binary (keeping `dropbear.old`)
2. sets `uci dropbear.@dropbear[0].PasswordAuth=off` and `RootPasswordAuth=off`
3. restarts dropbear
4. waits 90 s for `/tmp/db-confirm`

If no confirmation arrives, it restores the old binary **and** password auth.

**The trap:** copying 600 KB to jffs2 takes several seconds. The first time this was done,
a confirmation sent 6 s after launch reached the *old* dropbear, and the script then deleted
that confirmation file. `host/confirm-dropbear.sh` therefore waits until the log says it is
waiting, checks that the ssh banner is `dropbear_2026.94`, and only then confirms.

Afterwards:
- `ssh -v` shows `sntrup761x25519-sha512`, `rsa-sha2-256` and `chacha20-poly1305`.
- `ssh -o PubkeyAuthentication=no root@DEVICE` gets `Permission denied (publickey)`.
- The host key is the same RSA key, so `known_hosts` needs no change, and the legacy options
  are no longer needed.

dropbear logs `Failed loading …/dropbear_{ecdsa,ed25519}_host_key` on every connection.
That is harmless, because only the RSA and DSS keys exist. `dropbearkey -t ed25519 -f
/etc/dropbear/dropbear_ed25519_host_key` silences it, and adds a new host key type your
clients may then prefer.

## 5. OpenSSL (stops the app, reboots)

Check first, in the RainMachine app or Home Assistant, that **no zone or program is running**
and none is due in the next few minutes. Then:

```sh
host/push.sh DEVICE            # only if /tmp/rmh is gone (e.g. after a reboot)
ssh root@DEVICE sh -s < device/install-openssl.sh
```

The script:
1. checks the staged MD5s
2. copies the old libraries to RAM
3. stops the cloud client, the app and lighttpd **by signalling the processes directly**
4. waits until no `/proc/*/maps` maps libssl or libcrypto, then SIGKILLs anything left
5. deletes the old libraries and the `.old` binaries from steps 3–4, and copies in the new libraries
6. checks their MD5s on flash, then reboots

If anything fails before the reboot, it restores the old libraries from RAM and starts
**only the services that aren't running**.

**Why it doesn't use the init scripts:**
- `/etc/init.d/lighttpd stop` uses `service_stop` with `SERVICE_USE_PID=1`, and there is no
  pid file, so it does nothing.
- `/etc/init.d/rainmachine-app stop` is `killall -2 python`, which takes several seconds.
- A first attempt that trusted them found both still running. Its fallback then `start`ed the
  app a second time.

**Flash space:** jffs2 compresses, so 2.25 MB of new libraries replacing 1.6 MB of old ones
left 1244 KB free (from 1268 KB). That only works because nothing holds the old files open:
jffs2 does not free a deleted file that is still mapped.

## 6. Verify

ssh is back in about 30 s. The app takes about 90 s before `127.0.0.1:18080` listens.

```sh
ssh root@DEVICE sh -s < device/verify.sh
curl -sk https://DEVICE:8080/api/4/apiVer
```

Expect:
- `OpenSSL 1.0.2u` from both the library and Python
- lighttpd, python and `sprinklerDaemonLinux` all mapping the new `libcrypto`
- dnsmasq 2.93, dropbear 2026.94 and `PasswordAuth=off`
- TLS 1.2 `ECDHE-RSA-AES256-GCM-SHA384` from the API

If you use Home Assistant's `rainmachine` integration, its entities should all become
available again.

## Rollback

| step | how |
|---|---|
| dnsmasq | `mv /usr/sbin/dnsmasq.old /usr/sbin/dnsmasq && /etc/init.d/dnsmasq restart`. After step 5 the `.old` is gone, so take the binary from your backup tar (`usr/sbin/dnsmasq`) |
| dropbear | the same with `dropbear.old` or the backup, then `uci set dropbear.@dropbear[0].PasswordAuth=on; uci set dropbear.@dropbear[0].RootPasswordAuth=on; uci commit dropbear; /etc/init.d/dropbear restart` |
| OpenSSL | stop the three services as `install-openssl.sh` does, copy `usr/lib/libcrypto.so.1.0.0` and `usr/lib/libssl.so.1.0.0` from the backup tar into `/usr/lib/`, `sync`, `reboot` |
| everything | as a last resort, write `mtd2.bin` back to the rootfs from the serial console or u-boot. This has not been tested here: know your u-boot before you need it |

ssh is static and doesn't use OpenSSL, so a broken OpenSSL leaves ssh working for the rollback.

## Optional hardening that is not part of this

- Firewall the device so that only your controller (e.g. Home Assistant) reaches 8080/443.
  On a shared VLAN, traffic between wifi neighbours never crosses your router's firewall, so
  that needs the device's own `iptables`, which the stock kernel supports.
- Turn cloud/remote access off in the app if you don't use it.
- Never use "add weather source" (CVE-2018-6012).
