#!/bin/bash
# Pruebas de despliegue real (las ejecuta GitHub Actions; también se pueden lanzar a mano).
#
#   1. p1-subnetting: el escenario se despliega y todos los nodos arrancan; su
#      configurar-todo.sh deja funcionando la batería de pings del paso 6.
#   2. p4-ipsec: IPsec host a host (transporte) y sitio a sitio (túnel) con las
#      configuraciones tal como aparecen en el README de la práctica, comprobando
#      que el tráfico viaja como ESP. Después, su configurar-todo.sh: escribe los
#      mismos ficheros que el README y deja el sitio a sitio funcionando.
#   3. Esqueleto de docs/disena-tu-escenario.md: switch con VLANs, router-on-a-stick,
#      DMZ, NAT y salida a Internet.
#
# Las prácticas con Mikrotik no se prueban: su imagen no se puede distribuir.
#
# Uso (desde ud2/):  sudo -E tests/pruebas_despliegue.sh
# Requisitos: Docker, Containerlab y la imagen ghcr.io/jfdezgmez/bastionado-debian:latest
set -uo pipefail

CLAB=${CLAB:-containerlab}
RAIZ=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
fallos=0

ok()    { echo "  [OK]    $*"; }
falla() { echo "  [FALLA] $*"; fallos=$((fallos + 1)); }

# check "descripción" comando...   -> el comando debe tener éxito (con 3 intentos)
check() {
    local desc=$1; shift
    for _ in 1 2 3; do "$@" >/dev/null 2>&1 && { ok "$desc"; return; }; sleep 2; done
    falla "$desc"
}
# check_no "descripción" comando...  -> el comando debe fallar
check_no() {
    local desc=$1; shift
    if "$@" >/dev/null 2>&1; then falla "$desc"; else ok "$desc"; fi
}
ping_ok() { docker exec "$1" ping -c2 -W2 "$2"; }

# Captura ESP en un nodo mientras otro hace ping; éxito si se ven paquetes ESP
esp_visto() {
    local nodo_captura=$1 ifc=$2 origen=$3 destino=$4
    # El timeout va fuera del contenedor: con Docker rootless en Ubuntu/Mint, el perfil de
    # AppArmor del anfitrión para tcpdump no deja que le lleguen señales desde dentro.
    # Si no ve ESP, tcpdump se queda en el nodo hasta destruirlo, pero la prueba sigue.
    timeout 10 docker exec "$nodo_captura" sh -c "tcpdump -l -c 2 -nni $ifc esp > /tmp/esp.txt 2>/dev/null" &
    local pid=$!
    sleep 1
    docker exec "$origen" ping -c4 -W1 "$destino" >/dev/null 2>&1
    wait $pid
    docker exec "$nodo_captura" grep -q ESP /tmp/esp.txt
}

desplegar() {
    if (cd "$1" && $CLAB deploy -t "$2" --reconfigure >"$TMP/deploy.log" 2>&1); then
        ok "despliegue de $2"
        grep -E "Failed to execute" "$TMP/deploy.log" | sed 's/^/          aviso: /' | cut -c1-160
        return 0
    else
        falla "despliegue de $2"; tail -20 "$TMP/deploy.log"; return 1
    fi
}
destruir()  { (cd "$1" && $CLAB destroy -t "$2" --cleanup >/dev/null 2>&1); }

# configurar_todo CARPETA "descripción"   ejecuta el configurar-todo.sh de una práctica
configurar_todo() {
    if (cd "$1" && ./configurar-todo.sh >"$TMP/configurar.log" 2>&1); then
        ok "configurar-todo.sh: $2"
    else
        falla "configurar-todo.sh: $2"; tail -20 "$TMP/configurar.log"
    fi
}

