# sshmesh

[![CI](https://github.com/StevenSGS/sshmesh/actions/workflows/ci.yml/badge.svg)](https://github.com/StevenSGS/sshmesh/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)
[![POSIX sh](https://img.shields.io/badge/shell-POSIX%20sh-black.svg)](bin/sshmesh)

**Español** · [English](README.en.md)

Túneles SSH declarativos que nunca escuchan en una interfaz pública.

`sshmesh` resuelve un problema concreto: levantar un puerto de un servicio interno
sin exponerlo a la red. Todo se enlaza a `127.0.0.1`, el ciclo de vida del túnel
queda registrado, y los hosts salen de tu `~/.ssh/config` — la herramienta no
incluye ni una sola dirección IP.

```console
$ sshmesh --profile postgres
tunnel up: postgres pid=41205 (5432:db.internal:5432)

$ sshmesh --list
postgres                     pid=41205    host=db-node maps=5432:db.internal:5432

$ sshmesh --stop postgres
tunnel stopped: postgres
```

![Perfiles, listado y comprobación de loopback](docs/screenshots/01-profiles-and-list.png)

## Por qué existe

Los túneles SSH son una de esas cosas que todo el mundo hace a mano y nadie
versiona. El resultado habitual es un `ssh -L` pegado en la terminal, sin registro
de qué puerto está ocupado, sin forma de cerrarlo sin buscarlo con `pgrep`, y con
la tentación permanente de usar `0.0.0.0` para "que funcione".

`sshmesh` toma las tres decisiones que faltan:

| Decisión | Comportamiento |
|---|---|
| ¿Dónde escucha? | Siempre `127.0.0.1`. Un bind público exige `SSHMESH_ALLOW_PUBLIC_BIND=1` |
| ¿Quién es el host? | Un alias de `~/.ssh/config`. Cero hosts inventados en el código |
| ¿Qué pasa si el puerto está ocupado? | Falla con código 3 antes de arrancar, en vez de robar el puerto en silencio |

## Instalación

No tiene dependencias más allá de `ssh` y un shell POSIX. Funciona en Linux,
macOS, BSD y Termux.

```sh
git clone https://github.com/StevenSGS/sshmesh.git
cd sshmesh
install -Dm755 bin/sshmesh ~/.local/bin/sshmesh
```

O con el instalador, que respeta `$XDG_BIN_HOME`/`~/.local/bin`:

```sh
./install.sh
```

## Uso

### Un túnel puntual

```sh
sshmesh db-node 5432:5432                    # local 5432 -> db-node:5432
sshmesh db-node 8080:web.internal:80         # local 8080 -> web.internal:80 visto desde db-node
sshmesh gateway 9000:5432 --reverse          # el remoto escucha y reenvía a tu 5432
```

### En segundo plano

```sh
sshmesh db-node 5432:5432 --background
sshmesh --list
sshmesh --stop db-node
```

### Perfiles

Un perfil agrupa varios reenvíos que forman una unidad. Se guardan en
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
sshmesh --check backend      # valida sin conectar
sshmesh --profile backend    # levanta los tres túneles
sshmesh --stop backend
```

### Validar antes de conectar

```sh
$ sshmesh --check backend
profile ok: backend -> staging (5432:db.internal:5432 6379:redis.internal:6379 8080:127.0.0.1:80)
```

![Validación antes de conectar y códigos de salida](docs/screenshots/02-validation.png)

### Contraseña gráfica para `sudo` remoto

`sshmesh askpass` abre un diálogo (`zenity`, `kdialog` o `yad`) autodetectando
el socket de Wayland y el bus de D-Bus. Sirve como `SUDO_ASKPASS`, de forma que
la contraseña viaja solo por el canal SSH cifrado y nunca toca el disco.

```sh
export SUDO_ASKPASS=/usr/local/bin/sshmesh
ssh -t host 'sudo -A systemctl restart nginx'
```

## Variables de entorno

| Variable | Efecto |
|---|---|
| `SSHMESH_STATE_DIR` | Dónde guardan los PID y logs los túneles en segundo plano |
| `SSHMESH_CONFIG_DIR` | Dónde buscar `profiles/` |
| `SSHMESH_ALLOW_PUBLIC_BIND` | `1` permite un `bind` distinto de loopback |
| `ASKPASS_TITLE` | Título del diálogo de `askpass` |

## Códigos de salida

| Código | Significado |
|---|---|
| `0` | Éxito |
| `1` | Fallo en tiempo de ejecución (ssh terminó, túnel murió al arrancar) |
| `2` | Error de uso (mapeo inválido, perfil mal formado, host desconocido) |
| `3` | El puerto local ya está en uso (`-k` lo ignora) |

## Tests

El suite no necesita red ni una máquina remota: `tests/setup-sshd.sh` levanta un
`sshd` desechable en loopback con claves propias y el puerto más bajo libre entre
22200 y 22300.

```sh
bats tests/cli.bats      # portable, no sshd needed
bats tests/tunnel.bats   # starts a throwaway sshd on loopback
```

![Suite completo: 24 tests, 0 fallos](docs/screenshots/03-tests.png)

Cubre validación de mapeos, parseo de perfiles, rechazo de binds públicos,
apertura y cierre de túneles, ocupación de puertos, tráfico real a través del
túnel y el ciclo `--background` / `--list` / `--stop`.

## Compatibilidad

Escrito en POSIX `sh`. Solo necesita `ssh`.

| Plataforma | Estado |
|---|---|
| Linux | Sí |
| macOS | Sí |
| FreeBSD | Sí |
| Termux | Sí |
| Windows | Sí, con Git Bash o WSL |

Los tests van en dos suites:

```sh
bats tests/cli.bats      # sin sshd ni red
bats tests/tunnel.bats   # levanta un sshd desechable en loopback
```

### Detección de puerto ocupado

Antes de abrir un túnel comprueba si el puerto local ya sirve algo. Prueba `ss`, `lsof`, `netstat` y una conexión con `nc`. Si no hay ninguno, se apoya en `ExitOnForwardFailure` de ssh.

En Termux el kernel oculta `/proc/net/tcp` a las apps sin privilegios, así que esa comprobación previa queda a cargo de ssh.

## Licencia

MIT — ver [LICENSE](LICENSE).
