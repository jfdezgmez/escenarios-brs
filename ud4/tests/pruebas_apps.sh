#!/bin/bash
# Pruebas de las aplicaciones de la UD4 (las ejecuta GitHub Actions; también se pueden lanzar a mano).
#
#   1. p1-totp: se construye y arranca sana; el cálculo a mano coincide con pyotp; un código
#      válido se acepta; la ventana se limita en el servidor; 5 fallos bloquean (429), y sin
#      cookie no hay bloqueo (lo que explica el README).
#   2. p2-biometria: se construye y arranca sana; las API responden con errores controlados
#      y el nombre de usuario se limpia antes de usarlo como fichero.
#
# No prueban el reconocimiento facial con caras reales: el repositorio no incluye fotos.
#
# Uso (desde ud4/):  tests/pruebas_apps.sh            ambas prácticas
#                    tests/pruebas_apps.sh p1-totp    solo una
# Requisitos: Docker con Compose, curl y python3. Deja las prácticas paradas al terminar.
set -uo pipefail

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
TMP=$(mktemp -d)
fallos=0
SOLO=${1:-}

ok()    { echo "  [OK]    $*"; }
falla() { echo "  [FALLA] $*"; fallos=$((fallos + 1)); }

# check "descripción" comando...    el comando debe tener éxito
check() {
    local desc=$1; shift
    if "$@" >/dev/null 2>&1; then ok "$desc"; else falla "$desc"; fi
}
# json URL CAMPO [opciones de curl]   imprime un campo de la respuesta JSON
json() {
    local url=$1 campo=$2; shift 2
    curl -s "$@" "$url" | python3 -c "import sys, json; print(json.load(sys.stdin).get('$campo'))"
}

levantar() {
    if (cd "$RAIZ/practicas/$1" && docker compose up -d --build >"$TMP/up.log" 2>&1); then
        ok "construcción y arranque de $1"
    else
        falla "construcción y arranque de $1"; tail -20 "$TMP/up.log"; return 1
    fi
    for _ in $(seq 1 30); do
        [ "$(docker inspect -f '{{.State.Health.Status}}' "$2" 2>/dev/null)" = healthy ] && { ok "$2 sano (HEALTHCHECK)"; return 0; }
        sleep 2
    done
    falla "$2 sano (HEALTHCHECK)"; docker logs "$2" 2>&1 | tail -20; return 1
}
parar() { (cd "$RAIZ/practicas/$1" && docker compose down >/dev/null 2>&1); }

# ---------------------------------------------------------------------------
if [ -z "$SOLO" ] || [ "$SOLO" = p1-totp ]; then
    echo "== 1. p1-totp =="
    U=http://localhost:5000
    CJ="$TMP/cookies"
    if levantar p1-totp totp_lab_container; then
        check "/health responde ok" sh -c "curl -sf $U/health | grep -q ok"
        curl -s -c "$CJ" -o /dev/null "$U/"
        estado=$(curl -s -b "$CJ" "$U/api/estado")
        check "el cálculo a mano coincide con pyotp" python3 -c "
import json, sys; d = json.loads(sys.argv[1]); sys.exit(d['otp'] != d['pyotp_check'])" "$estado"
        otp=$(json "$U/api/estado" otp -b "$CJ")
        check "un código válido se acepta" sh -c "curl -s -b '$CJ' -c '$CJ' -H 'Content-Type: application/json' \
            -d '{\"token\":\"$otp\",\"window\":1}' $U/api/verificar | grep -q '\"valido\":true'"
        check "la ventana se limita a TOTP_MAX_VENTANA" sh -c "curl -s -H 'Content-Type: application/json' \
            -d '{\"token\":\"123456\",\"window\":9}' $U/api/verificar | grep -q '\"window_usada\":2'"
        codigos=""
        for _ in 1 2 3 4 5 6; do
            codigos+=$(curl -s -o /dev/null -w "%{http_code} " -b "$CJ" -c "$CJ" -H 'Content-Type: application/json' \
                -d '{"token":"000000","window":1}' "$U/api/verificar")
        done
        check "5 fallos con cookie bloquean (200 x5 y 429)" test "$codigos" = "200 200 200 200 200 429 "
        codigos=""
        for _ in 1 2 3 4 5 6; do
            codigos+=$(curl -s -o /dev/null -w "%{http_code} " -H 'Content-Type: application/json' \
                -d '{"token":"000000","window":1}' "$U/api/verificar")
        done
        check "sin cookie no hay bloqueo (como explica el README)" test "$codigos" = "200 200 200 200 200 200 "
        check "la cookie de sesión contiene la semilla en claro" sh -c "
            C=\$(awk '\$6==\"session\"{print \$7}' '$CJ' | cut -d. -f1)
            docker exec totp_lab_container python -c \"import base64,sys; print(base64.urlsafe_b64decode(sys.argv[1] + '=='))\" \"\$C\" | grep -q totp_secret"
        check "cli.py arranca y sale con q" sh -c "printf 'q\n' | docker exec -i totp_lab_container python cli.py | grep -q 'Saliendo'"
    fi
    parar p1-totp
fi

# ---------------------------------------------------------------------------
if [ -z "$SOLO" ] || [ "$SOLO" = p2-biometria ]; then
    echo "== 2. p2-biometria =="
    U=http://localhost:5001
    if levantar p2-biometria biometria_container; then
        check "/health responde ok" sh -c "curl -sf $U/health | grep -q ok"
        check "/api/usuarios devuelve una lista" sh -c "curl -sf $U/api/usuarios | grep -q '\"usuarios\"'"
        check "registrar sin imagen: 400 controlado" sh -c "test \"\$(curl -s -o /dev/null -w '%{http_code}' \
            -H 'Content-Type: application/json' -d '{\"nombre\":\"prueba\"}' $U/api/registrar)\" = 400"
        check "imagen que no es base64: 400 controlado" sh -c "test \"\$(curl -s -o /dev/null -w '%{http_code}' \
            -H 'Content-Type: application/json' -d '{\"nombre\":\"prueba\",\"image\":\"x\"}' $U/api/registrar)\" = 400"
        check "nombre con ../ se limpia" docker exec biometria_container python -c "
import app, sys; r = app.ruta_usuario('../../etc/passwd'); sys.exit(r.stem != 'etcpasswd' or r.parent != app.USUARIOS_DIR)"
        check "una imagen sin caras no se registra" docker exec biometria_container python -c "
import cv2, numpy as np, base64, json, sys, urllib.request
ok, buf = cv2.imencode('.jpg', np.full((240, 320, 3), 200, np.uint8))
cuerpo = json.dumps({'nombre': 'prueba', 'image': base64.b64encode(buf).decode()}).encode()
r = urllib.request.urlopen(urllib.request.Request('http://localhost:5000/api/registrar', cuerpo, {'Content-Type': 'application/json'}))
sys.exit('0 rostros' not in r.read().decode())"
        # entrypoint.sh arranca como root, pero hace exec de la aplicación como appuser (uid 1000)
        check "el proceso de la aplicación no es root" sh -c "docker exec biometria_container grep '^Uid:' /proc/1/status | grep -qE '^Uid:\s+1000\s'"
    fi
    parar p2-biometria
fi

rm -rf "$TMP"
echo
if [ "$fallos" -gt 0 ]; then echo "RESULTADO: $fallos pruebas fallidas"; exit 1; fi
echo "RESULTADO: todas las pruebas correctas"