todos_en_marcha() {
    local topo=$1 n
    for n in $(python3 -c "import yaml,sys; print(' '.join(yaml.safe_load(open(sys.argv[1]))['topology']['nodes']))" "$topo"); do
        [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" = true ] || return 1
    done
}

# ---------------------------------------------------------------------------
echo "== 1. p1-subnetting =="
cp -r "$RAIZ/practicas/p1-subnetting" "$TMP/p1"
if desplegar "$TMP/p1" p1-subnetting.clab.yml; then
    check "todos los nodos en marcha" todos_en_marcha "$TMP/p1/p1-subnetting.clab.yml"
    check "sw-troncal tiene br0 con sus puertos" docker exec sw-troncal sh -c "bridge link | grep -c master | grep -qx 5"
    configurar_todo "$TMP/p1" "primera ejecución"
    configurar_todo "$TMP/p1" "segunda ejecución (se puede repetir)"
    for src in adm1 sat1 dir1 dmz1; do
        for dst in 10.10.10.100 10.10.10.148 10.10.10.165 10.10.10.202; do
            check "configurado: $src llega a $dst" ping_ok "$src" "$dst"
        done
    done
fi
destruir "$TMP/p1" p1-subnetting.clab.yml

# ---------------------------------------------------------------------------
echo "== 2. p4-ipsec =="
cp -r "$RAIZ/practicas/p4-ipsec" "$TMP/p4"
# Extrae del README los ficheros de left y genera los de right intercambiando los papeles
python3 - "$RAIZ/practicas/p4-ipsec/README.md" "$TMP/p4/swanctl" <<'EOF'
import re, sys, pathlib
readme, destino = sys.argv[1], pathlib.Path(sys.argv[2])
bloques = [b for b in re.findall(r"```\n(connections \{.*?)```", open(readme).read(), re.S)]
assert len(bloques) >= 2, "no se encuentran las configuraciones de swanctl en el README"
pares = [("192.168.22.11", "192.168.22.12"), ("santiago.lab", "madrid.lab"),
         ("10.1.0.0/24", "10.2.0.0/24"), ("left-right", "right-left"),
         ("santiago-madrid", "madrid-santiago")]
def espejo(t):
    for i, (a, b) in enumerate(pares):
        t = t.replace(a, f"@{i}A@").replace(b, a).replace(f"@{i}A@", b)
    return t
for nombre, bloque in (("host2host", bloques[0]), ("site2site", bloques[1])):
    (destino / "left" / f"{nombre}.conf.off").write_text(bloque)
    (destino / "right" / f"{nombre}.conf.off").write_text(espejo(bloque))
EOF
activar() { for l in left right; do cp "$TMP/p4/swanctl/$l/$1.conf.off" "$TMP/p4/swanctl/$l/$1.conf"; done; }
desactivar() { rm -f "$TMP"/p4/swanctl/*/"$1".conf; }

if desplegar "$TMP/p4" p4-ipsec.clab.yml; then
    check "sin IPsec: pc-left llega a pc-right" ping_ok pc-left 10.2.0.10

    activar host2host
    for n in left right; do docker exec "$n" lab-ipsec start >/dev/null 2>&1; done
    docker exec left ping -c2 -W2 192.168.22.12 >/dev/null 2>&1   # dispara la negociación
    check "host a host: left llega a right" ping_ok left 192.168.22.12
    check "host a host: SA en modo transporte" sh -c "docker exec right swanctl --list-sas | grep -q 'INSTALLED, TRANSPORT'"
    check "host a host: el ping viaja como ESP" esp_visto left eth0 left 192.168.22.12

    for n in left right; do docker exec "$n" lab-ipsec stop >/dev/null 2>&1; done
    desactivar host2host
    activar site2site
    for n in left right; do docker exec "$n" lab-ipsec start >/dev/null 2>&1; done
    docker exec pc-left ping -c2 -W2 10.2.0.10 >/dev/null 2>&1
    check "sitio a sitio: pc-left llega a pc-right" ping_ok pc-left 10.2.0.10
    check "sitio a sitio: web de pc-right" docker exec pc-left curl -sf -m5 http://10.2.0.10
    check "sitio a sitio: SA en modo túnel" sh -c "docker exec left swanctl --list-sas | grep -q 'INSTALLED, TUNNEL'"
    check "sitio a sitio: viaja como ESP por el enlace Internet" esp_visto left eth0 pc-left 10.2.0.10

    # configurar-todo.sh desde cero: los ficheros del README quedan en $TMP/readme para comparar
    for n in left right; do docker exec "$n" lab-ipsec stop >/dev/null 2>&1; done
    mkdir -p "$TMP/readme" && cp "$TMP"/p4/swanctl/left/*.conf.off "$TMP/readme/"
    rm -f "$TMP"/p4/swanctl/*/*.conf*
    configurar_todo "$TMP/p4" "primera ejecución"
    configurar_todo "$TMP/p4" "segunda ejecución (se puede repetir)"
    check "configurado: site2site.conf de left igual que en el README" \
        cmp "$TMP/p4/swanctl/left/site2site.conf" "$TMP/readme/site2site.conf.off"
    check "configurado: host2host de left igual que en el README (salvo el modo)" \
        sh -c "sed 's/mode = tunnel/mode = transport/' '$TMP/p4/swanctl/left/host2host.conf.off' | cmp - '$TMP/readme/host2host.conf.off'"
    check "configurado: pc-left abre la web de pc-right" docker exec pc-left curl -sf -m5 http://10.2.0.10
    check "configurado: viaja como ESP por el enlace Internet" esp_visto left eth0 pc-left 10.2.0.10
fi
destruir "$TMP/p4" p4-ipsec.clab.yml

# ---------------------------------------------------------------------------
echo "== 3. Esqueleto de docs/disena-tu-escenario.md =="
mkdir -p "$TMP/esq"/{persist,swanctl}/{fw-a,fw-b}
python3 - "$RAIZ/docs/disena-tu-escenario.md" "$TMP/esq/proyecto.clab.yml" <<'EOF'
import re, sys
texto = open(sys.argv[1]).read()
m = re.search(r"```yaml\n(name: proyecto\n.*?)```", texto, re.S)
assert m, "no se encuentra el esqueleto en el documento"
open(sys.argv[2], "w").write(m.group(1))
EOF
if desplegar "$TMP/esq" proyecto.clab.yml; then
    check "VLAN 10: pc-a1 llega a su puerta de enlace" ping_ok pc-a1 10.0.10.1
    check "entre VLAN: pc-a1 llega a srv-a1 (VLAN 20)" ping_ok pc-a1 10.0.20.10
    check "DMZ: pc-a1 abre la web de web-a" docker exec pc-a1 curl -sf -m5 http://10.0.99.10
    check "sede B sale a Internet (NAT)" ping_ok pc-b1 203.0.113.1
    check "las sedes se ven por sus IPs públicas" ping_ok pc-b1 203.0.113.10
    check_no "sin túnel, la sede B no llega a la LAN de la sede A" ping_ok pc-b1 10.0.10.10
    check "los switches con VLANs tienen vlan_filtering" docker exec sw-a sh -c "ip -d link show br0 | grep -q 'vlan_filtering 1'"
fi
destruir "$TMP/esq" proyecto.clab.yml

rm -rf "$TMP"
echo
if [ "$fallos" -gt 0 ]; then echo "RESULTADO: $fallos pruebas fallidas"; exit 1; fi
echo "RESULTADO: todas las pruebas correctas"
