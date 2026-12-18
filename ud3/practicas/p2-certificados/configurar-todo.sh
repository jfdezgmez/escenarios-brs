#!/bin/bash
# Práctica 2 · Certificados digitales: aplica de una vez los pasos 1 a 4 y 7 a 10 (y los
# ficheros del paso 6).
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio y nginx ya no tiene el sitio). Usa los comandos del README con
# la contraseña abc123. en la orden (-passin, -passout) y copia los ficheros entre equipos
# directamente, sin scp.
#
# Uso (desde esta carpeta, con el laboratorio desplegado):
#   ./configurar-todo.sh        todos los pasos
#   ./configurar-todo.sh 4      solo hasta el paso 4 (HTTPS en www, sin la intranet)
#
# Se puede lanzar las veces que haga falta. Las claves y certificados que ya existían se
# guardan como .copia antes de crear los nuevos.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in ca www intranet cliente; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p2-certificados.clab.yml" >&2
        exit 1
    fi
done

PASS=abc123.
DATOS="/C=ES/ST=Galicia/L=Santiago de Compostela/O=Bastionado ISC"

# en NODO "órdenes"   ejecuta las órdenes en /trabajo del nodo
en() { docker exec "$1" sh -c "cd /trabajo && $2"; }

# copiar ORIGEN DESTINO FICHERO   copia /trabajo/FICHERO de un nodo a otro
copiar() {
    docker exec "$1" cat "/trabajo/$3" | docker exec -i "$2" sh -c "cat > '/trabajo/$3'"
    echo "  $3: $1 -> $2"
}

# apartar NODO FICHERO...   los ficheros que existan se guardan como FICHERO.copia
apartar() {
    local nodo=$1 f
    shift
    for f in "$@"; do
        en "$nodo" "if [ -e '$f' ]; then mv -f '$f' '$f.copia'; echo '  $nodo: $f guardado como $f.copia'; fi"
    done
}

# sitio_intranet   escribe en www el sitio de la intranet que llega por la entrada estándar
# y aplica la configuración de nginx
sitio_intranet() {
    docker exec -i www sh -c 'cat > /etc/nginx/sites-available/intranet.bastionado.isc'
    docker exec www sh -c 'ln -sf /etc/nginx/sites-available/intranet.bastionado.isc /etc/nginx/sites-enabled/ &&
        nginx -t -q && nginx -s reload 2>/dev/null'
    sleep 1
    echo "  www: sitio de la intranet aplicado (nginx recargado)"
}

if hasta 1; then
    titulo 1 "autoridad de certificación"
    apartar ca CA.key CA.pem
    en ca "openssl genrsa -aes256 -passout pass:$PASS -out CA.key 4096"
    en ca "openssl req -x509 -new -key CA.key -passin pass:$PASS -sha256 -days 1825 \
        -subj '$DATOS/CN=CA Bastionado ISC' -addext 'keyUsage=critical,keyCertSign,cRLSign' -out CA.pem"
    echo "  ca: CA.key y CA.pem"
fi

if hasta 2; then
    titulo 2 "clave y petición del servidor"
    apartar www www.bastionado.isc.key www.bastionado.isc.csr
    en www "openssl genrsa -out www.bastionado.isc.key 2048"
    en www "openssl req -new -key www.bastionado.isc.key -subj '$DATOS/CN=www.bastionado.isc' -out www.bastionado.isc.csr"
    copiar www ca www.bastionado.isc.csr
fi

if hasta 3; then
    titulo 3 "la CA firma el certificado"
    printf '%s\n' "basicConstraints = CA:FALSE" \
        "keyUsage = critical, digitalSignature, keyEncipherment" \
        "extendedKeyUsage = serverAuth" \
        "subjectAltName = DNS:www.bastionado.isc, DNS:www.bastionado.localhost" |
        docker exec -i ca sh -c 'cat > /trabajo/www.ext'
    apartar ca www.bastionado.isc.crt
    en ca "openssl x509 -req -in www.bastionado.isc.csr -CA CA.pem -CAkey CA.key -passin pass:$PASS \
        -CAcreateserial -days 365 -sha256 -extfile www.ext -out www.bastionado.isc.crt"
    copiar ca www www.bastionado.isc.crt
    copiar ca www CA.pem
fi

if hasta 4; then
    titulo 4 "HTTPS con nginx"
    docker exec -i www sh -c 'cat > /etc/nginx/sites-available/www.bastionado.isc' << 'EOF'
# HTTP: todo se redirige a HTTPS
server {
    listen 80;
    server_name www.bastionado.isc www.bastionado.localhost;
    return 301 https://$host$request_uri;
}

