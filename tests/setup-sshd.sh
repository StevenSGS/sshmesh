#!/usr/bin/env bash
# Provision a throwaway sshd on loopback so the test suite never touches a
# real machine. Bash is used because /dev/tcp gives a dependency-free port
# probe; the tool under test stays POSIX sh. Usage:
#
#   setup-sshd.sh DIR          start sshd, write DIR/port and DIR/ssh_config
#   setup-sshd.sh --stop DIR   stop it and remove the sandbox

set -eu

port_min=22200
port_max=22300

pick_port() {
  p=$port_min
  while [ "$p" -le "$port_max" ]; do
    if ! (exec 3<>/dev/tcp/127.0.0.1/"$p") 2>/dev/null; then
      printf '%s' "$p"
      return 0
    fi
    p=$((p + 1))
  done
  echo "setup-sshd: no free port in $port_min-$port_max" >&2
  return 1
}

make_keys() {
  dir=$1
  ssh-keygen -q -t ed25519 -f "$dir/host_ed25519" -N '' 2>/dev/null
  ssh-keygen -q -t ed25519 -f "$dir/client_ed25519" -N '' 2>/dev/null
  cp "$dir/client_ed25519.pub" "$dir/authorized_keys"
  chmod 600 "$dir/authorized_keys"
}

start() {
  dir=$1
  mkdir -p "$dir"
  make_keys "$dir"

  port=$(pick_port)
  user=$(id -un)
  printf '%s\n' "$port" >"$dir/port"

  cat >"$dir/sshd_config" <<EOF
Port $port
ListenAddress 127.0.0.1
HostKey $dir/host_ed25519
PidFile $dir/sshd.pid
AuthorizedKeysFile $dir/authorized_keys
StrictModes no
UsePAM no
PasswordAuthentication no
PubkeyAuthentication yes
AllowUsers $user
LogLevel ERROR
EOF

  sshd_bin=/usr/sbin/sshd
  [ -x "$sshd_bin" ] || sshd_bin=/usr/bin/sshd
  "$sshd_bin" -f "$dir/sshd_config" -E "$dir/sshd.log"

  cat >"$dir/ssh_config" <<EOF
Host testnode
  HostName 127.0.0.1
  Port $port
  User $user
  IdentityFile $dir/client_ed25519
  StrictHostKeyChecking no
  UserKnownHostsFile /dev/null
  LogLevel ERROR
EOF

  i=0
  while [ "$i" -lt 30 ]; do
    if (exec 3<>/dev/tcp/127.0.0.1/"$port") 2>/dev/null; then
      return 0
    fi
    sleep 0.1
    i=$((i + 1))
  done
  echo "setup-sshd: sshd did not come up on 127.0.0.1:$port" >&2
  return 1
}

stop() {
  dir=$1
  if [ -f "$dir/sshd.pid" ]; then
    kill "$(cat "$dir/sshd.pid")" 2>/dev/null || true
    rm -f "$dir/sshd.pid"
  fi
}

case "${1:-}" in
  --stop)
    stop "$2"
    ;;
  ''|--help)
    echo "usage: $0 DIR | $0 --stop DIR" >&2
    exit 2
    ;;
  *)
    start "$1"
    ;;
esac
