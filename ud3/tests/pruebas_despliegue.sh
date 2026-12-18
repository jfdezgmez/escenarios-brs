#!/bin/bash
# Pruebas de despliegue real de la UD3 (las ejecuta GitHub Actions; también se pueden lanzar a mano).
#
#   1. p1-criptografia-firma: eva captura lo que alice envía a bob con nc (en claro sí lo lee,
#      cifrado no), configurar-todo.sh, lanzado dos veces, deja los pasos 1 a 10 hechos, y un
#      PDF firmado y alterado no valida.
#   2. p2-certificados: configurar-todo.sh, lanzado dos veces, deja la CA, el certificado
#      y nginx funcionando; el cliente confía por nombre y rechaza la IP, y el HTTPS se ve
#      desde el equipo en 127.0.0.1:8443 con el nombre www.bastionado.localhost. Con la misma
#      CA, la intranet pide certificado de cliente, también desde el equipo (por SNI en el 8443).
#   3. p3-kerberos: SSH con tique y sin contraseña; sin tique no entra; sin preautenticación hay AS-REP.
#   4. p4-radius: Squid pide credenciales y las valida en FreeRADIUS; el secreto descifra la captura.
#   5. p5-tacacs: SSH con pam_tacplus, pedro sin autorización y la cuenta de emergencia con el servidor caído.
#   6. p6-wifi (opcional): PEAP contra FreeRADIUS con eapol_test; el cliente que valida el certificado
#      rechaza el RADIUS falso y el que no lo valida le entrega el reto MSCHAPv2; EAP-TLS acepta el
#      certificado de ana y rechaza uno no firmado por la CA; aircrack-ng rompe la frase débil y no la larga.
#
# Cada práctica ejecuta su configurar-todo.sh dos veces: su comprobación final (OK/FALLA) cuenta como prueba.
#
# Cada práctica se copia a una carpeta temporal: las carpetas trabajo/ del repositorio no se tocan.
#
# Uso (desde ud3/):  sudo -E tests/pruebas_despliegue.sh
# Requisitos: Docker, Containerlab y la imagen ghcr.io/jfdezgmez/bastionado-ud3:latest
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

desplegar() {
    if (cd "$1" && $CLAB deploy -t "$2" --reconfigure >"$TMP/deploy.log" 2>&1); then
        ok "despliegue de $2"
        grep -E "Failed to execute" "$TMP/deploy.log" | sed 's/^/          aviso: /' | cut -c1-160
        return 0
    else
        falla "despliegue de $2"; tail -20 "$TMP/deploy.log"; return 1
    fi
}
destruir() { (cd "$1" && $CLAB destroy -t "$2" --cleanup >/dev/null 2>&1); }

# copiar_practica NOMBRE   copia la práctica a $TMP/NOMBRE con las carpetas trabajo/ vacías
copiar_practica() {
    tar -C "$RAIZ/practicas" --exclude='trabajo/*/*' -cf - "$1" | tar -C "$TMP" -xf -
}

# configurar_todo CARPETA "descripción"   ejecuta el configurar-todo.sh de una práctica
configurar_todo() {
    if (cd "$1" && ./configurar-todo.sh >"$TMP/configurar.log" 2>&1); then
        ok "configurar-todo.sh: $2"
    else
        falla "configurar-todo.sh: $2"; tail -20 "$TMP/configurar.log"
    fi
    if grep -q FALLA "$TMP/configurar.log"; then
        falla "configurar-todo.sh: $2 (su comprobación final)"; grep FALLA "$TMP/configurar.log"
    fi
}