# HTTPS con el certificado firmado por la CA
server {
    listen 443 ssl;
    server_name www.bastionado.isc www.bastionado.localhost;

    ssl_certificate     /trabajo/www.bastionado.isc.crt;
    ssl_certificate_key /trabajo/www.bastionado.isc.key;
    ssl_protocols       TLSv1.2 TLSv1.3;

    root /var/www/bastionado;
}
EOF
    docker exec www sh -c 'mkdir -p /var/www/bastionado &&
        echo "<h1>Bastionado ISC: conexión segura</h1>" > /var/www/bastionado/index.html &&
        ln -sf /etc/nginx/sites-available/www.bastionado.isc /etc/nginx/sites-enabled/ &&
        nginx -t -q'
    # Arranca nginx, o lo recarga si ya estaba en marcha
    if docker exec www pgrep -x nginx >/dev/null; then
        docker exec www nginx -s reload; echo "  www: nginx recargado"
    else
        docker exec www nginx; echo "  www: nginx arrancado"
    fi
    copiar ca cliente CA.pem
    en cliente "cp CA.pem /usr/local/share/ca-certificates/ca-bastionado.crt && update-ca-certificates >/dev/null"
    echo "  cliente: CA instalada en el almacén de confianza"
fi

if hasta 6; then
    titulo 6 "formatos PKCS#12 y DER"
    en www "openssl pkcs12 -export -name www.bastionado.isc -inkey www.bastionado.isc.key \
        -in www.bastionado.isc.crt -certfile CA.pem -passout pass:$PASS -out www.bastionado.isc.p12"
    en www "openssl x509 -in www.bastionado.isc.crt -outform DER -out www.bastionado.isc.der"
    echo "  www: www.bastionado.isc.p12 y www.bastionado.isc.der"
fi

if hasta 7; then
    titulo 7 "proxy inverso hacia la intranet por HTTP"
    sitio_intranet << 'FIN'
# Proxy inverso hacia la intranet (paso 7: solo HTTP)
upstream intranet {
    server 10.32.1.80:80;
}

server {
    listen 80;
    server_name intranet.bastionado.isc intranet.bastionado.localhost;

    location / {
        proxy_pass http://intranet;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $remote_addr;
    }
}
FIN
fi

if hasta 8; then
    titulo 8 "el certificado de la intranet y HTTPS"
    apartar www intranet.bastionado.isc.key intranet.bastionado.isc.csr
    en www "openssl genrsa -out intranet.bastionado.isc.key 2048"
    en www "openssl req -new -key intranet.bastionado.isc.key -subj '$DATOS/CN=intranet.bastionado.isc' \
        -out intranet.bastionado.isc.csr"
    copiar www ca intranet.bastionado.isc.csr
    printf '%s\n' "basicConstraints = CA:FALSE" \
        "keyUsage = critical, digitalSignature, keyEncipherment" \
        "extendedKeyUsage = serverAuth" \
        "subjectAltName = DNS:intranet.bastionado.isc, DNS:intranet.bastionado.localhost" |
        docker exec -i ca sh -c 'cat > /trabajo/intranet.ext'
    apartar ca intranet.bastionado.isc.crt
    en ca "openssl x509 -req -in intranet.bastionado.isc.csr -CA CA.pem -CAkey CA.key -passin pass:$PASS \
        -CAserial CA.srl -days 365 -sha256 -extfile intranet.ext -out intranet.bastionado.isc.crt"
    copiar ca www intranet.bastionado.isc.crt
    sitio_intranet << 'FIN'
# Proxy inverso hacia la intranet (paso 8: HTTPS)
upstream intranet {
    server 10.32.1.80:80;
}

# HTTP: todo se redirige a HTTPS
server {
    listen 80;
    server_name intranet.bastionado.isc intranet.bastionado.localhost;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    server_name intranet.bastionado.isc intranet.bastionado.localhost;

    ssl_certificate     /trabajo/intranet.bastionado.isc.crt;
    ssl_certificate_key /trabajo/intranet.bastionado.isc.key;
    ssl_protocols       TLSv1.2 TLSv1.3;

    location / {
        proxy_pass http://intranet;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $remote_addr;
    }
}
FIN
fi

