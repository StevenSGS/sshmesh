#!/bin/sh
# Install sshmesh into a directory on PATH. Idempotent: running it twice leaves
# the same result, and --uninstall removes exactly what was installed.
set -eu

PROGRAM=sshmesh
SRC_DIR=$(cd -- "$(dirname -- "$0")" && pwd)

default_bin() {
  if [ -n "${XDG_BIN_HOME:-}" ]; then
    printf '%s' "$XDG_BIN_HOME"
  elif [ -n "${XDG_DATA_HOME:-}" ] && [ -d "${XDG_DATA_HOME%/share}/bin" ]; then
    printf '%s' "${XDG_DATA_HOME%/share}/bin"
  else
    printf '%s' "$HOME/.local/bin"
  fi
}

BIN_DIR=${BIN_DIR:-$(default_bin)}
TARGET="$BIN_DIR/$PROGRAM"

usage() {
  cat <<EOF
usage: ./install.sh [--prefix DIR] [--uninstall]

  --prefix DIR   install into DIR (default: $BIN_DIR)
  --uninstall    remove the installed binary
  -h, --help     this message
EOF
}

uninstall() {
  if [ -f "$TARGET" ]; then
    rm -f "$TARGET"
    printf 'removed %s\n' "$TARGET"
  else
    printf 'nothing to remove at %s\n' "$TARGET"
  fi
}

while [ $# -gt 0 ]; do
  case "$1" in
    --prefix)
      [ $# -ge 2 ] || { echo "--prefix needs a directory" >&2; exit 2; }
      BIN_DIR=$2
      TARGET="$BIN_DIR/$PROGRAM"
      shift 2
      ;;
    --uninstall)
      uninstall
      exit 0
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "unknown argument: $1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

[ -f "$SRC_DIR/bin/$PROGRAM" ] || {
  echo "install.sh: cannot find bin/$PROGRAM next to this script" >&2
  exit 1
}

mkdir -p "$BIN_DIR"
install -m 755 "$SRC_DIR/bin/$PROGRAM" "$TARGET"
printf 'installed %s\n' "$TARGET"

case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *) printf 'note: %s is not on your PATH\n' "$BIN_DIR" ;;
esac
