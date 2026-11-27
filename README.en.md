# sshmesh

[![CI](https://github.com/StevenSGS/sshmesh/actions/workflows/ci.yml/badge.svg)](https://github.com/StevenSGS/sshmesh/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![POSIX sh](https://img.shields.io/badge/shell-POSIX%20sh-black.svg)](bin/sshmesh)

[Español](README.md) · **English**

Declarative SSH tunnels that never listen on a public interface.

`sshmesh` solves one narrow problem: exposing a port from an internal service
without exposing it to the network. Everything binds to `127.0.0.1`, the tunnel
lifecycle is recorded, and hosts come from the existing `~/.ssh/config` — the tool
ships not a single IP address.

```console
$ sshmesh --profile postgres
tunnel up: postgres pid=41205 (5432:db.internal:5432)

$ sshmesh --list
postgres                     pid=41205    host=db-node maps=5432:db.internal:5432

$ sshmesh --stop postgres
tunnel stopped: postgres
```

![Profiles, listing and loopback verification](docs/screenshots/01-profiles-and-list.png)

## Why it exists

SSH tunnels are the kind of thing everyone does by hand and nobody versions. The
usual result is an `ssh -L` pasted into a terminal: no record of which port is
taken, no way to close it without hunting for it with `pgrep`, and a permanent
temptation to bind `0.0.0.0` so that it "just works".

`sshmesh` makes the three decisions that are normally missing:

| Decision | Behaviour |
|---|---|
| Where does it listen? | Always `127.0.0.1`. A public bind requires `SSHMESH_ALLOW_PUBLIC_BIND=1` |
| Which host? | An alias from `~/.ssh/config`. Zero hosts hardcoded |
| Port already taken? | Exit code 3 before starting, instead of silently stealing it |

## Install

No dependencies beyond `ssh` and a POSIX shell. Works on Linux, macOS, BSD and
Termux.

```sh
git clone https://github.com/StevenSGS/sshmesh.git
cd sshmesh
install -Dm755 bin/sshmesh ~/.local/bin/sshmesh
```

Or use the installer, which honours `$XDG_BIN_HOME`/`~/.local/bin`:

```sh
./install.sh
```

## Usage

### A one-off tunnel

```sh
sshmesh db-node 5432:5432                    # local 5432 -> db-node:5432
sshmesh db-node 8080:web.internal:80         # local 8080 -> web.internal:80 as seen from db-node
sshmesh gateway 9000:5432 --reverse          # the remote listens and forwards back to local 5432
```

### In the background

```sh
sshmesh db-node 5432:5432 --background
sshmesh --list
sshmesh --stop db-node
```

### Profiles

A profile groups forwards that belong together. They live in
`~/.config/sshmesh/profiles/NAME.conf`:

```ini
# ~/.config/sshmesh/profiles/backend.conf
host    staging
reverse no
bind    127.0.0.1
map     5432:db.internal:5432
map     6379:redis.internal:6379
map     8080:127.0.0.1:80
```

```sh
sshmesh --check backend      # validate without connecting
sshmesh --profile backend    # bring up all three tunnels
sshmesh --stop backend
```

### Dry validation

```sh
$ sshmesh --check backend
profile ok: backend -> staging (5432:db.internal:5432 6379:redis.internal:6379 8080:127.0.0.1:80)
```

![Validation before connecting, exit codes](docs/screenshots/02-validation.png)

### Graphical password prompt for remote `sudo`

`sshmesh askpass` opens a dialog (`zenity`, `kdialog` or `yad`) after detecting
the Wayland socket and D-Bus address by itself. Used as `SUDO_ASKPASS`, it keeps
the password on the encrypted SSH channel and never on disk.

```sh
export SUDO_ASKPASS=/usr/local/bin/sshmesh
ssh -t host 'sudo -A systemctl restart nginx'
```

## Environment

| Variable | Effect |
|---|---|
| `SSHMESH_STATE_DIR` | Where background tunnels keep their PID files and logs |
| `SSHMESH_CONFIG_DIR` | Where to look for `profiles/` |
| `SSHMESH_ALLOW_PUBLIC_BIND` | `1` allows a `bind` other than loopback |
| `ASKPASS_TITLE` | Title used by `askpass` |

## Exit codes

| Code | Meaning |
|---|---|
| `0` | Success |
| `1` | Runtime failure (ssh exited, tunnel died on start) |
| `2` | Usage error (bad mapping, malformed profile, unknown host) |
| `3` | Local port already in use (`-k` ignores it) |

## Tests

The suite needs no network and no remote machine: `tests/setup-sshd.sh` starts a
throwaway `sshd` on loopback using its own keys and the lowest free port between
22200 and 22300.

```sh
bats tests/cli.bats      # portable, no sshd needed
bats tests/tunnel.bats   # starts a throwaway sshd on loopback
```

![Full suite: 24 tests, 0 failures](docs/screenshots/03-tests.png)

It covers mapping validation, profile parsing, refusal of public binds, tunnel
open/close, port collisions, real traffic through the tunnel, and the
`--background` / `--list` / `--stop` cycle.

## Compatibility

Written in POSIX `sh`. Needs only `ssh`.

| Platform | Status |
|---|---|
| Linux | Yes |
| macOS | Yes |
| FreeBSD | Yes |
| Termux | Yes |
| Windows | Yes, with Git Bash or WSL |

Tests come in two suites:

```sh
bats tests/cli.bats      # no sshd, no network
bats tests/tunnel.bats   # starts a throwaway sshd on loopback
```

### Port occupancy detection

Before opening a tunnel it checks whether the local port already serves something. It tries `ss`, `lsof`, `netstat`, then a plain `nc` connection. If none exist it relies on ssh's `ExitOnForwardFailure`.

On Termux the kernel hides `/proc/net/tcp` from unprivileged apps, so that pre-flight check is left to ssh.

## License

MIT — see [LICENSE](LICENSE).
