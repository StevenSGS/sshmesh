#!/usr/bin/env bash
# Helpers shared by the bats suites.

SSHMESH="${SSHMESH:-$BATS_TEST_DIRNAME/../bin/sshmesh}"

# can_enumerate -> 0 when this platform lets us list listening sockets.
#
# Not every system does. Android denies /proc/net/tcp to unprivileged apps, so
# ss cannot open its netlink socket, lsof sees nothing and netstat prints an
# empty table. In that case the only available probe is "try to connect", which
# can prove a listener exists but cannot prove which address it is bound to.
can_enumerate() {
  if command -v ss >/dev/null 2>&1; then
    if ss -ltn 2>/dev/null | awk 'NR > 1 && $1 == "LISTEN" { f = 1 } END { exit !f }'; then
      return 0
    fi
  fi
  if command -v lsof >/dev/null 2>&1; then
    if lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | awk 'NR > 1 { f = 1 } END { exit !f }'; then
      return 0
    fi
  fi
  if command -v netstat >/dev/null 2>&1; then
    if netstat -an 2>/dev/null | grep -q 'LISTEN'; then
      return 0
    fi
  fi
  return 1
}

# connect_probe PORT -> 0 when something accepts a connection on loopback.
connect_probe() {
  port=$1
  if command -v nc >/dev/null 2>&1; then
    nc -z 127.0.0.1 "$port" >/dev/null 2>&1 && return 0
    return 1
  fi
  if command -v bash >/dev/null 2>&1; then
    bash -c "exec 3<>/dev/tcp/127.0.0.1/$port" >/dev/null 2>&1 && return 0
    return 1
  fi
  return 1
}

# listen_addrs PORT -> prints the addresses listening on PORT, one per line,
# lowercased, without the port and without IPv6 brackets.
listen_addrs() {
  port=$1
  if command -v ss >/dev/null 2>&1; then
    out=$(ss -ltnH 2>/dev/null)
    if [ -n "$out" ]; then
      printf '%s\n' "$out" | awk '{print $4}' | awk -F: -v p="$port" \
        '$(NF) == p { a = $0; sub(/:[0-9]+$/, "", a); gsub(/^\[|\]$/, "", a); print a }'
      return 0
    fi
  fi
  if command -v lsof >/dev/null 2>&1; then
    lsof -nP -iTCP:"$port" -sTCP:LISTEN 2>/dev/null |
      awk 'NR > 1 {print $(NF - 1)}' |
      sed -e 's/:.*//' -e 's/^\[//' -e 's/\]$//' | sort -u
    return 0
  fi
  if command -v netstat >/dev/null 2>&1; then
    # Linux writes 127.0.0.1:8080, BSD writes 127.0.0.1.8080. Match either.
    netstat -an 2>/dev/null |
      awk -v p="$port" '{
        for (i = 1; i <= NF; i++) {
          if ($i ~ ("[.:]" p "$")) {
            a = $i
            sub(/[.:][0-9]+$/, "", a)
            print a
            break
          }
        }
      }' | sed -e 's/^\[//' -e 's/\]$//' | sort -u
    return 0
  fi
  printf 'helper: no ss, lsof or netstat available to probe port %s\n' "$port" >&2
  return 2
}

# listening_on ADDRESS PORT -> 0 when ADDRESS is bound there.
#
# Exact comparison matters: connecting to 0.0.0.0 always succeeds on a local
# stack, so a connect-based probe would wrongly claim that a loopback-only
# listener is also reachable on the wildcard address. Where enumeration is not
# possible we answer only for loopback, and tests that need the negative case
# call can_enumerate first.
listening_on() {
  addr=$1
  port=$2
  case "$addr" in
    127.0.0.1|localhost|::1)
      if can_enumerate; then
        addrs=$(listen_addrs "$port") || return 2
        printf '%s\n' "$addrs" | grep -qx "$addr" && return 0
      fi
      connect_probe "$port" && return 0
      return 1
      ;;
  esac
  if ! can_enumerate; then
    return 1
  fi
  addrs=$(listen_addrs "$port") || return 2
  printf '%s\n' "$addrs" | grep -qx "$addr"
}

# wait_for_listener ADDRESS PORT [TRIES] -> poll until ADDRESS is listening.
wait_for_listener() {
  addr=$1
  port=$2
  tries=${3:-50}
  i=0
  while [ "$i" -lt "$tries" ]; do
    listening_on "$addr" "$port" && return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

# wait_for_gone ADDRESS PORT [TRIES] -> poll until nothing listens there.
wait_for_gone() {
  addr=$1
  port=$2
  tries=${3:-50}
  i=0
  while [ "$i" -lt "$tries" ]; do
    listening_on "$addr" "$port" || return 0
    sleep 0.1
    i=$((i + 1))
  done
  return 1
}

# ssh_tunnel_banner PORT -> prints the sshd identification line read through
# the tunnel, proving the forward actually carries bytes.
ssh_tunnel_banner() {
  port=$1
  exec 3<>"/dev/tcp/127.0.0.1/$port" 2>/dev/null || return 1
  if command -v timeout >/dev/null 2>&1; then
    timeout 5 head -n 1 <&3
  else
    read -r line <&3
    printf '%s\n' "$line"
  fi
  exec 3<&-
  exec 3>&-
}
