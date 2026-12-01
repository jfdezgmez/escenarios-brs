#!/bin/bash
# Construye en local la imagen Linux de las prácticas.
#
# Normalmente NO hace falta: Containerlab descarga la imagen publicada
# (ghcr.io/jfdezgmez/bastionado-debian:latest) la primera vez que se despliega.
# Usad este script si no tenéis Internet en el aula o si habéis modificado images/debian.
set -e
cd "$(dirname "$0")"
docker build -t ghcr.io/jfdezgmez/bastionado-debian:latest debian "$@"
echo
echo "Imagen lista: ghcr.io/jfdezgmez/bastionado-debian:latest"
echo "Si vais a usar las prácticas con Mikrotik, construid también: ./images/routeros/build-routeros.sh"