if hasta 9; then
    titulo 9 "el certificado de cliente de Ana"
    apartar cliente ana.key ana.csr ana.p12
    en cliente "openssl genrsa -aes256 -passout pass:$PASS -out ana.key 2048"
    en cliente "openssl req -new -key ana.key -passin pass:$PASS \
        -subj '/C=ES/O=Bastionado ISC/CN=Ana Garcia/emailAddress=ana@bastionado.isc' -out ana.csr"
    copiar cliente ca ana.csr
    printf '%s\n' "basicConstraints = CA:FALSE" "keyUsage = critical, digitalSignature" \
        "extendedKeyUsage = clientAuth" | docker exec -i ca sh -c 'cat > /trabajo/cliente.ext'
    apartar ca ana.crt
    en ca "openssl x509 -req -in ana.csr -CA CA.pem -CAkey CA.key -passin pass:$PASS -CAserial CA.srl \
        -days 365 -sha256 -extfile cliente.ext -out ana.crt"
    copiar ca cliente ana.crt
    en cliente "openssl pkcs12 -export -inkey ana.key -passin pass:$PASS -in ana.crt -certfile CA.pem \
        -name 'Ana Garcia' -passout pass:$PASS -out ana.p12"
    echo "  cliente: ana.p12"
fi

if hasta 10; then
    titulo 10 "exigir el certificado de cliente"
    sitio_intranet << 'FIN'
# Proxy inverso hacia la intranet (paso 10: HTTPS y certificado de cliente)
upstream intranet {
    server 10.32.1.80:80;
}

# HTTP: todo se redirige a HTTPS
server {
    listen 80;
    server_name intranet.bastionado.isc intranet.bastionado.localhost;
    return 301 https://$host$request_uri;
}

server {
    listen 443 ssl;
    server_name intranet.bastionado.isc intranet.bastionado.localhost;

    ssl_certificate     /trabajo/intranet.bastionado.isc.crt;
    ssl_certificate_key /trabajo/intranet.bastionado.isc.key;
    ssl_protocols       TLSv1.2 TLSv1.3;

    # Certificado de cliente: debe estar firmado por esta CA
    ssl_client_certificate /trabajo/CA.pem;
    ssl_verify_client      optional;

    location / {
        # Sin un certificado válido, 403 antes de llegar a la intranet
        if ($ssl_client_verify != SUCCESS) {
            return 403 "Hace falta un certificado de cliente válido ($ssl_client_verify)\n";
        }
        proxy_pass http://intranet;
        proxy_set_header Host $host;
        proxy_set_header X-Forwarded-For $remote_addr;
        proxy_set_header X-SSL-Client-S-DN $ssl_client_s_dn;
    }
}
FIN
fi

# comprobar "descripción" NODO "órdenes"
comprobar() {
    if en "$2" "$3" >/dev/null 2>&1; then echo "  OK     $1"; else echo "  FALLA  $1"; fi
}

echo
echo "== Comprobación =="
hasta 3 && comprobar "el certificado de www lo firma la CA (paso 3)" ca \
    "openssl verify -CAfile CA.pem www.bastionado.isc.crt"
if hasta 4; then
    comprobar "cliente: https://www.bastionado.isc es de confianza (paso 4)" cliente \
        "curl -sf https://www.bastionado.isc | grep -q Bastionado"
    comprobar "cliente: por IP se rechaza, no está en el subjectAltName (paso 4)" cliente \
        "! curl -sf https://10.32.0.80"
    echo "  Navegador: importa trabajo/ca/CA.pem y entra en https://www.bastionado.localhost:8443"
fi
if [ "$HASTA" -ge 7 ] && [ "$HASTA" -lt 8 ]; then
    comprobar "cliente: la intranet por HTTP pide contraseña (paso 7)" cliente \
        "curl -s -u ana:$PASS http://intranet.bastionado.isc | grep -q 'Usuario: ana'"
fi
if [ "$HASTA" -ge 8 ] && [ "$HASTA" -lt 10 ]; then
    comprobar "cliente: la intranet por HTTPS (paso 8)" cliente \
        "curl -sf -u ana:$PASS https://intranet.bastionado.isc | grep -q 'Usuario: ana'"
fi
if hasta 10; then
    comprobar "cliente: sin certificado de cliente, 403 (paso 10)" cliente \
        "test \$(curl -s -o /dev/null -w '%{http_code}' https://intranet.bastionado.isc) = 403"
    comprobar "cliente: con certificado y contraseña, dentro (paso 10)" cliente \
        "curl -s --cert ana.crt --key ana.key --pass $PASS -u ana:$PASS https://intranet.bastionado.isc | grep -q 'CN=Ana Garcia'"
    comprobar "cliente: www sigue sin pedir certificado (paso 10)" cliente \
        "curl -sf https://www.bastionado.isc | grep -q Bastionado"
    echo "  Navegador: importa trabajo/cliente/ana.p12 y entra en https://intranet.bastionado.localhost:8443"
fi
echo
echo "Hecho."
