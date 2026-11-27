#!/usr/bin/env bats
# Tunnel behaviour. These tests start a throwaway sshd on loopback, so they
# only run where an sshd binary is available. Everything else lives in cli.bats
# and runs on any platform.

load helper

setup_file() {
  export BATS_TEST_SANDBOX="$BATS_FILE_TMPDIR/sandbox"
  mkdir -p "$BATS_TEST_SANDBOX"
  "$BATS_TEST_DIRNAME/setup-sshd.sh" "$BATS_TEST_SANDBOX"
}

teardown_file() {
  "$BATS_TEST_DIRNAME/setup-sshd.sh" --stop "$BATS_TEST_SANDBOX"
}

setup() {
  export SSHMESH_STATE_DIR="$BATS_FILE_TMPDIR/state-$BATS_TEST_NUMBER"
  export SSHMESH_CONFIG_DIR="$BATS_FILE_TMPDIR/config-$BATS_TEST_NUMBER"
  mkdir -p "$SSHMESH_STATE_DIR" "$SSHMESH_CONFIG_DIR/profiles"
  export SSH_CONFIG_FILE="$BATS_TEST_SANDBOX/ssh_config"
  export TARGET_PORT
  TARGET_PORT=$(cat "$BATS_TEST_SANDBOX/port")
}

teardown() {
  "$SSHMESH" --list 2>/dev/null | awk '$1 != "no" {print $1}' | while read -r name; do
    [ -n "$name" ] && "$SSHMESH" --stop "$name" >/dev/null 2>&1 || true
  done
}

@test "a foreground tunnel listens on loopback only" {
  port=19801
  "$SSHMESH" testnode "$port:$TARGET_PORT" --ssh-config "$SSH_CONFIG_FILE" &
  tunnel=$!

  wait_for_listener "127.0.0.1" "$port" || {
    kill "$tunnel" 2>/dev/null || true
    false
  }

  run listening_on "127.0.0.1" "$port"
  [ "$status" -eq 0 ]

  # Binding verification needs socket enumeration. Android hides /proc/net/tcp
  # from unprivileged apps, so there the positive case is all we can assert.
  if can_enumerate; then
    run listening_on "0.0.0.0" "$port"
    [ "$status" -ne 0 ]
  fi

  kill "$tunnel" 2>/dev/null || true
  wait "$tunnel" 2>/dev/null || true
}

@test "a background tunnel is listed and then stopped" {
  port=19802
  run "$SSHMESH" testnode "$port:$TARGET_PORT" --ssh-config "$SSH_CONFIG_FILE" --background
  [ "$status" -eq 0 ]
  [[ "$output" == *"tunnel up"* ]]

  run wait_for_listener "127.0.0.1" "$port"
  [ "$status" -eq 0 ]

  run "$SSHMESH" --list
  [ "$status" -eq 0 ]
  [[ "$output" == *"testnode"* ]]

  run "$SSHMESH" --stop testnode
  [ "$status" -eq 0 ]

  run wait_for_gone "127.0.0.1" "$port"
  [ "$status" -eq 0 ]
}

@test "an occupied local port is refused with exit code 3" {
  port=19803
  "$SSHMESH" testnode "$port:$TARGET_PORT" --ssh-config "$SSH_CONFIG_FILE" --background
  wait_for_listener "127.0.0.1" "$port"

  # Refusing an occupied port requires reading the socket table. Android hides
  # it from unprivileged apps, so there the check cannot fire and ssh (or
  # ExitOnForwardFailure) is what rejects the second tunnel.
  if can_enumerate; then
    run "$SSHMESH" testnode "${port}:$TARGET_PORT" --ssh-config "$SSH_CONFIG_FILE" --background
    [ "$status" -eq 3 ]
    [[ "$output" == *"already in use"* ]]
  fi

  "$SSHMESH" --stop testnode >/dev/null 2>&1 || true
}

@test "--keep tolerates an occupied local port" {
  port=19804
  "$SSHMESH" testnode "$port:$TARGET_PORT" --ssh-config "$SSH_CONFIG_FILE" --background
  wait_for_listener "127.0.0.1" "$port"

  run "$SSHMESH" testnode "${port}:$TARGET_PORT" --ssh-config "$SSH_CONFIG_FILE" --keep --background
  [[ "$output" != *"already in use"* ]]

  "$SSHMESH" --stop testnode >/dev/null 2>&1 || true
}

@test "traffic crosses the tunnel" {
  port=19805
  "$SSHMESH" testnode "$port:$TARGET_PORT" --ssh-config "$SSH_CONFIG_FILE" --background
  wait_for_listener "127.0.0.1" "$port"

  run ssh_tunnel_banner "$port"
  [ "$status" -eq 0 ]
  [[ "$output" == *"SSH-2.0"* ]]

  "$SSHMESH" --stop testnode >/dev/null 2>&1 || true
}

@test "the profile form starts every declared forward" {
  {
    echo "host testnode"
    echo "map 19806:$TARGET_PORT"
    echo "map 19807:$TARGET_PORT"
  } >"$SSHMESH_CONFIG_DIR/profiles/two.conf"

  run "$SSHMESH" --profile two --ssh-config "$SSH_CONFIG_FILE" --background
  [ "$status" -eq 0 ]

  run wait_for_listener "127.0.0.1" 19806
  [ "$status" -eq 0 ]
  run wait_for_listener "127.0.0.1" 19807
  [ "$status" -eq 0 ]

  "$SSHMESH" --stop two >/dev/null 2>&1 || true
}
