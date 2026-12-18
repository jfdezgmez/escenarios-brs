#!/bin/bash
# Práctica 6 · Redes inalámbricas: aplica de una vez los pasos 1 a 4.
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio y FreeRADIUS vuelve a estar sin configurar). Usa los comandos y
# ficheros del README. Los servidores RADIUS quedan en modo depuración (freeradius -X), en
# segundo plano, escribiendo en /trabajo/radius.log y /trabajo/impostor.log.
#
# Uso (desde esta carpeta, con el laboratorio desplegado):
#   ./configurar-todo.sh        todos los pasos
#   ./configurar-todo.sh 2      solo hasta el paso 2 (el RADIUS falso)
#
# Se puede lanzar las veces que haga falta: cada paso rehace su configuración.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in radius impostor ap atacante; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p6-wifi.clab.yml" >&2
        exit 1
    fi
done

PASS=abc123.
SECRETO=Secreto.NAS.2026
RAD=/etc/freeradius/3.0

# Configura el módulo eap de FreeRADIUS en un nodo para que use los certificados de /trabajo.
# NODO  FICHERO_CLAVE  FICHERO_CERT  FICHERO_CA  TIPO(peap|falso)
configurar_eap() {
    docker exec "$1" sh -c "cd $RAD &&
        sed -i 's/^\tdefault_eap_type = md5/\tdefault_eap_type = peap/' mods-available/eap &&
        sed -i 's#private_key_password = whatever#private_key_password = $PASS#' mods-available/eap &&
        sed -i 's#private_key_file = /etc/ssl/private/ssl-cert-snakeoil.key#private_key_file = /trabajo/$2#' mods-available/eap &&
        sed -i 's#certificate_file = /etc/ssl/certs/ssl-cert-snakeoil.pem#certificate_file = /trabajo/$3#' mods-available/eap &&
        sed -i 's#ca_file = /etc/ssl/certs/ca-certificates.crt#ca_file = /trabajo/$4#' mods-available/eap"
}

# Da de alta el punto de acceso (ap) como cliente RADIUS del nodo indicado.
alta_ap() {
    docker exec "$1" sh -c "perl -0pi -e 's/\n+client ap \{.*?\n\}\n/\n/s' $RAD/clients.conf"
    docker exec -i "$1" sh -c "cat >> $RAD/clients.conf" << FIN

client ap {
	ipaddr = 10.45.0.1
	secret = $SECRETO
	shortname = ap
}
FIN
}

# Arranca freeradius -X en segundo plano en el nodo, con el registro en /trabajo/LOG.
arrancar_radius() {
    docker exec "$1" sh -c "pkill -x freeradius 2>/dev/null; sleep 1
        nohup freeradius -X > /trabajo/$2 2>&1 &
        sleep 6; grep -q 'Ready to process' /trabajo/$2" \
        || { echo "  ERROR: $1 no arrancó; mira /trabajo/$2" >&2; return 1; }
    echo "  $1: freeradius -X en marcha (/trabajo/$2)"
}

# copiar NODO_ORIGEN FICHERO NODO_DESTINO   copia un fichero entre nodos por el equipo
copiar() { docker exec "$1" cat "/trabajo/$2" | docker exec -i "$3" sh -c "cat > /trabajo/$2"; }

