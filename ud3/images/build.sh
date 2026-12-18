#!/bin/bash
# Construye en local la imagen Linux de las prácticas de la UD3.
#
# Normalmente NO hace falta: Containerlab descarga la imagen publicada
# (ghcr.io/jfdezgmez/bastionado-ud3:latest) la primera vez que se despliega.
# Usad este script si no tenéis Internet en el aula o si habéis modificado images/debian.
# Parte de la imagen de la UD2 (ghcr.io/jfdezgmez/bastionado-debian), que se descarga si no está.
set -e
cd "$(dirname "$0")"
docker build -t ghcr.io/jfdezgmez/bastionado-ud3:latest debian "$@"
echo
echo "Imagen lista: ghcr.io/jfdezgmez/bastionado-ud3:latest"
