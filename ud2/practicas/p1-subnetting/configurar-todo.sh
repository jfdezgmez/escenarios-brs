#!/bin/bash
# Práctica 1 · Subnetting: aplica de una vez las direcciones (paso 4) y las rutas (paso 5).
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio sin guardar). Los pasos 1 a 3 son cálculos: no configuran nada.
#
# Uso (desde esta carpeta, con el laboratorio desplegado):
#   ./configurar-todo.sh        todos los pasos
#   ./configurar-todo.sh 4      solo hasta el paso 4 (direcciones, sin rutas)
#
# Se puede lanzar las veces que haga falta: borra las direcciones que hubiera antes de poner
# las de la solución.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in adm1 rl rdi dmz1; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p1-subnetting.clab.yml" >&2
        exit 1
    fi
done

# direcciones NODO INTERFAZ IP/PREFIJO...   borra las que tuviera la interfaz y pone estas
direcciones() {
    local nodo=$1 ifc=$2 d
    shift 2
    docker exec "$nodo" ip -4 addr flush dev "$ifc"
    for d in "$@"; do docker exec "$nodo" ip addr add "$d" dev "$ifc"; done
    echo "  $nodo $ifc: $*"
}

# ruta NODO DESTINO via PUERTA   (replace: la crea o la corrige si ya existía)
ruta() {
    local nodo=$1
    shift
    docker exec "$nodo" ip route replace "$@"
    echo "  $nodo: $*"
}

if hasta 4; then
    titulo 4 "direcciones de hosts y puertas de enlace"
    direcciones adm1   eth0 10.10.10.1/25
    direcciones adm100 eth0 10.10.10.100/25
    direcciones sat1   eth0 10.10.10.129/27
    direcciones sat20  eth0 10.10.10.148/27
    direcciones dir1   eth0 10.10.10.161/27
    direcciones dir5   eth0 10.10.10.165/27
    direcciones dmz1   eth0 10.10.10.193/27
    direcciones dmz10  eth0 10.10.10.202/27
    # RL: las tres subredes llegan por el mismo cable, así que van en la misma interfaz
    direcciones rl     eth0 10.10.10.126/25 10.10.10.158/27 10.10.10.190/27
    direcciones rdi    eth0 10.10.10.157/27
    direcciones rdi    eth1 10.10.10.222/27
fi

if hasta 5; then
    titulo 5 "rutas"
    for h in adm1 adm100; do ruta "$h" default via 10.10.10.126; done
    for h in dir1 dir5;   do ruta "$h" default via 10.10.10.190; done
    for h in dmz1 dmz10;  do ruta "$h" default via 10.10.10.222; done
    for h in sat1 sat20; do
        ruta "$h" 10.10.10.0/25   via 10.10.10.158     # adm por RL
        ruta "$h" 10.10.10.160/27 via 10.10.10.158     # dir por RL
        ruta "$h" 10.10.10.192/27 via 10.10.10.157     # dmz por RDI
    done
    ruta rl  default via 10.10.10.157
    ruta rdi default via 10.10.10.158

    echo
    echo "== Comprobación (batería de pings del paso 6) =="
    for src in adm1 sat1 dir1 dmz1; do
        for dst in 10.10.10.100 10.10.10.148 10.10.10.165 10.10.10.202; do
            if docker exec "$src" ping -c1 -W2 "$dst" >/dev/null; then
                echo "  $src -> $dst OK"
            else
                echo "  $src -> $dst FALLA"
            fi
        done
    done
fi

echo
echo "Hecho. Para no perderlo al destruir el laboratorio, copia los comandos en el exec"
echo "de cada nodo del .clab.yml (ver el final del paso 5 del README)."
