#!/bin/bash
# Práctica 1 · Criptografía y firma digital: genera de una vez los ficheros de los pasos 1 a 10.
#
# ÚLTIMO RECURSO, para recuperar el punto en que estabas si perdiste tus ficheros.
# Usa los comandos del README con la contraseña abc123. escrita en la orden (-pass,
# -passin, -passout, --passfile) en vez de pedirla, y copia los ficheros de un equipo a otro
# directamente (sin nc: Eva no ve nada).
#
# Uso (desde esta carpeta, con el laboratorio desplegado):
#   ./configurar-todo.sh        todos los pasos
#   ./configurar-todo.sh 5      solo hasta el paso 5
#
# Se puede lanzar las veces que haga falta. Si ya existe una clave privada, la guarda
# como .copia antes de crear la nueva.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in alice bob eva; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p1-criptografia-firma.clab.yml" >&2
        exit 1
    fi
done

PASS=abc123.

# en NODO "órdenes"   ejecuta las órdenes en /trabajo del nodo
en() { docker exec "$1" sh -c "cd /trabajo && $2"; }

# copiar ORIGEN DESTINO FICHERO   copia /trabajo/FICHERO de un nodo a otro
copiar() {
    docker exec "$1" cat "/trabajo/$3" | docker exec -i "$2" sh -c "cat > '/trabajo/$3'"
    echo "  $3: $1 -> $2"
}

# apartar NODO FICHERO   si el fichero existe, lo guarda como FICHERO.copia
apartar() { en "$1" "if [ -e '$2' ]; then mv -f '$2' '$2.copia'; echo '  $1: $2 guardada como $2.copia'; fi"; }

if hasta 1; then
    titulo 1 "carta en claro"
    printf 'Querido Bob:\nNos vemos a las 6 en el puente romano.\nAlice\n' |
        docker exec -i alice sh -c 'cat > /trabajo/carta.txt'
    copiar alice bob carta.txt
fi

if hasta 2; then
    titulo 2 "cifrado simétrico"
    en alice "openssl enc -aes-256-cbc -pbkdf2 -pass pass:$PASS -in carta.txt -out carta.enc"
    copiar alice bob carta.enc
    en bob "openssl enc -aes-256-cbc -pbkdf2 -d -pass pass:$PASS -in carta.enc -out carta_descifrada.txt"
    echo "  bob: carta_descifrada.txt"
fi

if hasta 3; then
    titulo 3 "codificación Base64"
    en alice "openssl enc -base64 -in carta.txt -out carta.b64"
    copiar alice bob carta.b64
fi

if hasta 4; then
    titulo 4 "par de claves de Bob"
    apartar bob bob_private.pem
    en bob "openssl genrsa -aes256 -passout pass:$PASS -out bob_private.pem 2048"
    en bob "openssl rsa -in bob_private.pem -passin pass:$PASS -pubout -out bob_public.pem"
    copiar bob alice bob_public.pem
fi

if hasta 5; then
    titulo 5 "cifrado con la clave pública de Bob"
    printf 'Querido Bob:\nEl documento que esperas está en la taquilla 23. La combinación es 4815.\nAlice\n' |
        docker exec -i alice sh -c 'cat > /trabajo/para_bob.txt'
    en alice "openssl pkeyutl -encrypt -pubin -inkey bob_public.pem -in para_bob.txt -out para_bob.enc"
    copiar alice bob para_bob.enc
    en bob "openssl pkeyutl -decrypt -inkey bob_private.pem -passin pass:$PASS -in para_bob.enc -out para_bob.txt"
    echo "  bob: para_bob.txt"
fi

if hasta 6; then
    titulo 6 "cifrado híbrido"
    en alice "cp /usr/share/common-licenses/GPL-3 informe.txt && openssl rand -hex 32 > clave_sesion.txt"
    en alice "openssl enc -aes-256-cbc -pbkdf2 -pass file:clave_sesion.txt -in informe.txt -out informe.enc"
    en alice "openssl pkeyutl -encrypt -pubin -inkey bob_public.pem -in clave_sesion.txt -out clave_sesion.enc"
    copiar alice bob informe.enc
    copiar alice bob clave_sesion.enc
    en bob "openssl pkeyutl -decrypt -inkey bob_private.pem -passin pass:$PASS -in clave_sesion.enc -out clave_sesion.txt"
    en bob "openssl enc -aes-256-cbc -pbkdf2 -d -pass file:clave_sesion.txt -in informe.enc -out informe.txt"
    echo "  bob: informe.txt"
fi