if hasta 1; then
    titulo 1 "servidor RADIUS con PEAP y primer acceso 802.1X"
    docker exec radius sh -c "cd /trabajo &&
        openssl req -x509 -newkey rsa:2048 -keyout CA.key -out CA.pem -days 3650 -passout pass:$PASS -subj '/O=Bastionado ISC/CN=Bastionado Wifi CA' 2>/dev/null &&
        openssl req -newkey rsa:2048 -keyout server.key -out server.csr -passout pass:$PASS -subj '/O=Bastionado ISC/CN=radius.bastionado.isc' -addext 'subjectAltName=DNS:radius.bastionado.isc' 2>/dev/null &&
        openssl x509 -req -in server.csr -CA CA.pem -CAkey CA.key -passin pass:$PASS -CAcreateserial -days 825 -copy_extensions copy -out server.pem 2>/dev/null &&
        chgrp ssl-cert server.key server.pem CA.pem && chmod 640 server.key && chmod 644 server.pem CA.pem"
    echo "  radius: CA y certificado de servidor en /trabajo"
    configurar_eap radius server.key server.pem CA.pem peap
    docker exec radius sh -c "sed -i '/^ana\t/d' $RAD/mods-config/files/authorize
        sed -i '1i ana\tCleartext-Password := \"$PASS\"' $RAD/mods-config/files/authorize"
    alta_ap radius
    echo "  radius: ana en users y el ap en clients.conf"
    arrancar_radius radius radius.log
    docker exec -i ap sh -c "cat > /trabajo/peap.conf" << FIN
network={
	ssid="bastionado-corp"
	key_mgmt=WPA-EAP
	eap=PEAP
	identity="ana"
	password="$PASS"
	ca_cert="/trabajo/CA.pem"
	phase2="auth=MSCHAPV2"
	domain_suffix_match="radius.bastionado.isc"
}
FIN
    copiar radius CA.pem ap
    echo "  ap: peap.conf y CA.pem del servidor"
fi

if hasta 2; then
    titulo 2 "el RADIUS falso y por qué validar el certificado"
    docker exec impostor sh -c "cd /trabajo &&
        openssl req -x509 -newkey rsa:2048 -keyout falso.key -out falso.pem -days 825 -passout pass:$PASS -subj '/O=Red Falsa/CN=radius.bastionado.isc' -addext 'subjectAltName=DNS:radius.bastionado.isc' 2>/dev/null &&
        chgrp ssl-cert falso.key falso.pem && chmod 640 falso.key && chmod 644 falso.pem"
    echo "  impostor: certificado autofirmado en /trabajo"
    configurar_eap impostor falso.key falso.pem falso.pem falso
    alta_ap impostor
    arrancar_radius impostor impostor.log
    docker exec -i ap sh -c "cat > /trabajo/peap-sinvalidar.conf" << FIN
network={
	ssid="bastionado-corp"
	key_mgmt=WPA-EAP
	eap=PEAP
	identity="ana"
	password="$PASS"
	phase2="auth=MSCHAPV2"
}
FIN
    echo "  ap: peap-sinvalidar.conf (sin ca_cert)"
fi

if hasta 3; then
    titulo 3 "EAP-TLS con certificado de cliente"
    docker exec radius sh -c "cd /trabajo &&
        openssl req -newkey rsa:2048 -keyout ana.key -out ana.csr -passout pass:$PASS -subj '/O=Bastionado ISC/CN=ana' 2>/dev/null &&
        printf 'extendedKeyUsage=clientAuth\n' > ext.cnf &&
        openssl x509 -req -in ana.csr -CA CA.pem -CAkey CA.key -passin pass:$PASS -CAcreateserial -days 825 -extfile ext.cnf -out ana.crt 2>/dev/null"
    echo "  radius: certificado de cliente de ana firmado por la CA"
    copiar radius ana.key ap
    copiar radius ana.crt ap
    docker exec -i ap sh -c "cat > /trabajo/eaptls.conf" << FIN
network={
	ssid="bastionado-corp"
	key_mgmt=WPA-EAP
	eap=TLS
	identity="ana"
	ca_cert="/trabajo/CA.pem"
	client_cert="/trabajo/ana.crt"
	private_key="/trabajo/ana.key"
	private_key_passwd="$PASS"
	domain_suffix_match="radius.bastionado.isc"
}
FIN
    docker exec ap sh -c "cd /trabajo &&
        openssl req -x509 -newkey rsa:2048 -keyout falsa.key -out falsa.crt -days 825 -noenc -subj '/O=Impostora/CN=ana' -addext 'extendedKeyUsage=clientAuth' 2>/dev/null"
    docker exec -i ap sh -c "cat > /trabajo/eaptls-falsa.conf" << FIN
