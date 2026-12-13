#!/bin/bash
# Usado em PRE_START_SCRIPT. Roda cada gerador de datapack separadamente:
# se um falhar, o outro continua. Cada gerador escreve só na sua própria pasta.

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

for s in gen-aviso.sh gen-boasvindas.sh gen-lobby.sh; do
  bash "$DIR/$s" || echo "[pre-start] $s falhou (código $?)"
done
