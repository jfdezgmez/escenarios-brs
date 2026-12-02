#!/bin/bash
# Práctica 2 · Firewall: aplica de una vez las reglas de los pasos 1 a 5.
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio sin guardar las reglas).
#
# Uso (desde esta carpeta, con el laboratorio desplegado y RDE ya arrancado):
#   ./configurar-todo.sh        todos los pasos
#   ./configurar-todo.sh 2      solo hasta el paso 2 (RL y RDI)
#
# Se puede lanzar las veces que haga falta: cada equipo empieza borrando sus reglas
# (iptables -F en Linux; en RDE, todo salvo la regla de gestión).
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in rl rdi adm1 www rde; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p2-firewall.clab.yml" >&2
        exit 1
    fi
done

# en NODO <<'EOF' ... EOF     ejecuta en el nodo los comandos que recibe
en() { docker exec -i "$1" bash -e; }

# --- Acceso al Mikrotik por SSH (admin/admin) sin que pregunte nada ---------------------
# Se entra por el puerto SSH que cada Mikrotik publica en 127.0.0.1 (ports: del .clab.yml).
# La contraseña la entrega SSH_ASKPASS. No se guarda la clave del equipo: cambia en cada despliegue.
RDE=2203        # puerto SSH de RDE en tu equipo (ports: del .clab.yml)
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
    titulo 1 "la puerta RL"
    en rl <<'EOF'
iptables -F; iptables -X; iptables -Z; iptables -t nat -F
iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -P OUTPUT DROP
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT
iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A INPUT   -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT  -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
# Entre redes internas
iptables -A FORWARD -i eth0 -s 192.168.110.0/24 -o eth1 -d 192.168.111.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth1 -s 192.168.111.0/24 -o eth0 -d 192.168.110.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth0 -s 192.168.110.0/24 -o eth2 -d 192.168.112.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth2 -s 192.168.112.0/24 -o eth0 -d 192.168.110.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth1 -s 192.168.111.0/24 -o eth2 -d 192.168.112.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth2 -s 192.168.112.0/24 -o eth1 -d 192.168.111.0/24 -m conntrack --ctstate NEW -j ACCEPT
# Hacia fuera: DNS público, web y ping
iptables -A FORWARD -p udp -o eth2 -d 8.8.8.8 --dport 53 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -p udp -o eth2 -d 8.8.4.4 --dport 53 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -p tcp -o eth2 -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -p icmp --icmp-type echo-request -o eth2 -m conntrack --ctstate NEW -j ACCEPT
# Gestión del propio RL
iptables -A INPUT -p icmp --icmp-type echo-request -s 192.168.0.0/16 -j ACCEPT
iptables -A INPUT -p tcp -i eth0 -s 192.168.110.111 --dport 22 -m conntrack --ctstate NEW -j ACCEPT
EOF
    echo "  rl configurado"
fi

if hasta 2; then
    titulo 2 "la puerta RDI"
    en rdi <<'EOF'
iptables -F; iptables -X; iptables -Z; iptables -t nat -F
iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -P OUTPUT DROP
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT
iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A INPUT   -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT  -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
# Red interna -> servidor www, solo web
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -d 192.168.120.121 -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
# Red interna -> Internet atravesando la DMZ: DNS público, web y ping
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -p udp -d 8.8.8.8 --dport 53 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -p udp -d 8.8.4.4 --dport 53 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -p icmp --icmp-type echo-request -m conntrack --ctstate NEW -j ACCEPT
# Gestión del propio RDI
iptables -A INPUT -p icmp --icmp-type echo-request -i eth0 -s 192.168.112.0/24 -j ACCEPT
iptables -A INPUT -p tcp -i eth0 -s 192.168.110.111 --dport 22 -m conntrack --ctstate NEW -j ACCEPT
EOF
    echo "  rdi configurado"
fi

if hasta 3; then
    titulo 3 "reglas de los hosts"
    for h in adm1 dir1 sat1 www; do
        en "$h" <<'EOF'
