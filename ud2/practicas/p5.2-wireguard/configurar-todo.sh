#!/bin/bash
# Práctica 5.2 · WireGuard: configura de una vez el servidor (RD-204) y el cliente (adm1)
# de los pasos 1 a 4, con wg-quick (apartado 4.1).
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio sin exportar la del Mikrotik).
#
# Uso (desde esta carpeta, con el laboratorio desplegado y RD-204 ya arrancado):
#   ./configurar-todo.sh        todos los pasos: termina con adm1 conectado a la VPN
#   ./configurar-todo.sh 3      solo hasta el paso 3: servidor listo, cliente sin conectar
#
# Se puede lanzar las veces que haga falta. Si adm1 ya tiene claves en wireguard/adm1, se
# reutilizan; si no, se generan. Un wireguardclient.conf anterior se guarda como .conf.copia.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in rd204 adm1 dir1 gateway; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p5.2-wireguard.clab.yml" >&2
        exit 1
    fi
done

# --- Acceso al Mikrotik por SSH (admin/admin) sin que pregunte nada ---------------------
# Se entra por el puerto SSH que cada Mikrotik publica en 127.0.0.1 (ports: del .clab.yml).
# La contraseña la entrega SSH_ASKPASS. No se guarda la clave del equipo: cambia en cada despliegue.
RD204=2204      # puerto SSH de RD-204 en tu equipo (ports: del .clab.yml)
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

# Una clave de WireGuard son 44 caracteres en base64
clave_valida() { [[ $1 =~ ^[A-Za-z0-9+/]{43}=$ ]]; }

# -----------------------------------------------------------------------------------------
if hasta 1; then
    titulo 1 "servidor WireGuard en RD-204"
    ros_esperar "$RD204" rd204
    ros_aplicar "$RD204" rd204 <<'EOF'
# Si la interfaz ya existe se conserva (y con ella la clave del servidor)
:if ([:len [/interface wireguard find where name="wg-empresa"]] = 0) do={ /interface wireguard add name=wg-empresa listen-port=51820 }
/interface wireguard set [find where name="wg-empresa"] listen-port=51820
/ip address remove [find where interface="wg-empresa"]
/ip address add address=10.10.10.204/24 interface=wg-empresa
EOF
fi

if hasta 2; then
    titulo 2 "claves del cliente y alta del peer"
    docker exec adm1 bash -ec '
        cd /etc/wireguard
        umask 077
        if [ ! -s privatekey ]; then wg genkey > privatekey; echo "  claves de adm1 generadas"; fi
        wg pubkey < privatekey > publickey'
    CLAVE_ADM1=$(docker exec adm1 cat /etc/wireguard/publickey)
    clave_valida "$CLAVE_ADM1" || { echo "ERROR: clave pública de adm1 no válida: $CLAVE_ADM1" >&2; exit 1; }
    echo "  clave pública de adm1: $CLAVE_ADM1"
    ros_aplicar "$RD204" rd204 <<EOF
/interface wireguard peers remove [find where interface="wg-empresa"]
/interface wireguard peers add interface=wg-empresa public-key="$CLAVE_ADM1" allowed-address=10.10.10.111/32 comment="adm1"
EOF
fi

if hasta 3; then
    titulo 3 "firewall y NAT en el servidor"
    ros_aplicar "$RD204" rd204 <<'EOF'
/ip firewall filter remove [find where comment="Allow WireGuard"]
/ip firewall filter add chain=input action=accept protocol=udp dst-port=51820 comment="Allow WireGuard"
/ip firewall nat remove [find where comment="WG NAT"]
/ip firewall nat add chain=srcnat action=masquerade out-interface=ether2 comment="WG NAT"
EOF
fi

if hasta 4; then
    titulo 4 "conexión del cliente con wg-quick"
    CLAVE_RD204=$(ros "$RD204" ':put [/interface wireguard get [find where name="wg-empresa"] public-key]' | tr -d '\r\n')
    clave_valida "$CLAVE_RD204" || { echo "ERROR: no se pudo leer la clave pública de RD-204: $CLAVE_RD204" >&2; exit 1; }
    echo "  clave pública de RD-204: $CLAVE_RD204"
    docker exec -i adm1 bash -e -o pipefail <<EOF
cd /etc/wireguard
umask 077
# Baja el túnel si estaba levantado (con wg-quick o a mano, como en el apartado 4.2)
wg-quick down wireguardclient >/dev/null 2>&1 || ip link del wireguardclient 2>/dev/null || true
[ -f wireguardclient.conf ] && cp wireguardclient.conf wireguardclient.conf.copia
cat > wireguardclient.conf <<CONF
[Interface]
PrivateKey = \$(cat privatekey)
Address = 10.10.10.111/32

[Peer]
PublicKey = $CLAVE_RD204
Endpoint = 192.168.122.204:51820
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
CONF
chmod 600 wireguardclient.conf
echo "  wg-quick up wireguardclient"
wg-quick up wireguardclient 2>&1 | sed "s/^/    /"
EOF

    echo
    echo "== Comprobación (pruebas del paso 5) =="
    conectado=no
    for _ in $(seq 1 10); do
        if docker exec adm1 ping -c1 -W2 192.168.111.112 >/dev/null 2>&1; then conectado=si; break; fi
        sleep 2
    done
    if [ "$conectado" = si ]; then
        echo "  OK     adm1 llega a dir1 por la VPN"
    else
        echo "  FALLA  adm1 no llega a dir1. Revisa 'wg show' en adm1 (¿hay latest handshake?)"
    fi
    if docker exec adm1 curl -s -m5 http://192.168.111.112 >/dev/null; then
        echo "  OK     adm1 abre la web de dir1"
    else
        echo "  FALLA  adm1 abre la web de dir1"
    fi
fi

echo
echo "Hecho. Las claves y wireguardclient.conf quedan en wireguard/adm1. El disco de RD-204"
echo "se borra al destruir: exporta su configuración con  ssh -p 2204 admin@localhost /export > rd204-mio.rsc"
