#!/bin/bash
# Construye la imagen de Mikrotik RouterOS (CHR) para Containerlab: bastionado/routeros:7
#
# Uso (dos formas):
#   ./images/routeros/build-routeros.sh ~/Descargas/chr-7.XX.vmdk.zip   <- recomendado
#   ./images/routeros/build-routeros.sh 7.XX                            <- intenta descargarla
#
# El fichero se obtiene en https://mikrotik.com/download , pestaña "Cloud Hosted Router",
# formato "VMDK image" (versión stable). Mikrotik no siempre mantiene descargables las
# versiones antiguas, por eso es preferible descargarla a mano.
#
# Qué hace:
#   1. Descarga vrnetlab (el proyecto que "empaqueta" una VM QEMU dentro de un contenedor)
#   2. Construye la imagen con el disco CHR y la etiqueta como bastionado/routeros:7
#
# Requisitos: docker, git, make, curl, unzip y virtualización (debe existir /dev/kvm).
# La licencia gratuita de CHR limita cada interfaz a 1 Mbit/s: suficiente para las prácticas.
set -euo pipefail
ARG="${1:?Indica el fichero chr-7.XX.vmdk(.zip) descargado de mikrotik.com o un número de versión}"
WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT

for c in docker git make curl unzip; do
    command -v "$c" >/dev/null || { echo "Falta el comando $c (sudo apt install $c)"; exit 1; }
done
[ -e /dev/kvm ] || echo "AVISO: no existe /dev/kvm; la imagen se construye, pero los Mikrotik no arrancarán en este equipo."

echo ">> Descargando vrnetlab..."
git clone -q --depth 1 https://github.com/srl-labs/vrnetlab "$WORK/vrnetlab"
DEST="$WORK/vrnetlab/mikrotik/routeros"

if [ -f "$ARG" ]; then
    cp "$ARG" "$DEST/"
else
    echo ">> Descargando RouterOS CHR $ARG..."
    curl -fL --progress-bar -o "$DEST/chr-${ARG}.vmdk.zip" \
        "https://download.mikrotik.com/routeros/${ARG}/chr-${ARG}.vmdk.zip" \
      || { echo "No se pudo descargar. Descárgala a mano desde https://mikrotik.com/download"; exit 1; }
fi
cd "$DEST"
for z in *.zip; do [ -e "$z" ] && unzip -o -q "$z" && rm -f "$z"; done
VMDK="$(ls chr-*.vmdk | head -1)"
VER="$(echo "$VMDK" | sed -E 's/^chr-(.+)\.vmdk$/\1/')"

echo ">> Construyendo la imagen con $VMDK (tarda unos minutos)..."
make docker-image

docker tag "vrnetlab/mikrotik_routeros:${VER}-amd64" bastionado/routeros:7 2>/dev/null \
  || docker tag "vrnetlab/mikrotik_routeros:${VER}" bastionado/routeros:7
echo
echo "Imagen lista: bastionado/routeros:7  (RouterOS $VER)"
