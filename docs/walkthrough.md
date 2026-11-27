# Walkthrough

A five-minute tour of what `sshmesh` decides for you. Every screenshot was taken
from a real run against a throwaway sshd on loopback, with fictional host names.

## 1. Declare the forwards once

Instead of a growing pile of `ssh -L` invocations, a profile states what the
service needs:

```ini
host    staging-bastion
reverse no
bind    127.0.0.1
map     5432:127.0.0.1:5432
map     6379:127.0.0.1:6379
```

Three profiles, three commands:

![Profiles, listing and loopback verification](screenshots/01-profiles-and-list.png)

Note the `ss` output: every listener is `127.0.0.1`. There is no code path that
binds `0.0.0.0` unless you pass `SSHMESH_ALLOW_PUBLIC_BIND=1` on purpose.

## 2. Fail before connecting

The tool validates the whole request before ssh is involved, and every failure
has its own exit code so a script can react:

| Command | Result |
|---|---|
| `99999:80` | `exit=2`, port out of range |
| `8080` | `exit=2`, mapping has no colon |
| `internal-db 5432:5432` | `exit=2`, host is not an alias and does not resolve |
| profile already running | `exit=3`, port already in use |

![Validation before connecting and exit codes](screenshots/02-validation.png)

## 3. Trust the tests, not the demo

The suite starts its own sshd on loopback, so it exercises real tunnels without
touching any machine:

![Full suite: 24 tests, 0 failures](screenshots/03-tests.png)

Reproduce it locally:

```sh
git clone https://github.com/StevenSGS/sshmesh.git
cd sshmesh
bats tests/sshmesh.bats
```
