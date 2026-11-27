#!/bin/sh
# Build a self-contained demo environment with fictional hosts so screenshots
# and recordings never leak a real mesh. Prints the exports needed by the shell.
#
#   eval "$(docs/make-demo.sh)"
#   sshmesh --profile database
#
set -eu

DIR=${1:-${TMPDIR:-/tmp}/sshmesh-demo}
rm -rf "$DIR"
mkdir -p "$DIR/state" "$DIR/config/profiles" "$DIR/ssh"

ssh-keygen -q -t ed25519 -f "$DIR/ssh/host_key" -N '' 2>/dev/null
ssh-keygen -q -t ed25519 -f "$DIR/ssh/client_key" -N '' 2>/dev/null
cp "$DIR/ssh/client_key.pub" "$DIR/ssh/authorized_keys"
chmod 600 "$DIR/ssh/authorized_keys"

PORT=22999
while (exec 3<>/dev/tcp/127.0.0.1/"$PORT") 2>/dev/null; do
  PORT=$((PORT - 1))
done

cat >"$DIR/ssh/sshd_config" <<EOF
Port $PORT
ListenAddress 127.0.0.1
HostKey $DIR/ssh/host_key
PidFile $DIR/ssh/sshd.pid
AuthorizedKeysFile $DIR/ssh/authorized_keys
StrictModes no
UsePAM no
PasswordAuthentication no
PubkeyAuthentication yes
AllowUsers $(id -un)
LogLevel ERROR
EOF

sshd_bin=/usr/sbin/sshd
[ -x "$sshd_bin" ] || sshd_bin=/usr/bin/sshd
"$sshd_bin" -f "$DIR/ssh/sshd_config" -E "$DIR/ssh/sshd.log"

cat >"$DIR/ssh/config" <<EOF
Host staging-bastion
  HostName 127.0.0.1
  Port $PORT
  User $(id -un)
  IdentityFile $DIR/ssh/client_key
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR

Host production-bastion
  HostName 127.0.0.1
  Port $PORT
  User $(id -un)
  IdentityFile $DIR/ssh/client_key
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
EOF

cat >"$DIR/config/profiles/database.conf" <<EOF
# Postgres and Redis, only reachable from the bastion
host    staging-bastion
reverse no
bind    127.0.0.1
map     5432:$PORT
map     6379:$PORT
EOF

cat >"$DIR/config/profiles/internal-web.conf" <<EOF
# Internal web services reached through the bastion
host    staging-bastion
map     8080:127.0.0.1:$PORT
map     8443:127.0.0.1:$PORT
EOF

cat >"$DIR/config/profiles/backend.conf" <<EOF
# Everything needed for the backend team in one command
host    production-bastion
reverse no
bind    127.0.0.1
map     15432:127.0.0.1:$PORT
map     16379:127.0.0.1:$PORT
map     18080:127.0.0.1:$PORT
EOF

printf 'export SSHMESH_STATE_DIR=%s\n' "$DIR/state"
printf 'export SSHMESH_CONFIG_DIR=%s\n' "$DIR/config"
printf 'export DEMO_SSH_CONFIG=%s\n' "$DIR/ssh/config"
printf 'export DEMO_DIR=%s\n' "$DIR"
