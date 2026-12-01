#!/bin/bash
# Práctica 4 · IPsec: escribe de una vez los ficheros de strongSwan y levanta las conexiones
# de los pasos 1 a 5.
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste o rompiste la configuración.
#
# Uso (desde esta carpeta, con el laboratorio desplegado; sin sudo, para que los ficheros
# de swanctl/ sigan siendo tuyos):
#   ./configurar-todo.sh        todos los pasos: termina con el sitio a sitio del paso 5
#   ./configurar-todo.sh 2      solo hasta el paso 2: host a host en modo transporte
#   ./configurar-todo.sh 4      solo hasta el paso 4: host a host en modo túnel
#
# Si ya tenías un fichero con otro contenido, se guarda una copia con la extensión .copia
# (strongSwan solo carga los *.conf, así que la copia no interfiere).
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

SWANCTL=$(cd "$(dirname "$0")" && pwd)/swanctl

for n in left right pc-left pc-right; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p4-ipsec.clab.yml" >&2
        exit 1
    fi
done

# escribir FICHERO <<'EOF' ... EOF    escribe el fichero; si existía con otro contenido, deja una .copia
escribir() {
    local f=$1 tmp
    tmp=$(mktemp)
    cat >"$tmp"
    if [ -f "$f" ] && ! cmp -s "$tmp" "$f"; then
        cp "$f" "$f.copia"
        echo "  aviso: tu versión anterior de ${f#"$SWANCTL"/} queda en ${f#"$SWANCTL"/}.copia"
    fi
    cat "$tmp" >"$f"
    rm -f "$tmp"
    echo "  escrito swanctl/${f#"$SWANCTL"/}"
}

# desactivar NOMBRE    renombra NOMBRE.conf a NOMBRE.conf.off en los dos extremos
desactivar() {
    local l
    for l in left right; do
        if [ -f "$SWANCTL/$l/$1.conf" ]; then
            mv "$SWANCTL/$l/$1.conf" "$SWANCTL/$l/$1.conf.off"
            echo "  desactivado swanctl/$l/$1.conf (ahora $1.conf.off)"
        fi
    done
}

# host2host LOCAL REMOTO CONEXIÓN MODO    fichero del paso 1 (el de right es el de left al revés)
host2host() {
    cat <<EOF
connections {
  $3 {
    version = 2
    local_addrs  = $1
    remote_addrs = $2
    rekey_time = 0
    local {
      auth = psk
      id = $1
    }
    remote {
      auth = psk
      id = $2
    }
    children {
      host-host {
        mode = $4
        esp_proposals = aes128-sha1
        start_action = trap
        rekey_time = 0
      }
    }
  }
}
secrets {
  ike-left-right {
    id-1 = 192.168.22.11
    id-2 = 192.168.22.12
    secret = "abc123."
  }
}
EOF
}

# site2site CONEXIÓN ID_LOCAL ID_REMOTO LOCAL REMOTO RED_LOCAL RED_REMOTA    fichero del paso 5
site2site() {
    cat <<EOF
connections {
  $1 {
    version = 2
    local_addrs  = $4
    remote_addrs = $5
    proposals = aes256-sha256-modp2048
    local {
      auth = psk
      id = $2
    }
    remote {
      auth = psk
      id = $3
    }
    children {
      lan-lan {
        mode = tunnel
        local_ts  = $6
        remote_ts = $7
        esp_proposals = aes256-sha256-modp2048
        start_action = trap
        dpd_action = trap
      }
    }
    dpd_delay = 30s
  }
}
secrets {
  ike-s2s {
    id-1 = santiago.lab
    id-2 = madrid.lab
    secret = "Cl4ve-Larga-Y-Aleatoria-2026"
  }
}
EOF
}

if hasta 1; then
    titulo 1 "IPsec host a host en modo transporte"
    desactivar site2site
    host2host 192.168.22.11 192.168.22.12 left-right transport | escribir "$SWANCTL/left/host2host.conf"
    host2host 192.168.22.12 192.168.22.11 right-left transport | escribir "$SWANCTL/right/host2host.conf"
fi

if hasta 2; then
    titulo 2 "establecer la conexión"
    # stop + start: arranca charon si no lo estaba y borra las SA viejas si lo estaba
    for n in left right; do
        docker exec "$n" lab-ipsec stop >/dev/null 2>&1 || true
        docker exec "$n" lab-ipsec start | sed "s/^/  $n: /"
    done
    docker exec left ping -c3 -W2 192.168.22.12 >/dev/null 2>&1 || true   # dispara la negociación
    docker exec right swanctl --list-sas | sed 's/^/  /'
fi

if hasta 4; then
    titulo 4 "modo túnel"
    host2host 192.168.22.11 192.168.22.12 left-right tunnel | escribir "$SWANCTL/left/host2host.conf"
    host2host 192.168.22.12 192.168.22.11 right-left tunnel | escribir "$SWANCTL/right/host2host.conf"
    for n in left right; do docker exec "$n" lab-ipsec reload >/dev/null; done
    docker exec left swanctl --terminate --ike left-right >/dev/null 2>&1 || true
    docker exec left ping -c3 -W2 192.168.22.12 >/dev/null 2>&1 || true
    docker exec right swanctl --list-sas | sed 's/^/  /'
fi

if hasta 5; then
    titulo 5 "IPsec sitio a sitio"
    desactivar host2host
    site2site santiago-madrid santiago.lab madrid.lab 192.168.22.11 192.168.22.12 10.1.0.0/24 10.2.0.0/24 \
        | escribir "$SWANCTL/left/site2site.conf"
    site2site madrid-santiago madrid.lab santiago.lab 192.168.22.12 192.168.22.11 10.2.0.0/24 10.1.0.0/24 \
        | escribir "$SWANCTL/right/site2site.conf"
    for n in left right; do
        docker exec "$n" lab-ipsec stop >/dev/null 2>&1 || true
        docker exec "$n" lab-ipsec start | sed "s/^/  $n: /"
    done
    docker exec pc-left ping -c3 -W2 10.2.0.10 >/dev/null 2>&1 || true   # dispara la negociación

    echo
    echo "== Comprobación =="
    if docker exec pc-left curl -s -m5 http://10.2.0.10 >/dev/null; then
        echo "  OK     pc-left abre la web de pc-right"
    else
        echo "  FALLA  pc-left abre la web de pc-right"
    fi
    if docker exec left swanctl --list-sas | grep -q 'INSTALLED, TUNNEL'; then
        echo "  OK     SA de sitio a sitio instalada en modo túnel"
    else
        echo "  FALLA  SA de sitio a sitio instalada en modo túnel"
    fi
fi

echo
echo "Hecho. Los ficheros quedan en swanctl/left y swanctl/right: no se pierden al destruir."
echo "Tras volver a desplegar, basta con 'lab-ipsec start' en left y en right."
