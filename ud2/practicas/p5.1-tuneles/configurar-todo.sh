#!/bin/bash
# Práctica 5.1 · Túneles: configura de una vez el túnel L2TP de los pasos 1 a 4 en RD-204 y RA-203.
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio sin exportarla).
#
# Uso (desde esta carpeta, con el laboratorio desplegado y los dos Mikrotik ya arrancados):
#   ./configurar-todo.sh        todos los pasos: termina con L2TP/IPsec
#   ./configurar-todo.sh 3      solo hasta el paso 3: túnel L2TP sin cifrar y con ruta de vuelta
#
# Se puede lanzar las veces que haga falta: antes de crear cada elemento (pool, perfil,
# secret, cliente) borra el que hubiera con el mismo nombre.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in ra203 rd204 adm1 dir1; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p5.1-tuneles.clab.yml" >&2
        exit 1
    fi
done

# --- Acceso a los Mikrotik por SSH (admin/admin) sin que pregunte nada --------------------
# Se entra por el puerto SSH que cada Mikrotik publica en 127.0.0.1 (ports: del .clab.yml).
# La contraseña la entrega SSH_ASKPASS. No se guarda la clave del equipo: cambia en cada despliegue.
RA203=2203      # puertos SSH de los Mikrotik en tu equipo (ports: del .clab.yml)
RD204=2204
ASKPASS=$(mktemp)
trap 'rm -f "$ASKPASS"' EXIT
printf '#!/bin/sh\necho admin\n' >"$ASKPASS"
chmod 700 "$ASKPASS"
export SSH_ASKPASS=$ASKPASS SSH_ASKPASS_REQUIRE=force
SSH_OPCIONES=(-o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o LogLevel=ERROR
              -o ConnectTimeout=5 -o "PreferredAuthentications=password,keyboard-interactive")

# ros PUERTO 'comando'    ejecuta un comando de RouterOS
ros() { ssh -p "$1" "${SSH_OPCIONES[@]}" admin@127.0.0.1 "$2" </dev/null; }

# ros_esperar PUERTO NOMBRE    espera a que el Mikrotik acepte SSH (tarda 1-2 minutos en arrancar)
ros_esperar() {
    local i
    for i in $(seq 1 36); do
        ros "$1" ':put listo' 2>/dev/null | grep -q listo && return 0
        [ "$i" = 1 ] && echo "  esperando a que $2 acepte SSH..."
        sleep 5
    done
    echo "ERROR: $2 (SSH en 127.0.0.1:$1) no responde. ¿Ha terminado de arrancar? (docker logs -f $2)" >&2
    exit 1
}

# ros_aplicar PUERTO NOMBRE <<'EOF' ... EOF    sube los comandos como fichero .rsc y los importa
ros_aplicar() {
    local f salida
    f=$(mktemp)
    cat >"$f"
    scp -q -P "$1" "${SSH_OPCIONES[@]}" "$f" admin@127.0.0.1:configurar-todo.rsc
    rm -f "$f"
    salida=$(ros "$1" '/import file-name=configurar-todo.rsc' 2>&1 || true)
    ros "$1" '/file remove configurar-todo.rsc' >/dev/null 2>&1 || true
    if ! grep -q 'executed successfully' <<<"$salida"; then
        echo "ERROR al configurar $2. RouterOS ha respondido:" >&2
        echo "$salida" >&2
        exit 1
    fi
    echo "  $2 configurado"
}

# -----------------------------------------------------------------------------------------
if hasta 1; then
    titulo 1 "servidor L2TP en RD-204"
    ros_esperar "$RD204" rd204
    ros_aplicar "$RD204" rd204 <<'EOF'
# Borra lo que hubiera de un intento anterior (en este orden: cada elemento usa el siguiente)
/interface l2tp-server server set enabled=no default-profile=default-encryption
/ppp active remove [find where name="vpn"]
/ip route remove [find where dst-address=192.168.110.0/24 and !dynamic]
/ppp secret remove [find where name="vpn"]
/ppp profile remove [find where name="clientes"]
/ip pool remove [find where name="clientes-vpn"]

# 1.1 a 1.4
/ip pool add name=clientes-vpn ranges=192.168.200.10-192.168.200.20
/ppp profile add name=clientes local-address=192.168.120.204 remote-address=clientes-vpn dns-server=8.8.8.8
/ppp secret add name=vpn password=abc123. service=l2tp profile=clientes
/interface l2tp-server server set enabled=yes default-profile=clientes authentication=mschap2,mschap1 use-ipsec=no
EOF
fi

if hasta 2; then
    titulo 2 "cliente L2TP en RA-203"
    ros_esperar "$RA203" ra203
    ros_aplicar "$RA203" ra203 <<'EOF'
/interface l2tp-client remove [find where name="l2tp-vpn"]
/interface l2tp-client add name=l2tp-vpn connect-to=192.168.120.204 user=vpn password=abc123. add-default-route=yes profile=default disabled=no
EOF
fi

if hasta 3; then
    titulo 3 "DNS del cliente y ruta de vuelta"
    ros_aplicar "$RA203" ra203 <<'EOF'
/ip dns set servers=8.8.8.8
EOF
    # Opción B del README: la ruta hacia la LAN del cliente va en el secret
    ros_aplicar "$RD204" rd204 <<'EOF'
/ppp secret set [find where name="vpn"] routes="192.168.110.0/24"
EOF
    # La ruta se crea al conectarse: se reinicia el túnel
    ros_aplicar "$RA203" ra203 <<'EOF'
/interface l2tp-client disable [find where name="l2tp-vpn"]
:delay 2s
/interface l2tp-client enable [find where name="l2tp-vpn"]
EOF
fi

if hasta 4; then
    titulo 4 "L2TP/IPsec y autenticación solo con MS-CHAPv2"
    ros_aplicar "$RD204" rd204 <<'EOF'
/interface l2tp-server server set use-ipsec=required ipsec-secret=Otra-Clave-Larga-2026
/interface l2tp-server server set authentication=mschap2
EOF
    ros_aplicar "$RA203" ra203 <<'EOF'
/interface l2tp-client set [find where name="l2tp-vpn"] use-ipsec=yes ipsec-secret=Otra-Clave-Larga-2026
EOF
    echo "  La contraseña del secret sigue siendo abc123.: cámbiala tú en los dos routers (4.3)."
fi

if hasta 3; then
    echo
    echo "== Comprobación =="
    echo "  esperando a que el túnel se establezca..."
    conectado=no
    for _ in $(seq 1 20); do
        if docker exec adm1 ping -c1 -W2 192.168.111.112 >/dev/null 2>&1; then conectado=si; break; fi
        sleep 3
    done
    if [ "$conectado" = si ]; then
        echo "  OK     adm1 llega a dir1 a través del túnel"
    else
        echo "  FALLA  adm1 no llega a dir1. Revisa en RA-203: /interface l2tp-client monitor l2tp-vpn once"
    fi
fi

echo
echo "Hecho. El disco de los Mikrotik se borra al destruir: exporta la configuración con"
echo "  ssh -p 2204 admin@localhost /export > rd204-mio.rsc   (RA-203: -p 2203 y ra203-mio.rsc)"
