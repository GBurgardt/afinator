# Afinator (CLI)

Afinador de guitarra en la terminal (EADGBE). Un comando: `tuner`.

## Requisitos (macOS)

- `swiftc` (Xcode Command Line Tools). Si falta: `xcode-select --install`

## Instalación global

```bash
./install.sh
```

Si `tuner` no aparece, asegurate de tener `~/.local/bin` en tu `PATH`.

## Uso

```bash
tuner
```

Sin instalar (desde el repo):

```bash
./bin/tuner
```

Opcionales:

- `tuner --target E2` (una cuerda específica)
- `tuner --a4 440` (calibración)
- `tuner --debug` (RMS/clarity)
- `tuner --no-hz` (oculta Hz)

## Notas macOS (permiso micrófono)

La primera vez, macOS puede pedir permiso de micrófono para tu terminal (Terminal/iTerm).
