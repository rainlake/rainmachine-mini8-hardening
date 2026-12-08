# Sourced by the host/ scripts. Usage: host/<script>.sh <device-ip-or-name>
#
# The stock dropbear (2013.59) only speaks diffie-hellman-group1-sha1 and ssh-rsa,
# which current OpenSSH refuses by default; these options re-enable them for this
# device only. They are harmless after the upgrade (the new dropbear negotiates
# sntrup761x25519 / rsa-sha2-256). Override with SSH_OPTS=... if you use an alias.
: "${SSH_OPTS:=-o KexAlgorithms=+diffie-hellman-group1-sha1 -o HostKeyAlgorithms=+ssh-rsa -o PubkeyAcceptedAlgorithms=+ssh-rsa}"
DEV=${1:?usage: $0 <device-ip-or-name>}
REPO=$(cd "$(dirname "$0")/.." && pwd)
rm_ssh() { ssh $SSH_OPTS -o ConnectTimeout=10 "root@$DEV" "$@"; }
# no scp/sftp on the stock image: copy with cat
rm_put() { rm_ssh "cat > '$2'" < "$1"; }
