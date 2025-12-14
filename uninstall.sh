#!/usr/bin/env bash
set -euo pipefail

PREFIX="${PREFIX:-$HOME/.local}"
TARGET="$PREFIX/bin/tuner"

if [[ -e "$TARGET" ]]; then
  rm -f "$TARGET"
  echo "Borrado: $TARGET"
else
  echo "No existe: $TARGET"
fi

