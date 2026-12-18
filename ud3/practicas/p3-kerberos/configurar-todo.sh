#!/bin/bash
# Práctica 3 · Kerberos: aplica de una vez los pasos 1 a 4.
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio y Kerberos vuelve a estar sin configurar). Usa los comandos del
# README con las contraseñas en la orden (-pw, -P) y copia la keytab sin scp.
#
# Uso (desde esta carpeta, con el laboratorio desplegado):
#   ./configurar-todo.sh        todos los pasos
#   ./configurar-todo.sh 2      solo hasta el paso 2 (reino y principales, sin SSH)
#
# Se puede lanzar las veces que haga falta: cada vez crea el reino de cero (borra la base de
# datos del KDC) y deja una keytab nueva en el servidor.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in kdc servidor cliente; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p3-kerberos.clab.yml" >&2
        exit 1
    fi
done

PASS=abc123.
SERVICIO=host/servidor.bastionado.isc

if hasta 1; then
    titulo 1 "el reino"
    for n in kdc servidor cliente; do
        docker exec -i "$n" sh -c 'cat > /etc/krb5.conf' << 'FIN'
[libdefaults]
    default_realm = BASTIONADO.ISC
    rdns = false
    dns_lookup_kdc = false
    forwardable = true

[realms]
    BASTIONADO.ISC = {
        kdc = kdc.bastionado.isc
        admin_server = kdc.bastionado.isc
    }

[domain_realm]
    .bastionado.isc = BASTIONADO.ISC
    bastionado.isc = BASTIONADO.ISC
FIN
        echo "  $n: /etc/krb5.conf"
    done
    # Empezar de cero: parar los servicios y borrar la base de datos anterior
    docker exec kdc sh -c "service krb5-admin-server stop >/dev/null 2>&1 || true
        service krb5-kdc stop >/dev/null 2>&1 || true
        kdb5_util -P $PASS destroy -f >/dev/null 2>&1 || true
        rm -f /etc/krb5kdc/stash /var/lib/krb5kdc/principal*"
    docker exec kdc sed -i 's/EXAMPLE.COM/BASTIONADO.ISC/' /etc/krb5kdc/kdc.conf
    printf '%s\n%s\n' "$PASS" "$PASS" | docker exec -i kdc krb5_newrealm 2>&1 \
        | grep -E "^(Initializing|Starting)" | sed 's/^/  kdc: /'
fi

if hasta 2; then
    titulo 2 "los principales y la keytab"
    docker exec kdc kadmin.local -q "addprinc -pw $PASS ana" 2>&1 | grep created | sed 's/^/  kdc: /'
    docker exec kdc kadmin.local -q "addprinc -randkey $SERVICIO" 2>&1 | grep created | sed 's/^/  kdc: /'
    docker exec kdc sh -c "rm -f /root/servidor.keytab && kadmin.local -q 'ktadd -k /root/servidor.keytab $SERVICIO' >/dev/null"
    docker exec kdc cat /root/servidor.keytab | docker exec -i servidor sh -c 'cat > /etc/krb5.keytab'
    docker exec kdc rm /root/servidor.keytab
    echo "  servidor: /etc/krb5.keytab"
fi

if hasta 3; then
    titulo 3 "SSH con Kerberos"
    docker exec servidor chmod 600 /etc/krb5.keytab
    docker exec servidor sh -c "id ana >/dev/null 2>&1 || useradd -m -s /bin/bash ana"
    docker exec servidor sed -i 's/^#GSSAPIAuthentication no/GSSAPIAuthentication yes/' /etc/ssh/sshd_config
    docker exec servidor sh -c "sshd -t && service ssh restart" | sed 's/^/  servidor: /'
fi

if hasta 4; then
    titulo 4 "el tique"
    printf '%s\n' "$PASS" | docker exec -i cliente kinit ana >/dev/null
    docker exec cliente sh -c "klist | grep krbtgt" | sed 's/^/  cliente: /'
fi

# comprobar "descripción" NODO "órdenes"
comprobar() {
    if docker exec "$2" sh -c "$3" >/dev/null 2>&1; then echo "  OK     $1"; else echo "  FALLA  $1"; fi
}

SSH="ssh -o BatchMode=yes -o StrictHostKeyChecking=accept-new -o ConnectTimeout=5"

echo
echo "== Comprobación =="
if hasta 2; then
    comprobar "kdc: existen ana y $SERVICIO (paso 2)" kdc \
        "kadmin.local -q listprincs | grep -q ^ana@ && kadmin.local -q listprincs | grep -q ^$SERVICIO@"
    comprobar "servidor: la keytab tiene la clave del servidor (paso 2)" servidor \
        "klist -k /etc/krb5.keytab | grep -q $SERVICIO"
fi
if hasta 4; then
    comprobar "cliente: ana tiene un TGT (paso 4)" cliente "klist | grep -q krbtgt/BASTIONADO.ISC"
    comprobar "cliente: ana entra por SSH sin contraseña (paso 4)" cliente \
        "$SSH ana@servidor.bastionado.isc true"
    comprobar "cliente: por IP no entra (paso 4)" cliente "! $SSH ana@10.42.0.20 true"
fi
echo
echo "Hecho."
