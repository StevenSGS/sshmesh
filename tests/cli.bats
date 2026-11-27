#!/usr/bin/env bats
# Portable CLI contract tests. These need no sshd, no network and no root, so
# they run on every platform the shell runs on: Linux, macOS, Windows (Git
# Bash) and the BSDs.
#
# Tunnel behaviour lives in tunnel.bats, which does need a local sshd.

load helper

setup() {
  export SSHMESH_STATE_DIR="$BATS_FILE_TMPDIR/state-$BATS_TEST_NUMBER"
  export SSHMESH_CONFIG_DIR="$BATS_FILE_TMPDIR/config-$BATS_TEST_NUMBER"
  mkdir -p "$SSHMESH_STATE_DIR" "$SSHMESH_CONFIG_DIR/profiles"
  export SSH_CONFIG_FILE="$BATS_TEST_DIRNAME/fixtures/ssh_config"
}

# ------------------------------------------------------------------ metadata --

@test "version is printed" {
  run "$SSHMESH" --version
  [ "$status" -eq 0 ]
  [[ "$output" =~ ^sshmesh\ [0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "help documents the profile file format" {
  run "$SSHMESH" --help
  [ "$status" -eq 0 ]
  [[ "$output" == *"~/.config/sshmesh/profiles"* ]]
  [[ "$output" == *"reverse"* ]]
}

@test "no arguments is a usage error" {
  run "$SSHMESH"
  [ "$status" -eq 2 ]
}

# ---------------------------------------------------------------- validation --

@test "non numeric local port is rejected" {
  run "$SSHMESH" testnode "abc:80" --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 2 ]
  [[ "$output" == *"invalid local port"* ]]
}

@test "port above 65535 is rejected" {
  run "$SSHMESH" testnode "70000:80" --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 2 ]
  [[ "$output" == *"invalid local port"* ]]
}

@test "port zero is rejected" {
  run "$SSHMESH" testnode "0:80" --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 2 ]
}

@test "mapping without a colon is rejected" {
  run "$SSHMESH" testnode "8080" --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 2 ]
  [[ "$output" == *"invalid mapping"* ]]
}

@test "unknown host is rejected before ssh is invoked" {
  run "$SSHMESH" definitely-not-a-real-host.invalid "8080:80"
  [ "$status" -eq 2 ]
  [[ "$output" == *"does not resolve"* ]]
}

@test "an ssh alias from the config file is accepted" {
  run "$SSHMESH" --check testnode --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"host ok: testnode"* ]]
}

@test "user@host is accepted without lookup" {
  run "$SSHMESH" --check someone@192.0.2.10
  [ "$status" -eq 0 ]
}

# ------------------------------------------------------------------ profiles --

@test "a profile without host is rejected" {
  cat >"$SSHMESH_CONFIG_DIR/profiles/nohost.conf" <<'EOF'
map 8080:80
EOF
  run "$SSHMESH" --check nohost --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 2 ]
  [[ "$output" == *"missing 'host'"* ]]
}

@test "a profile without map is rejected" {
  cat >"$SSHMESH_CONFIG_DIR/profiles/nomap.conf" <<'EOF'
host testnode
EOF
  run "$SSHMESH" --check nomap --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 2 ]
  [[ "$output" == *"missing at least one 'map'"* ]]
}

@test "a profile with an unknown directive is rejected" {
  cat >"$SSHMESH_CONFIG_DIR/profiles/typo.conf" <<'EOF'
host testnode
maps 8080:80
EOF
  run "$SSHMESH" --check typo --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown directive 'maps'"* ]]
}

@test "a profile that binds a public address is refused by default" {
  cat >"$SSHMESH_CONFIG_DIR/profiles/public.conf" <<'EOF'
host testnode
bind 0.0.0.0
map 8080:80
EOF
  run "$SSHMESH" --check public --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 2 ]
  [[ "$output" == *"SSHMESH_ALLOW_PUBLIC_BIND"* ]]
}

@test "a public bind is allowed when explicitly requested" {
  cat >"$SSHMESH_CONFIG_DIR/profiles/public.conf" <<'EOF'
host testnode
bind 0.0.0.0
map 8080:80
EOF
  SSHMESH_ALLOW_PUBLIC_BIND=1 run "$SSHMESH" --check public --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"profile ok: public"* ]]
}

@test "a valid profile passes the dry check" {
  cat >"$SSHMESH_CONFIG_DIR/profiles/ok.conf" <<'EOF'
# two forwards to the same host
host  testnode
map   8080:80
map   5432:db.internal:5432
EOF
  run "$SSHMESH" --check ok --ssh-config "$SSH_CONFIG_FILE"
  [ "$status" -eq 0 ]
  [[ "$output" == *"8080:80"* ]]
  [[ "$output" == *"5432:db.internal:5432"* ]]
}

# ------------------------------------------------------------------ lifecycle --

@test "stopping an unknown tunnel fails" {
  run "$SSHMESH" --stop nowhere
  [ "$status" -eq 2 ]
}

@test "list is empty on a clean state" {
  run "$SSHMESH" --list
  [ "$status" -eq 0 ]
  [[ "$output" == *"no background tunnels"* ]]
}