network={
	ssid="bastionado-corp"
	key_mgmt=WPA-EAP
	eap=TLS
	identity="ana"
	ca_cert="/trabajo/CA.pem"
	client_cert="/trabajo/falsa.crt"
	private_key="/trabajo/falsa.key"
	domain_suffix_match="radius.bastionado.isc"
}
FIN
    echo "  ap: eaptls.conf y eaptls-falsa.conf (certificado no firmado por la CA)"
fi

if hasta 4; then
    titulo 4 "WPA2-PSK: romper el handshake sin conexión"
    docker exec atacante sh -c "cd /trabajo &&
        lab-wpa-captura bastionado-casa 'familia2024' captura.pcap &&
        lab-wpa-captura bastionado-casa 'mko0-Nji9-bhu8-vfr4' fuerte.pcap &&
        printf '12345678\nadmin123\nfamilia2024\ncontrasena\nverano2023\n' > diccionario.txt"
    echo "  atacante: captura.pcap (frase débil), fuerte.pcap (frase larga) y diccionario.txt"
fi

# comprobar "descripción" NODO "órdenes"
comprobar() {
    if docker exec "$2" sh -c "$3" >/dev/null 2>&1; then echo "  OK     $1"; else echo "  FALLA  $1"; fi
}
eapol() { echo "eapol_test -c /trabajo/$1 -a $2 -s $SECRETO"; }

echo
echo "== Comprobación =="
sleep 1
if hasta 1; then
    comprobar "ap: PEAP contra radius, validando, SUCCESS (paso 1)" ap \
        "$(eapol peap.conf 10.45.0.10) | grep -q '^SUCCESS'"
fi
reiniciar_impostor() {
    docker exec impostor sh -c "pkill -x freeradius 2>/dev/null; sleep 1
        nohup freeradius -X > /trabajo/impostor.log 2>&1 &"; sleep 5
}
if hasta 2; then
    reiniciar_impostor
    docker exec ap sh -c "$(eapol peap-sinvalidar.conf 10.45.0.20) >/dev/null 2>&1 || true"; sleep 1
    comprobar "impostor: sin validar, el RADIUS falso captura el reto de ana (paso 2)" impostor \
        "grep -q 'Creating challenge hash with username: ana' /trabajo/impostor.log"
    reiniciar_impostor
    docker exec ap sh -c "$(eapol peap.conf 10.45.0.20) >/dev/null 2>&1 || true"; sleep 1
    comprobar "ap: validando, el cliente rechaza el RADIUS falso (paso 2)" ap \
        "! $(eapol peap.conf 10.45.0.20) | grep -q '^SUCCESS'"
    comprobar "impostor: validando, no llega al reto MSCHAPv2 (paso 2)" impostor \
        "! grep -q 'Creating challenge hash with username: ana' /trabajo/impostor.log"
fi
if hasta 3; then
    comprobar "ap: EAP-TLS con el certificado de ana, SUCCESS (paso 3)" ap \
        "$(eapol eaptls.conf 10.45.0.10) | grep -q '^SUCCESS'"
    comprobar "ap: EAP-TLS con un certificado no firmado por la CA, FAILURE (paso 3)" ap \
        "! $(eapol eaptls-falsa.conf 10.45.0.10) | grep -q '^SUCCESS'"
fi
if hasta 4; then
    comprobar "atacante: aircrack-ng rompe la frase débil del diccionario (paso 4)" atacante \
        "cd /trabajo && aircrack-ng -w diccionario.txt captura.pcap 2>&1 | grep -q 'KEY FOUND'"
    comprobar "atacante: aircrack-ng no rompe la frase larga (paso 4)" atacante \
        "cd /trabajo && ! aircrack-ng -w diccionario.txt fuerte.pcap 2>&1 | grep -q 'KEY FOUND'"
fi
echo
echo "Hecho."