todos_en_marcha() {
    local topo=$1 n
    for n in $(python3 -c "import yaml,sys; print(' '.join(yaml.safe_load(open(sys.argv[1]))['topology']['nodes']))" "$topo"); do
        [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" = true ] || return 1
    done
}

# eva_captura FICHERO_ALICE TEXTO   alice envía el fichero a bob con nc mientras eva captura;
# éxito si TEXTO aparece en lo que capturó eva.
# Captura con tshark, que se para solo (-a duration), y no con «timeout tcpdump»: con
# Docker rootless en Ubuntu/Mint, el perfil de AppArmor del anfitrión para tcpdump se
# aplica dentro del contenedor y no deja que le lleguen señales (timeout no lo para).
eva_captura() {
    docker exec eva sh -c "tshark -q -i eth0 -f 'tcp port 5000' -a duration:8 -w /tmp/eva.pcap 2>/dev/null" &
    local pid=$!
    sleep 2
    docker exec -d bob sh -c "nc -l 5000 > /tmp/recibido"
    sleep 1
    docker exec alice sh -c "cd /trabajo && nc -N bob 5000 < $1"
    wait $pid
    docker exec eva grep -aq "$2" /tmp/eva.pcap
}

# ---------------------------------------------------------------------------
echo "== 1. p1-criptografia-firma =="
copiar_practica p1-criptografia-firma
P0=$TMP/p1-criptografia-firma
if desplegar "$P0" p1-criptografia-firma.clab.yml; then
    check "todos los nodos en marcha" todos_en_marcha "$P0/p1-criptografia-firma.clab.yml"
    check "alice llega a bob por su nombre" docker exec alice ping -c1 -W2 bob
    configurar_todo "$P0" "primera ejecución"
    configurar_todo "$P0" "segunda ejecución (se puede repetir)"
    check "la red reenvía a eva: lee la carta en claro (paso 1)" eva_captura carta.txt "puente romano"
    check_no "eva no lee la carta cifrada (paso 2)" eva_captura carta.enc "puente romano"
    check "la carta cifrada empieza por Salted__ (paso 2)" eva_captura carta.enc "Salted__"
    check "las claves privadas van cifradas (paso 4)" \
        docker exec bob grep -q "BEGIN ENCRYPTED PRIVATE KEY" /trabajo/bob_private.pem
    check_no "RSA no cifra más de 245 bytes (paso 5)" docker exec alice sh -c \
        "head -c 246 /dev/zero > /tmp/t && openssl pkeyutl -encrypt -pubin -inkey /trabajo/bob_public.pem -in /tmp/t -out /tmp/t.enc"
    check_no "una carta alterada no verifica la firma (paso 7)" docker exec bob sh -c \
        "cd /trabajo && sed s/4815/4816/ para_bob.txt > /tmp/c.txt && openssl dgst -sha256 -verify alice_public.pem -signature para_bob.sig /tmp/c.txt"
    check "bob: contrato-firmado-bob.pdf tiene dos firmas válidas (paso 10)" docker exec bob sh -c \
        "cd /trabajo && pdfsig contrato-firmado-bob.pdf 2>/dev/null | grep -c 'Signature is Valid' | grep -qx 2"
    check_no "un PDF firmado y alterado no valida (paso 9)" docker exec alice sh -c \
        "cd /trabajo && sed s/1.250/9.250/ contrato-firmado.pdf > /tmp/m.pdf && pyhanko sign validate --trust alice.crt --trust-replace /tmp/m.pdf"
fi
destruir "$P0" p1-criptografia-firma.clab.yml

# ---------------------------------------------------------------------------
echo "== 2. p2-certificados =="
copiar_practica p2-certificados
P12=$TMP/p2-certificados
if desplegar "$P12" p2-certificados.clab.yml; then
    check "todos los nodos en marcha" todos_en_marcha "$P12/p2-certificados.clab.yml"
    check "www sale a Internet por la gestión (paso 6)" docker exec www sh -c \
        "timeout 10 openssl s_client -connect github.com:443 </dev/null 2>/dev/null | grep -q 'Verify return code: 0'"
    configurar_todo "$P12" "primera ejecución (nginx arranca)"
    configurar_todo "$P12" "segunda ejecución (nginx se recarga)"
    check "el certificado tiene subjectAltName con los dos nombres (paso 3)" docker exec www sh -c \
        "openssl x509 -in /trabajo/www.bastionado.isc.crt -noout -ext subjectAltName | grep -q 'DNS:www.bastionado.isc, DNS:www.bastionado.localhost'"
    check "cliente: confía en https://www.bastionado.isc (paso 4)" docker exec cliente curl -sf https://www.bastionado.isc
    check_no "cliente: por IP se rechaza (paso 4)" docker exec cliente curl -sf https://10.32.0.80
    check "HTTP redirige a HTTPS (paso 4)" docker exec cliente sh -c \
        "curl -sI http://www.bastionado.isc | grep -q '301 Moved Permanently'"
    check_no "equipo: sin la CA, el navegador no confiaría (paso 5)" \
        curl -sf --resolve www.bastionado.localhost:8443:127.0.0.1 https://www.bastionado.localhost:8443
    check "equipo: con la CA, https://www.bastionado.localhost:8443 (paso 5)" \
        curl -sf --cacert "$P12/trabajo/ca/CA.pem" --resolve www.bastionado.localhost:8443:127.0.0.1 https://www.bastionado.localhost:8443
    check "el PKCS#12 contiene la clave y dos certificados (paso 6)" docker exec www sh -c \
        "openssl pkcs12 -in /trabajo/www.bastionado.isc.p12 -passin pass:abc123. -info -noout 2>&1 | grep -c 'Certificate bag' | grep -qx 2"
    check_no "cliente: no llega a la intranet directamente (paso 7)" docker exec cliente ping -c1 -W2 10.32.1.80
    check "la misma CA firma el certificado de la intranet y el de Ana (pasos 8 y 9)" docker exec ca sh -c \
        "cd /trabajo && openssl verify -CAfile CA.pem intranet.bastionado.isc.crt ana.crt"
    check "equipo: sin certificado de cliente, 403 en la intranet por 127.0.0.1:8443 (paso 11)" sh -c \
        "test \$(curl -s -o /dev/null -w '%{http_code}' --cacert '$P12/trabajo/ca/CA.pem' -u ana:abc123. \
            --resolve intranet.bastionado.localhost:8443:127.0.0.1 https://intranet.bastionado.localhost:8443) = 403"
    check "cliente: un certificado autofirmado da 400 (paso 10)" docker exec cliente sh -c \
        "openssl req -x509 -newkey rsa:2048 -noenc -keyout /tmp/f.key -subj /CN=falso -out /tmp/f.crt 2>/dev/null &&
         test \$(curl -s -o /dev/null -w '%{http_code}' --cert /tmp/f.crt --key /tmp/f.key https://intranet.bastionado.isc) = 400"
fi
destruir "$P12" p2-certificados.clab.yml

# probar PRACTICA "comprobaciones"   despliega, configura dos veces, ejecuta la función de comprobaciones y destruye
probar() {
    local p=$1 f=$2 dir
    copiar_practica "$p"
    dir=$TMP/$p
    if desplegar "$dir" "$p.clab.yml"; then
        check "todos los nodos en marcha" todos_en_marcha "$dir/$p.clab.yml"
        configurar_todo "$dir" "primera ejecución"
        configurar_todo "$dir" "segunda ejecución (se puede repetir)"
        "$f" "$dir"
    fi
    destruir "$dir" "$p.clab.yml"
}


# ---------------------------------------------------------------------------
echo "== 3. p3-kerberos =="
p3() {
    check "cliente: tras ssh tiene el tique de host/servidor (paso 4)" docker exec cliente sh -c \
        "ssh -o BatchMode=yes ana@servidor.bastionado.isc true && klist | grep -q host/servidor.bastionado.isc"
    check "servidor: con delegación ana tiene un TGT (paso 5)" docker exec cliente sh -c \
        "ssh -o BatchMode=yes -o GSSAPIDelegateCredentials=yes ana@servidor.bastionado.isc klist | grep -q krbtgt/BASTIONADO.ISC"
    check "kdc: ana requiere preautenticación (paso 2)" docker exec kdc sh -c \
        "kadmin.local -q 'getprinc ana' | grep -q REQUIRES_PRE_AUTH"
    check_no "cliente: sin tique no entra (paso 4)" docker exec cliente sh -c \
        "kdestroy && ssh -o BatchMode=yes ana@servidor.bastionado.isc true"
}
probar p3-kerberos p3

# ---------------------------------------------------------------------------
echo "== 4. p4-radius =="
p4() {
    check "proxy: otro secreto no recibe respuesta (paso 2)" docker exec proxy sh -c \
        "! radtest ana abc123. radius 0 otrosecreto"
    check "equipo: el proxy publicado en 127.0.0.1:3128 pide credenciales (paso 4)" sh -c \
        "test \$(curl -s -o /dev/null -w '%{http_code}' -x http://127.0.0.1:3128 http://example.com) = 407"
    check "radius: con el secreto, tshark descifra la contraseña (paso 2)" docker exec radius sh -c \
        "(timeout 8 tshark -i lo -f 'udp port 1812' -w /tmp/r.pcap 2>/dev/null &) ; sleep 3;
         radtest ana abc123. localhost 0 testing123 >/dev/null; sleep 6;
         tshark -r /tmp/r.pcap -o radius.shared_secret:testing123 -V 2>/dev/null | grep -q 'User-Password: abc123.'"
}
probar p4-radius p4

# ---------------------------------------------------------------------------
echo "== 5. p5-tacacs =="
p5() {
    check "tacacs: el registro tiene la autorización denegada de pedro (paso 4)" docker exec tacacs sh -c \
        "grep -q 'pedro.*operadores.*deny' /var/log/tac_plus-ng/*.log"
    check "equipo: con otro secreto, Protocol error (paso 1)" docker exec equipo sh -c \
        "tacc -T -u ana -p abc123. -s tacacs -k otro -r 10.44.0.100 -S shell -P ssh -y pts/0 | grep -q 'Protocol error'"
    docker exec tacacs pkill -x tac_plus-ng
    docker exec admin sh -c "printf '#!/bin/sh\necho abc123.\n' > /tmp/c && chmod 700 /tmp/c"
    check "admin: servidor caído, emergencia entra (paso 5)" docker exec admin sh -c \
        "setsid env SSH_ASKPASS=/tmp/c SSH_ASKPASS_REQUIRE=force ssh -o StrictHostKeyChecking=accept-new \
            -o PreferredAuthentications=password -o NumberOfPasswordPrompts=1 emergencia@equipo true"
    check_no "admin: servidor caído, ana no entra (paso 5)" docker exec admin sh -c \
        "setsid env SSH_ASKPASS=/tmp/c SSH_ASKPASS_REQUIRE=force ssh -o PreferredAuthentications=password \
            -o NumberOfPasswordPrompts=1 ana@equipo true"
}
probar p5-tacacs p5

# ---------------------------------------------------------------------------
echo "== 6. p6-wifi (opcional) =="
# Reinicia freeradius -X en el impostor y deja su registro limpio.
impostor_limpio() {
    docker exec impostor sh -c "pkill -x freeradius 2>/dev/null; sleep 1; nohup freeradius -X > /trabajo/impostor.log 2>&1 &"
    sleep 5
}
p6() {
    EAP="eapol_test -s Secreto.NAS.2026"
    check "ap: PEAP validando contra radius, SUCCESS (paso 1)" docker exec ap sh -c \
        "$EAP -c /trabajo/peap.conf -a 10.45.0.10 | grep -q '^SUCCESS'"
    # Sin validar el certificado, el RADIUS falso obtiene el reto y la respuesta MSCHAPv2 de ana.
    impostor_limpio
    docker exec ap sh -c "$EAP -c /trabajo/peap-sinvalidar.conf -a 10.45.0.20 >/dev/null 2>&1 || true"; sleep 1
    check "impostor: sin validar, el RADIUS falso capta el reto de ana (paso 2)" docker exec impostor sh -c \
        "grep -q 'Creating challenge hash with username: ana' /trabajo/impostor.log"
    # Validando, el cliente rechaza el certificado del falso y este no llega a MSCHAPv2.
    impostor_limpio
    check_no "ap: validando, rechaza el RADIUS falso (paso 2)" docker exec ap sh -c \
        "$EAP -c /trabajo/peap.conf -a 10.45.0.20 | grep -q '^SUCCESS'"
    check_no "impostor: validando, no ve el reto de ana (paso 2)" docker exec impostor sh -c \
        "grep -q 'Creating challenge hash with username: ana' /trabajo/impostor.log"
    check "ap: EAP-TLS con el certificado de ana, SUCCESS (paso 3)" docker exec ap sh -c \
        "$EAP -c /trabajo/eaptls.conf -a 10.45.0.10 | grep -q '^SUCCESS'"
    check_no "ap: EAP-TLS con un certificado no firmado por la CA, FAILURE (paso 3)" docker exec ap sh -c \
        "$EAP -c /trabajo/eaptls-falsa.conf -a 10.45.0.10 | grep -q '^SUCCESS'"
    check "atacante: aircrack-ng rompe la frase débil del diccionario (paso 4)" docker exec atacante sh -c \
        "cd /trabajo && aircrack-ng -w diccionario.txt captura.pcap 2>&1 | grep -q 'KEY FOUND'"
    check_no "atacante: aircrack-ng no rompe la frase larga (paso 4)" docker exec atacante sh -c \
        "cd /trabajo && aircrack-ng -w diccionario.txt fuerte.pcap 2>&1 | grep -q 'KEY FOUND'"
}
probar p6-wifi p6

rm -rf "$TMP"
echo
if [ "$fallos" -gt 0 ]; then echo "RESULTADO: $fallos pruebas fallidas"; exit 1; fi
echo "RESULTADO: todas las pruebas correctas"