iptables -F; iptables -X; iptables -Z
iptables -P OUTPUT DROP
iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT
iptables -A INPUT  -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
iptables -A OUTPUT -p udp --dport 53 -d 8.8.8.8 -j ACCEPT
iptables -A OUTPUT -p udp --dport 53 -d 8.8.4.4 -j ACCEPT
iptables -A INPUT -p tcp --dport 22 -s 192.168.112.0/24 -m conntrack --ctstate NEW -j ACCEPT
EOF
        echo "  $h configurado"
    done
    # Solo en www: el servicio web debe aceptar conexiones
    docker exec www iptables -A INPUT -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
fi

if hasta 4; then
    titulo 4 "RDE (Mikrotik)"
    ros_esperar "$RDE" rde
    ros_aplicar "$RDE" rde <<'EOF'
# Deja el firewall como al desplegar (solo la regla de gestión) para no duplicar reglas
/ip firewall filter remove [find where !dynamic and comment!="GESTION Containerlab - no borrar"]
/ip firewall nat remove [find where comment="Publicar www"]
/ip firewall address-list remove [find where list="redes-internas" or list="dns-publicos"]

/ip firewall address-list
add list=redes-internas address=192.168.110.0/24
add list=redes-internas address=192.168.111.0/24
add list=redes-internas address=192.168.112.0/24
add list=dns-publicos address=8.8.8.8
add list=dns-publicos address=8.8.4.4

/ip firewall nat
add chain=dstnat in-interface=ether3 protocol=tcp dst-port=80,443 action=dst-nat to-addresses=192.168.120.121 comment="Publicar www"

/ip firewall filter
add chain=forward connection-state=established,related action=accept comment="TRAFICO ESTABLISHED RELATED"
add chain=forward src-address-list=redes-internas out-interface=ether3 protocol=tcp dst-port=80,443 connection-state=new action=accept comment="Internas -> web"
add chain=forward src-address-list=redes-internas out-interface=ether3 protocol=udp dst-port=53 dst-address-list=dns-publicos connection-state=new action=accept comment="Internas -> DNS publicos"
add chain=forward in-interface=ether3 dst-address=192.168.120.121 protocol=tcp dst-port=80,443 connection-state=new connection-nat-state=dstnat action=accept comment="Internet -> www"
add chain=forward action=drop comment="POLITICA forward DROP"
add chain=input connection-state=established,related action=accept comment="input ESTABLISHED RELATED"
add chain=input in-interface=ether3 protocol=udp src-port=53 src-address-list=dns-publicos action=accept comment="DNS entrante desde DNS publicos"
add chain=input action=drop comment="POLITICA input DROP"
EOF
fi

if hasta 5; then
    titulo 5 "persistencia de las reglas"
    for n in adm1 dir1 sat1 www rl rdi; do
        docker exec "$n" sh -c 'iptables-save > /etc/iptables/rules.v4'
        echo "  $n: reglas guardadas en persist/$n/rules.v4"
    done
    echo "  rde: su disco se borra al destruir. Exporta tu configuración con"
    echo "       ssh -p 2203 admin@localhost /ip firewall export   (ver paso 5 del README)"

    echo
    echo "== Comprobación (algunas pruebas del paso 6) =="
    comprueba() {   # comprueba "descripción" esperado(ok|bloqueado) comando...
        local desc=$1 esperado=$2 r=bloqueado
        shift 2
        "$@" >/dev/null 2>&1 && r=ok
        if [ "$r" = "$esperado" ]; then echo "  OK     $desc"; else echo "  FALLA  $desc"; fi
    }
    comprueba "adm2 abre la web de www"            ok        docker exec adm2 curl -s -m5 http://192.168.120.121
    comprueba "adm2 no llega al SSH de www"        bloqueado docker exec adm2 nc -z -w2 192.168.120.121 22
    comprueba "www no inicia conexiones a adm1"    bloqueado docker exec www curl -s -m3 http://192.168.110.111
    comprueba "Internet abre la web publicada"     ok        docker exec internet curl -s -m5 http://192.168.200.203
    comprueba "Internet no llega al SSH de RDE"    bloqueado docker exec internet nc -z -w2 192.168.200.203 22
fi

echo
echo "Hecho."
