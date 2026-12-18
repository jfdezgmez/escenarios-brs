#!/bin/bash
# Práctica 4 · RADIUS: aplica de una vez los pasos 1 a 5.
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio y FreeRADIUS y Squid vuelven a estar sin configurar). Usa los
# comandos y ficheros del README; FreeRADIUS queda como servicio, no en modo depuración.
#
# Uso (desde esta carpeta, con el laboratorio desplegado):
#   ./configurar-todo.sh        todos los pasos
#   ./configurar-todo.sh 2      solo hasta el paso 2 (FreeRADIUS con el proxy como NAS)
#
# Se puede lanzar las veces que haga falta: cada vez borra a ana y al cliente proxy antes
# de añadirlos.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in radius proxy cliente; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p4-radius.clab.yml" >&2
        exit 1
    fi
done

PASS=abc123.
SECRETO=Secreto.NAS.2026
RAD=/etc/freeradius/3.0

# reiniciar_radius   para FreeRADIUS (también si está en modo depuración) y lo arranca como servicio
reiniciar_radius() {
    docker exec radius sh -c "pkill -x freeradius || true; sleep 1; freeradius -C >/dev/null && service freeradius start" \
        | sed 's/^/  radius: /'
}

if hasta 1; then
    titulo 1 "FreeRADIUS con un usuario"
    # la línea de ana y la vacía que la sigue
    docker exec radius sed -i '/^ana\t/{N;d}' $RAD/mods-config/files/authorize
    docker exec radius sed -i "1i ana\tCleartext-Password := \"$PASS\"\n" $RAD/mods-config/files/authorize
    echo "  radius: ana en users"
fi

if hasta 2; then
    titulo 2 "el proxy, cliente de RADIUS"
    docker exec radius perl -0pi -e 's/\n+client proxy \{.*?\n\}\n/\n/s' $RAD/clients.conf
    docker exec -i radius sh -c "cat >> $RAD/clients.conf" << FIN

client proxy {
	ipaddr = 10.43.0.1
	secret = $SECRETO
	shortname = proxy
}
FIN
    echo "  radius: cliente proxy en clients.conf"
    if ! hasta 3; then reiniciar_radius; fi
fi

if hasta 3; then
    titulo 3 "Squid autentica contra RADIUS"
    docker exec proxy sh -c "cd /etc/squid && printf 'server 10.43.0.10\nsecret $SECRETO\n' > radius.conf &&
        chown root:proxy radius.conf && chmod 640 radius.conf"
    docker exec -i proxy sh -c 'cat > /etc/squid/conf.d/radius.conf' << 'FIN'
auth_param basic program /usr/lib/squid/basic_radius_auth -f /etc/squid/radius.conf
auth_param basic realm Proxy Bastionado ISC
acl autenticados proxy_auth REQUIRED
http_access allow autenticados
FIN
    docker exec proxy sh -c "squid -k parse 2>/dev/null && (service squid stop >/dev/null 2>&1 || true) && service squid start" \
        | sed 's/^/  proxy: /'
    docker exec radius sed -i 's/^\tshortname = proxy$/&\n\trequire_message_authenticator = no/' $RAD/clients.conf
    echo "  radius: require_message_authenticator = no para proxy"
    if ! hasta 5; then reiniciar_radius; fi
fi

if hasta 5; then
    titulo 5 "contraseñas como resumen en el servidor"
    HASH=$(docker exec radius openssl passwd -6 "$PASS")
    docker exec radius sed -i "1s|.*|ana\tCrypt-Password := \"$HASH\"|" $RAD/mods-config/files/authorize
    echo "  radius: ana con Crypt-Password"
    reiniciar_radius
fi

# comprobar "descripción" NODO "órdenes"
comprobar() {
    if docker exec "$2" sh -c "$3" >/dev/null 2>&1; then echo "  OK     $1"; else echo "  FALLA  $1"; fi
}

CURL="curl -s -o /dev/null -w %{http_code} -x http://proxy:3128 --max-time 20"

echo
echo "== Comprobación =="
sleep 1
if hasta 2; then
    comprobar "proxy: radtest con el secreto da Access-Accept (paso 2)" proxy \
        "radtest ana $PASS radius 0 $SECRETO | grep -q Access-Accept"
    comprobar "cliente: no es un NAS, el servidor no contesta (paso 2)" cliente \
        "! radtest ana $PASS radius 0 $SECRETO"
fi
if hasta 3; then
    comprobar "cliente: sin credenciales, 407 (paso 3)" cliente \
        "[ \$($CURL http://example.com) = 407 ]"
    comprobar "cliente: ana con la contraseña mala, 407 (paso 3)" cliente \
        "[ \$($CURL -U ana:malo http://example.com) = 407 ]"
    comprobar "cliente: ana con su contraseña navega, 200 (paso 3; necesita Internet)" cliente \
        "[ \$($CURL -U ana:$PASS http://example.com) = 200 ]"
    comprobar "proxy: access.log registra a ana (paso 3)" proxy \
        "grep -q ' ana ' /var/log/squid/access.log"
fi
if hasta 5; then
    comprobar "radius: ana con Crypt-Password (paso 5)" radius \
        "head -1 $RAD/users | grep -q 'Crypt-Password := \"\\\$6\\\$'"
fi
echo
echo "Hecho."
