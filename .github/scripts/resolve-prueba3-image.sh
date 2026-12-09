#!/usr/bin/env bash
# Imprime el SHA de la imagen publicada que corresponde al contenido de prueba-3/ en <ref>.
# El CI publica imágenes solo desde develop, etiquetadas con el SHA de cada commit.
# Se busca por contenido (el árbol de prueba-3/) y no por historial, así el resultado
# no depende de si develop entró a main con merge commit o con squash.
set -euo pipefail

REF="${1:?Uso: $0 <ref>}"
TREE=$(git rev-parse "$REF:prueba-3")

# --first-parent: solo los commits propios de develop (los que publicó el CI), sin
# seguir el lado de main en los merges hacia develop.
for commit in $(git log --first-parent --format=%H origin/develop -- prueba-3/); do
  if [ "$(git rev-parse "$commit:prueba-3" 2>/dev/null)" = "$TREE" ]; then
    echo "$commit"
    exit 0
  fi
done

echo "Ningún commit de develop tiene el mismo contenido de prueba-3/ que $REF" >&2
exit 1
