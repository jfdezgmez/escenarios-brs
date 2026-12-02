#!/bin/bash
# Prepara la sesión del usuario para usar Containerlab con Docker en modo rootless
# (Docker sin root, como en los equipos del instituto).
#
# En modo rootless, el socket de Docker no está en /var/run/docker.sock sino en
# /run/user/<uid>/docker.sock, distinto para cada usuario. El comando docker lo
# encuentra por su "contexto", pero Containerlab no usa los contextos: solo la variable
# DOCKER_HOST. Este script:
#   1. añade DOCKER_HOST a ~/.profile, calculada con el uid de cada usuario al iniciar sesión;
#   2. deja docker en el contexto "default", que usa esa misma variable;
#   3. indica el socket a la extensión Containerlab de VS Code;
#   4. comprueba que Containerlab se puede usar.
#
# Uso (una vez por usuario; se puede repetir sin problema):
#   ./preparar-equipo.sh
# Después, cerrad la sesión y volved a entrar.
set -euo pipefail

SOCKET="/run/user/$(id -u)/docker.sock"
MARCA="# escenarios-brs: Docker rootless"

if [ ! -S "$SOCKET" ]; then
    if [ -S /var/run/docker.sock ]; then
        echo "Docker no está en modo rootless en este equipo (usa /var/run/docker.sock)."
        echo "No hay nada que preparar."
        exit 0
    fi
    echo "ERROR: no encuentro el socket de Docker ($SOCKET ni /var/run/docker.sock)." >&2
    echo "¿Está Docker instalado y arrancado? En modo rootless: systemctl --user start docker" >&2
    exit 1
fi
echo "Docker rootless: socket $SOCKET"

# 1. DOCKER_HOST en ~/.profile (lo lee la sesión gráfica: terminales y VS Code lo heredan)
if grep -qF "$MARCA" ~/.profile 2>/dev/null; then
    echo "  ~/.profile ya estaba preparado"
else
    cat >>~/.profile <<EOF

$MARCA (añadido por preparar-equipo.sh)
# Containerlab no usa los contextos de Docker, solo DOCKER_HOST. La ruta depende del uid.
if [ -z "\$DOCKER_HOST" ] && [ -S "/run/user/\$(id -u)/docker.sock" ]; then
    export DOCKER_HOST="unix:///run/user/\$(id -u)/docker.sock"
fi
EOF
    echo "  añadido DOCKER_HOST a ~/.profile"
fi
export DOCKER_HOST="unix://$SOCKET"

# 2. Contexto de docker: con DOCKER_HOST definida, otro contexto provoca un aviso en cada comando
if [ "$(env -u DOCKER_HOST docker context show 2>/dev/null)" != default ]; then
    docker context use default >/dev/null 2>&1
    echo "  docker pasa al contexto default (usa DOCKER_HOST)"
fi

# 3. Extensión Containerlab de VS Code: su propio cliente de Docker no lee DOCKER_HOST
AJUSTES=~/.config/Code/User/settings.json
if [ -d ~/.config/Code ] || command -v code >/dev/null; then
    mkdir -p "$(dirname "$AJUSTES")"
    [ -s "$AJUSTES" ] || echo '{}' >"$AJUSTES"
    if python3 - "$AJUSTES" "$SOCKET" <<'EOF' 2>/dev/null; then
import json, sys
ruta, socket = sys.argv[1], sys.argv[2]
with open(ruta) as f:
    ajustes = json.load(f)
ajustes["containerlab.dockerSocketPath"] = socket
with open(ruta, "w") as f:
    json.dump(ajustes, f, indent=4, ensure_ascii=False)
    f.write("\n")
EOF
        echo "  VS Code: containerlab.dockerSocketPath = $SOCKET"
    else
        echo "  VS Code: no puedo modificar $AJUSTES (¿tiene comentarios?). Añade a mano:"
        echo "      \"containerlab.dockerSocketPath\": \"$SOCKET\","
    fi
fi

# 4. Comprobaciones
echo
if ! command -v containerlab >/dev/null; then
    echo "FALLA: Containerlab no está instalado."
    exit 1
fi
if getent group clab_admins >/dev/null && ! id -nG "$(id -un)" | tr ' ' '\n' | grep -qx clab_admins; then
    echo "FALLA: tu usuario no está en el grupo clab_admins; sin él, Containerlab necesita sudo."
    exit 1
fi
if containerlab inspect --all >/dev/null 2>&1; then
    echo "OK: Containerlab conecta con Docker."
else
    echo "FALLA: Containerlab no conecta con Docker. Salida de 'containerlab inspect --all':"
    containerlab inspect --all || true
    exit 1
fi

echo
echo "Hecho. Cierra la sesión y vuelve a entrar para que VS Code y las terminales nuevas lo apliquen."
echo "Mientras tanto, en una terminal ya abierta:"
echo "  export DOCKER_HOST=unix://$SOCKET"
echo "Lanza containerlab sin sudo: sudo borra DOCKER_HOST y vuelve el error del socket."
