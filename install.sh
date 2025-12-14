#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PREFIX="${PREFIX:-$HOME/.local}"
BIN_DIR="$PREFIX/bin"
TARGET="$BIN_DIR/tuner"

mkdir -p "$BIN_DIR"

if ! command -v swiftc >/dev/null 2>&1; then
  echo "install: falta 'swiftc'. Instalá Xcode Command Line Tools: xcode-select --install" >&2
  exit 1
fi

mkdir -p "$ROOT_DIR/build"

echo "Compilando tuner…"
swiftc -O -o "$ROOT_DIR/build/tuner" "$ROOT_DIR/cli/tuner.swift" -framework AVFoundation

cp -f "$ROOT_DIR/build/tuner" "$TARGET"
chmod +x "$TARGET"

echo "Instalado: $TARGET"
echo "Si 'tuner' no se encuentra, asegurate de tener '$BIN_DIR' en tu PATH."
echo "En zsh (macOS): agregá a ~/.zshrc -> export PATH=\"$BIN_DIR:\$PATH\""