if hasta 7; then
    titulo 7 "firma digital"
    apartar alice alice_private.pem
    en alice "openssl genrsa -aes256 -passout pass:$PASS -out alice_private.pem 2048"
    en alice "openssl rsa -in alice_private.pem -passin pass:$PASS -pubout -out alice_public.pem"
    copiar alice bob alice_public.pem
    en alice "openssl dgst -sha256 -sign alice_private.pem -passin pass:$PASS -out para_bob.sig para_bob.txt"
    copiar alice bob para_bob.sig
fi

# El fichero de contraseña que lee pyHanko (--passfile), fuera de /trabajo
for n in alice bob; do docker exec "$n" sh -c "echo '$PASS' > /tmp/pass-p12 && chmod 600 /tmp/pass-p12"; done

if hasta 8; then
    titulo 8 "el contrato y el certificado de firma"
    en alice "lab-pdf contrato.pdf 'Contrato de mantenimiento' \
        'Alice García contrata a Redes Norte S.L. el mantenimiento de los equipos del aula.' \
        'Duración: un año desde la firma.' 'Importe: 1.250 euros'" | sed 's/^/  alice: /'
    en alice "openssl req -x509 -new -key alice_private.pem -passin pass:$PASS -sha256 -days 365 \
        -subj '/C=ES/O=Bastionado ISC/CN=Alice Garcia/emailAddress=alice@bastionado.isc' \
        -addext 'basicConstraints=critical,CA:FALSE' \
        -addext 'keyUsage=critical,digitalSignature,nonRepudiation' -out alice.crt"
    en alice "openssl pkcs12 -export -inkey alice_private.pem -passin pass:$PASS -in alice.crt -name 'Alice Garcia' \
        -passout pass:$PASS -out alice.p12"
    echo "  alice: alice.crt y alice.p12"
fi

if hasta 9; then
    titulo 9 "firmar el PDF con pyHanko"
    en alice "pyhanko sign addsig --field 1/340,600,560,680/Firma_Alice \
        --reason 'Conforme con el contrato' --location 'Santiago de Compostela' \
        pkcs12 --passfile /tmp/pass-p12 contrato.pdf contrato-firmado.pdf alice.p12"
    echo "  alice: contrato-firmado.pdf"
fi

if hasta 10; then
    titulo 10 "Bob valida el contrato y lo firma"
    copiar alice bob contrato-firmado.pdf
    copiar alice bob alice.crt
    en bob "openssl req -x509 -new -key bob_private.pem -passin pass:$PASS -sha256 -days 365 \
        -subj '/C=ES/O=Bastionado ISC/CN=Bob Martinez/emailAddress=bob@bastionado.isc' \
        -addext 'basicConstraints=critical,CA:FALSE' \
        -addext 'keyUsage=critical,digitalSignature,nonRepudiation' -out bob.crt"
    en bob "openssl pkcs12 -export -inkey bob_private.pem -passin pass:$PASS -in bob.crt -name 'Bob Martinez' \
        -passout pass:$PASS -out bob.p12"
    en bob "pyhanko sign addsig --field 1/340,500,560,580/Firma_Bob --reason 'Recibido y conforme' \
        pkcs12 --passfile /tmp/pass-p12 contrato-firmado.pdf contrato-firmado-bob.pdf bob.p12"
    echo "  bob: bob.crt, bob.p12 y contrato-firmado-bob.pdf"
fi

# comprobar "descripción" NODO "órdenes"
comprobar() {
    if en "$2" "$3" >/dev/null 2>&1; then echo "  OK     $1"; else echo "  FALLA  $1"; fi
}

echo
echo "== Comprobación =="
hasta 2 && comprobar "bob descifra la carta (paso 2)" bob "cmp -s carta.txt carta_descifrada.txt"
hasta 5 && comprobar "bob descifra para_bob.enc (paso 5)" bob "grep -q 4815 para_bob.txt"
if hasta 6; then
    a=$(en alice "sha256sum < informe.txt")
    comprobar "el informe descifrado es idéntico (paso 6)" bob "[ \"\$(sha256sum < informe.txt)\" = '$a' ]"
fi
hasta 7 && comprobar "la firma de Alice se verifica (paso 7)" bob \
    "openssl dgst -sha256 -verify alice_public.pem -signature para_bob.sig para_bob.txt"
hasta 9 && comprobar "alice: el PDF firmado es válido (paso 9)" alice \
    "pdfsig contrato-firmado.pdf 2>/dev/null | grep -q 'Signature is Valid'"
hasta 10 && comprobar "bob: confiando en alice.crt y bob.crt, las dos firmas son válidas (paso 10)" bob \
    "test \$(pyhanko sign validate --pretty-print --trust alice.crt --trust bob.crt --trust-replace contrato-firmado-bob.pdf 2>/dev/null | grep -c 'judged VALID') = 2"
echo
echo "Hecho. Los ficheros están en trabajo/alice y trabajo/bob."
