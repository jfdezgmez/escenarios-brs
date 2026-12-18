#!/bin/bash
# Práctica 5 · TACACS+: aplica de una vez los pasos 1 y 3.
#
# ÚLTIMO RECURSO, para recuperar el escenario si perdiste la configuración (por ejemplo,
# destruiste el laboratorio y tac_plus-ng y pam_tacplus vuelven a estar sin configurar).
# Usa los comandos y ficheros del README.
#
# Uso (desde esta carpeta, con el laboratorio desplegado):
#   ./configurar-todo.sh        todos los pasos
#   ./configurar-todo.sh 1      solo el servidor TACACS+
#
# Se puede lanzar las veces que haga falta: parte del /etc/pam.d/sshd original (sshd.orig)
# y guarda la configuración anterior de tac_plus-ng como tac_plus-ng.cfg.copia.
set -euo pipefail

HASTA=${1:-99}
case $HASTA in '' | *[!0-9]*) echo "Uso: $0 [paso]" >&2; exit 1 ;; esac
hasta()  { [ "$1" -le "$HASTA" ]; }
titulo() { echo; echo "== Paso $1: $2 =="; }

for n in tacacs equipo admin; do
    if [ "$(docker inspect -f '{{.State.Running}}' "$n" 2>/dev/null)" != true ]; then
        echo "ERROR: no encuentro el nodo $n. Despliega antes el laboratorio:" >&2
        echo "  sudo containerlab deploy -t p5-tacacs.clab.yml" >&2
        exit 1
    fi
done

PASS=abc123.
SECRETO=Secreto.TACACS.2026
CFG=/etc/tac_plus-ng/tac_plus-ng.cfg

if hasta 1; then
    titulo 1 "el servidor TACACS+"
    HASH=$(docker exec tacacs openssl passwd -6 "$PASS")
    docker exec tacacs sh -c "mkdir -p /var/log/tac_plus-ng; if [ -e $CFG ]; then mv -f $CFG $CFG.copia; fi"
    docker exec -i tacacs sh -c "cat > $CFG" << EOF
id = spawnd {
	listen { port = 49 }
}

id = tac_plus-ng {
	log registro { destination = /var/log/tac_plus-ng/%Y-%m-%d.log }
	access log = registro
	authorization log = registro
	accounting log = registro

	device equipo {
		address = 10.44.0.20
		key = $SECRETO
	}

	profile administradores {
		script {
			if (service == shell) {
				if (cmd == "")
					set priv-lvl = 15
				permit
			}
		}
	}

	profile operadores {
		script {
			deny
		}
	}

	user ana {
		password login = crypt $HASH
		password pap = login
		profile = administradores
	}

	user pedro {
		password login = crypt $HASH
		password pap = login
		profile = operadores
	}
}
EOF
    docker exec tacacs sh -c "tac_plus-ng -P $CFG && (pkill -x tac_plus-ng || true) && sleep 1 && tac_plus-ng -b $CFG"
    echo "  tacacs: tac_plus-ng en marcha"
fi

if hasta 3; then
    titulo 3 "SSH en el equipo con TACACS+"
    docker exec equipo sh -c "for u in ana pedro emergencia; do id \$u >/dev/null 2>&1 || useradd -m -s /bin/bash \$u; done
        echo emergencia:$PASS | chpasswd"
    echo "  equipo: cuentas ana, pedro y emergencia"
    docker exec equipo sh -c "cd /etc/pam.d
        if [ -e sshd.orig ]; then cp sshd.orig sshd; else cp sshd sshd.orig; fi
        T='server=10.44.0.10 secret=$SECRETO'
        sed -i \"/^@include common-auth/i auth [success=done authinfo_unavail=ignore default=die] pam_tacplus.so \$T\" sshd
        sed -i \"/^@include common-account/i account [success=done perm_denied=die default=ignore] pam_tacplus.so \$T service=shell protocol=ssh\" sshd
        sed -i \"/^@include common-session/i session optional pam_tacplus.so \$T service=shell protocol=ssh\" sshd
        chmod 600 sshd"
    echo "  equipo: pam_tacplus en /etc/pam.d/sshd"
    docker exec equipo sh -c "service ssh restart" | sed 's/^/  equipo: /'
fi

# comprobar "descripción" NODO "órdenes"
comprobar() {
    if docker exec "$2" sh -c "$3" >/dev/null 2>&1; then echo "  OK     $1"; else echo "  FALLA  $1"; fi
}

TACC="tacc -s tacacs -r 10.44.0.100 -S shell -P ssh -y pts/0 -k $SECRETO"
# ssh_como USUARIO   entra en equipo desde admin con la contraseña, sin preguntar (SSH_ASKPASS)
ssh_como() {
    echo "setsid env SSH_ASKPASS=/tmp/contrasena SSH_ASKPASS_REQUIRE=force \
        ssh -o StrictHostKeyChecking=accept-new -o PreferredAuthentications=password \
        -o NumberOfPasswordPrompts=1 -o ConnectTimeout=5 $1@equipo true"
}

echo
echo "== Comprobación =="
sleep 1
if hasta 1; then
    comprobar "equipo: ana autenticada y autorizada (paso 1)" equipo "$TACC -TR -u ana -p $PASS"
    comprobar "equipo: pedro autenticado pero sin autorización (paso 1)" equipo \
        "$TACC -T -u pedro -p $PASS && ! $TACC -TR -u pedro -p $PASS"
fi
if hasta 3; then
    docker exec admin sh -c "printf '#!/bin/sh\necho $PASS\n' > /tmp/contrasena && chmod 700 /tmp/contrasena"
    comprobar "admin: ana entra por SSH (paso 3)" admin "$(ssh_como ana)"
    comprobar "admin: pedro no entra (paso 4)" admin "! $(ssh_como pedro)"
    comprobar "admin: emergencia no entra con el servidor en marcha (paso 5)" admin "! $(ssh_como emergencia)"
    comprobar "tacacs: el registro tiene la sesión de ana (paso 4)" tacacs \
        "grep -q 'ana.*start' /var/log/tac_plus-ng/*.log"
    docker exec admin rm -f /tmp/contrasena
fi
echo
echo "Hecho."
