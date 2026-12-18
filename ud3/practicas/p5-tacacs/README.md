# Práctica 5 · Autenticación: TACACS+

En esta práctica harás que el acceso de administración a un equipo de red lo decida un servidor TACACS+: quién puede entrar, quién puede tener una consola y qué sesiones ha abierto cada uno.

## Qué vas a aprender

Al terminar sabrás configurar un servidor TACACS+ y un equipo que lo use, distinguir sus tres funciones (autenticación, autorización y contabilidad) y en qué se diferencia de RADIUS.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Configurar tac_plus-ng con un equipo, usuarios y perfiles, y probarlo con `tacc` | Paso 1 |
| Ver qué protege el cifrado de TACACS+ en una captura | Paso 2 |
| Hacer que el SSH del equipo autentique contra TACACS+ | Paso 3 |
| Separar autenticación y autorización, y registrar las sesiones | Paso 4 |
| Mantener un acceso de emergencia si el servidor no responde | Paso 5 |

## Conceptos clave

**Para qué sirve.** En una red con decenas de switches, routers y firewalls, cada equipo con sus propios usuarios locales es inmanejable: si un administrador se va, hay que borrarlo en todos, y no hay forma de saber quién entró en cuál. TACACS+ (*Terminal Access Controller Access-Control System Plus*) centraliza el acceso **de los administradores a los equipos de red**. Nació en Cisco y hoy lo soportan casi todos los fabricantes.

**Las tres A, por separado.** Como RADIUS (práctica 4), TACACS+ es un protocolo AAA, pero separa las tres funciones en tres tipos de mensaje que se pueden usar por separado:

| Función | Pregunta del equipo al servidor | Ejemplo en esta práctica |
| --- | --- | --- |
| Autenticación | ¿Es esta su contraseña? | Ana y Pedro tienen contraseña |
| Autorización | ¿Puede hacer esto? | Ana puede tener una consola (nivel 15); Pedro no |
| Contabilidad | Toma nota: ha empezado o terminado esto | Inicio y fin de cada sesión SSH |

En un equipo Cisco, la autorización puede llegar a cada orden: el equipo pregunta al servidor antes de ejecutar `configure terminal` o `reload`, y la contabilidad registra cada orden ejecutada.

**TACACS+ frente a RADIUS.**

| | RADIUS | TACACS+ |
| --- | --- | --- |
| Uso típico | Acceso de **usuarios a la red** (wifi, VPN, 802.1X) | Acceso de **administradores a los equipos** |
| Transporte | UDP 1812/1813 | TCP 49 |
| Qué se cifra | Solo la contraseña | Todo el cuerpo del paquete (usuario, órdenes, atributos) |
| AAA | Autenticación y autorización van juntas en la respuesta | Separadas: se pueden usar por separado y con servidores distintos |

**El secreto compartido** (*key*) funciona como en RADIUS: cada equipo comparte una clave con el servidor, que cifra los paquetes con ella. En TACACS+ el cifrado es un XOR con una secuencia derivada de MD5: oculta el contenido, pero no es criptografía moderna. El propio estándar (RFC 8907) lo llama ofuscación, y una extensión posterior lleva TACACS+ dentro de TLS.

## El escenario

El servidor TACACS+, el equipo administrado y el puesto del administrador. Fichero: `p5-tacacs.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud3/</code> y entra en http://localhost:8003).</div>

```
   tacacs (10.44.0.10)   equipo (10.44.0.20)   admin (10.44.0.100)
          \                    |                    /
           +----------------- red ----------------+
```

| Equipo | Papel | IP |
| --- | --- | --- |
| tacacs | Servidor TACACS+ (tac_plus-ng) | 10.44.0.10/24 |
| equipo | El equipo administrado: SSH con PAM y `pam_tacplus` | 10.44.0.20/24 |
| admin | Puesto de los administradores | 10.44.0.100/24 |
| red | Switch | — |

- **El equipo administrado es un Linux** que hace de dispositivo de red: los administradores entran por SSH, como en un switch. En Linux, la autenticación la gestiona PAM, y `pam_tacplus` es el módulo que habla TACACS+.
- **tac_plus-ng y pam_tacplus están instalados sin configurar**, y la configuración se pierde al destruir el laboratorio.
- Los tres equipos se conocen por su nombre (`tacacs`, `equipo`, `admin`).

**Cambios respecto a la práctica con GNS3.** En lugar de TACACSGUI (un servidor con interfaz web) y un switch Cisco, el servidor es tac_plus-ng configurado con su fichero y el equipo administrado es un Linux con SSH y `pam_tacplus`: no hace falta la imagen de Cisco ni una máquina virtual, y se ve la configuración completa de los dos lados. Los usuarios y el usuario local de emergencia hacen el papel de `username cisco` y `aaa authentication login default group tacacs+ local`. Se añaden un usuario sin autorización, la contabilidad, la captura cifrada y descifrada y la prueba con el servidor caído. Se usa SSH en lugar de telnet.

## Puesta en marcha

1. Despliega el laboratorio:
   ```bash
   cd practicas/p5-tacacs
   sudo containerlab deploy -t p5-tacacs.clab.yml
   ```
2. Comprueba que los 4 contenedores están `running`.
3. Abre **dos** terminales en tacacs (una para la configuración, otra para el registro y las capturas), una en equipo y una en admin: `docker exec -it tacacs bash`, etc.

**Contraseñas.** Los administradores `ana` y `pedro` y el usuario local `emergencia` tienen la contraseña `abc123.`. El secreto compartido entre el equipo y el servidor es `Secreto.TACACS.2026`.

Al terminar: `sudo containerlab destroy -t p5-tacacs.clab.yml --cleanup`.

## Paso 1: el servidor TACACS+

Las contraseñas de los usuarios se guardan como resumen con sal, como en `/etc/shadow`. Genera el de `abc123.` en **tacacs**:

```bash
# en tacacs
HASH=$(openssl passwd -6 abc123.)
echo $HASH
```

Escribe la configuración de tac_plus-ng. La orden usa `$HASH` y por eso el `EOF` va sin comillas: el shell sustituye la variable al escribir el fichero.

```bash
# en tacacs
mkdir -p /var/log/tac_plus-ng
cat << EOF > /etc/tac_plus-ng/tac_plus-ng.cfg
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
		key = Secreto.TACACS.2026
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
grep crypt /etc/tac_plus-ng/tac_plus-ng.cfg
```

| Bloque | Qué hace |
| --- | --- |
| `id = spawnd` | El proceso que escucha en el puerto 49 y reparte las conexiones |
| `log registro`, `... log = registro` | Un registro por día con las tres A |
| `device equipo` | El único equipo al que atiende el servidor, con su secreto. Los demás no reciben respuesta |
| `profile administradores` | Autorización: si se pide una consola (`service == shell`), se permite con `priv-lvl = 15` (el máximo nivel de privilegio en Cisco) |
| `profile operadores` | Autorización: se deniega todo |
| `user` | Usuario, resumen de su contraseña (`password pap = login`: la misma para el método PAP) y perfil |

Comprueba la sintaxis (`-P`; no dice nada si está bien) y arranca el servidor en segundo plano (`-b`):

```bash
# en tacacs
tac_plus-ng -P /etc/tac_plus-ng/tac_plus-ng.cfg
tac_plus-ng -b /etc/tac_plus-ng/tac_plus-ng.cfg
ss -ltnp | grep :49
```

```
LISTEN 0      128                *:49              *:*    users:(("tac_plus-ng",pid=43,fd=4))
```

En la segunda terminal de tacacs, sigue el registro:

```bash
# en tacacs (segunda terminal)
tail -f /var/log/tac_plus-ng/*.log
```

`tacc` es un cliente TACACS+ de pruebas, como `radtest` en RADIUS. Pide usuario (`-u`), contraseña (`-p`), servidor (`-s`), secreto (`-k`) y los datos que enviaría un equipo: IP de quien se conecta (`-r`), servicio (`-S`), protocolo (`-P`) y terminal (`-y`). `-T` autentica y `-R` pide autorización. Pruébalo desde **equipo**:

```bash
# en equipo
tacc -T -u ana -p abc123. -s tacacs -k Secreto.TACACS.2026 -r 10.44.0.100 -S shell -P ssh -y pts/0
tacc -T -u ana -p malo -s tacacs -k Secreto.TACACS.2026 -r 10.44.0.100 -S shell -P ssh -y pts/0
tacc -TR -u ana -p abc123. -s tacacs -k Secreto.TACACS.2026 -r 10.44.0.100 -S shell -P ssh -y pts/0
tacc -TR -u pedro -p abc123. -s tacacs -k Secreto.TACACS.2026 -r 10.44.0.100 -S shell -P ssh -y pts/0
```

```
Authentication OK
Authentication FAILED: (null)
Authentication OK
Authorization OK: (Service granted)
	priv-lvl=15
Authentication OK
Authorization FAILED: (Service not allowed)
```

Pedro se **autentica** (su contraseña es correcta), pero no está **autorizado** a tener una consola. El registro muestra cada mensaje con la fecha, el equipo, el usuario, el terminal, la IP de origen y el resultado:

```
2026-12-05 00:09:57 +0000 10.44.0.20	ana	pts/0	10.44.0.100	ascii login succeeded
2026-12-05 00:09:57 +0000 10.44.0.20	ana	pts/0	10.44.0.100	ascii login failed
...
2026-12-05 00:09:58 +0000 10.44.0.20	ana	pts/0	10.44.0.100	administradores	permit	shell
2026-12-05 00:09:58 +0000 10.44.0.20	pedro	pts/0	10.44.0.100	ascii login succeeded
2026-12-05 00:09:58 +0000 10.44.0.20	pedro	pts/0	10.44.0.100	operadores	deny	shell
```

Prueba ahora con otro secreto desde equipo y con el secreto bueno desde **admin**, que no es un equipo declarado:

```bash
# en equipo
tacc -T -u ana -p abc123. -s tacacs -k otro -r 10.44.0.100 -S shell -P ssh -y pts/0
```

```bash
# en admin
tacc -T -u ana -p abc123. -s tacacs -k Secreto.TACACS.2026 -r 10.44.0.100 -S shell -P ssh -y pts/0
```

```
Authentication FAILED: (Protocol error)
Authentication FAILED: (null)
```

Las dos fallan y ninguna aparece en el registro: con otro secreto, el servidor no puede descifrar el paquete; desde admin, ni lo intenta.

## Paso 2: lo que viaja por la red

En la segunda terminal de tacacs, para el `tail` (`Ctrl+C`) y captura el puerto 49:

```bash
# en tacacs (segunda terminal)
tshark -i eth0 -f "tcp port 49" -w /trabajo/tacacs.pcap
```

Repite desde **equipo** la prueba de Ana con autorización (`tacc -TR -u ana ...` del paso 1), para la captura (`Ctrl+C`) y ábrela:

```bash
# en tacacs
tshark -r /trabajo/tacacs.pcap -Y tacplus
tshark -r /trabajo/tacacs.pcap -Y tacplus -O tacplus | grep -E "^Frame|Flags|Encrypted"
```

```
    6 0.000128267   10.44.0.20 → 10.44.0.10   TACACS+ 98 Q: Authentication
    8 0.004253723   10.44.0.10 → 10.44.0.20   TACACS+ 84 R: Authentication
   18 0.007195526   10.44.0.20 → 10.44.0.10   TACACS+ 118 Q: Authorization
   20 0.007667083   10.44.0.10 → 10.44.0.20   TACACS+ 96 R: Authorization
...
Frame 6: 98 bytes on wire (784 bits), 98 bytes captured (784 bits) on interface eth0, id 0
    Flags: 0x00 (Encrypted payload, Multiple Connections)
    Encrypted Request
Frame 8: 84 bytes on wire (672 bits), 84 bytes captured (672 bits) on interface eth0, id 0
    Flags: 0x00 (Encrypted payload, Multiple Connections)
    Encrypted Reply
```

Cada función es una conexión TCP aparte (Q: pregunta, R: respuesta), y de cada paquete solo se ve la cabecera: el cuerpo va cifrado entero. A diferencia de RADIUS, **tampoco se ve el usuario** ni lo que se autoriza. Pero, como en RADIUS, el cifrado depende del secreto. Dáselo a tshark:

```bash
# en tacacs
tshark -r /trabajo/tacacs.pcap -o "tacplus.key:Secreto.TACACS.2026" -Y tacplus -O tacplus | grep -E "Type:|User:|Password:|Arg\[[0-9]+\] value|Status:"
```

```
    Type: Authentication (1)
        User: ana
        Password: abc123.
    Type: Authentication (1)
        Status: Authentication Passed (0x01)
    Type: Authorization (2)
        User: ana
        Arg[0] value: service=shell
        Arg[1] value: protocol=ssh
    Type: Authorization (2)
        Auth Status: PASS_ADD (0x01)
        Arg[0] value: priv-lvl=15
```

Con el secreto se lee todo, contraseña incluida. El secreto debe ser largo, distinto en cada equipo, y el tráfico TACACS+ debe ir por una red de gestión separada.

## Paso 3: SSH en el equipo con TACACS+

En **equipo**, crea las cuentas locales de los administradores, **sin contraseña** (la comprueba el servidor TACACS+; el sistema solo necesita la cuenta: UID, carpeta personal, shell), y una cuenta local de emergencia **con** contraseña, para el paso 5:

```bash
# en equipo
useradd -m -s /bin/bash ana
useradd -m -s /bin/bash pedro
useradd -m -s /bin/bash emergencia
echo emergencia:abc123. | chpasswd
```

La configuración de PAM para SSH está en `/etc/pam.d/sshd`. Añade `pam_tacplus` antes de cada `@include` de las tres fases que te interesan:

```bash
# en equipo
cd /etc/pam.d
cp sshd sshd.orig
T="server=10.44.0.10 secret=Secreto.TACACS.2026"
sed -i "/^@include common-auth/i auth [success=done authinfo_unavail=ignore default=die] pam_tacplus.so $T" sshd
sed -i "/^@include common-account/i account [success=done perm_denied=die default=ignore] pam_tacplus.so $T service=shell protocol=ssh" sshd
sed -i "/^@include common-session/i session optional pam_tacplus.so $T service=shell protocol=ssh" sshd
chmod 600 sshd
grep -n tacplus sshd
```

```
4:auth [success=done authinfo_unavail=ignore default=die] pam_tacplus.so server=10.44.0.10 secret=Secreto.TACACS.2026
15:account [success=done perm_denied=die default=ignore] pam_tacplus.so server=10.44.0.10 secret=Secreto.TACACS.2026 service=shell protocol=ssh
30:session optional pam_tacplus.so server=10.44.0.10 secret=Secreto.TACACS.2026 service=shell protocol=ssh
```

| Fase | Qué pregunta `pam_tacplus` | Qué hace PAM con la respuesta |
| --- | --- | --- |
| `auth` (autenticación) | ¿Es correcta la contraseña? | Correcta (`success`): entra, sin mirar más (`done`). Servidor inaccesible (`authinfo_unavail`): sigue con las cuentas locales (`ignore`). Cualquier otra cosa: rechazo definitivo (`die`) |
| `account` (autorización) | ¿Puede tener una consola (`service=shell`)? | Sí: entra (`done`). Denegado (`perm_denied`): rechazo (`die`). No se autenticó por TACACS+: siguen las reglas locales (`ignore`) |
| `session` (contabilidad) | Informa del inicio y el fin de la sesión | `optional`: si falla, la sesión sigue |

Las reglas entre corchetes son las que deciden la política. Con `auth sufficient`, por ejemplo, si el servidor rechazara a Ana, PAM probaría con las cuentas locales: cualquiera con una cuenta local entraría aunque el servidor dijera que no. El `chmod 600` es porque `/etc/pam.d/sshd` contiene el secreto y todos los usuarios del equipo pueden leerlo por defecto.

Reinicia SSH y entra desde **admin** como Ana, con su contraseña:

```bash
# en equipo
service ssh restart
```

```bash
# en admin
ssh ana@equipo
```

La primera vez pregunta por la huella del equipo (`yes`); luego la contraseña, `abc123.`. Estás dentro como `ana`, y la contraseña no está en el equipo: la ha comprobado el servidor. Sal con `exit`. Si escribes mal la contraseña, `Permission denied, please try again.`

## Paso 4: autorización y contabilidad

Entra ahora como **Pedro**, con su contraseña correcta:

```bash
# en admin
ssh pedro@equipo
```

```
pedro@equipo's password:
Connection closed by 10.44.0.20 port 22
```

Su contraseña es correcta, pero no puede entrar. Mira el registro en tacacs (`tail /var/log/tac_plus-ng/*.log`): están las dos sesiones.

```
2026-12-05 00:10:51 +0000 10.44.0.20	ana	ssh	10.44.0.100	ascii login succeeded
2026-12-05 00:10:52 +0000 10.44.0.20	ana	ssh	10.44.0.100	administradores	permit	shell
2026-12-05 00:10:52 +0000 10.44.0.20	ana	ssh	10.44.0.100	start	shell
2026-12-05 00:10:58 +0000 10.44.0.20	ana	ssh	10.44.0.100	stop	shell
2026-12-05 00:10:59 +0000 10.44.0.20	pedro	ssh	10.44.0.100	ascii login succeeded
2026-12-05 00:10:59 +0000 10.44.0.20	pedro	ssh	10.44.0.100	operadores	deny	shell
```

- **Autenticación** (`login succeeded`): los dos han dado su contraseña correcta.
- **Autorización** (`permit` / `deny shell`): Ana, perfil `administradores`, puede tener una consola; Pedro, perfil `operadores`, no.
- **Contabilidad** (`start` / `stop`): la sesión de Ana, con su inicio y su fin. En un equipo Cisco, aquí aparecería además cada orden que ha ejecutado.

Quitar el acceso a alguien en todos los equipos de la red es cambiar una línea en el servidor; y el registro dice quién ha entrado en qué equipo y cuándo, que es lo primero que se pregunta tras un incidente.

## Paso 5: si el servidor no responde

Si el servidor TACACS+ cae, nadie puede administrar los equipos, justo cuando más falta hace. Por eso cada equipo conserva una **cuenta local de emergencia**, que solo debe servir en ese caso. Mientras el servidor responde, pruébala:

```bash
# en admin
ssh emergencia@equipo
```

`Permission denied`: el servidor no conoce a `emergencia` y responde que no (`default=die`). Para ahora el servidor:

```bash
# en tacacs
pkill tac_plus-ng
```

Y prueba otra vez con `emergencia` y con `ana`:

```bash
# en admin
ssh emergencia@equipo
ssh ana@equipo
```

Ahora `emergencia` entra con su contraseña local (`authinfo_unavail=ignore`: PAM pasa a las cuentas locales) y Ana no puede (no tiene contraseña local). Es lo que en Cisco hace `aaa authentication login default group tacacs+ local`. La contraseña de emergencia debe ser larga, distinta en cada equipo y estar guardada en un sitio seguro; cualquier uso de esa cuenta merece una explicación.

Vuelve a arrancar el servidor: `tac_plus-ng -b /etc/tac_plus-ng/tac_plus-ng.cfg`.

## Cuestiones de la práctica explicadas

**¿Por qué TACACS+ para los administradores y RADIUS para los usuarios?** Los administradores necesitan autorización fina (qué órdenes puede ejecutar cada uno) y un registro detallado (qué órdenes ejecutó): TACACS+ separa las tres A y lleva cada orden en un mensaje. Para dar acceso a la red a miles de usuarios basta con un sí o un no y algunos atributos (la VLAN), y RADIUS lo soportan todos los puntos de acceso y switches. Muchas organizaciones usan los dos.

**¿Qué ganas con que se cifre todo el paquete?** Que quien capture el tráfico no sepa qué usuarios hay, quién administra qué equipo ni qué órdenes ejecuta (que pueden incluir contraseñas, como `enable secret`). Pero el cifrado depende del secreto compartido y de MD5: no sustituye a una red de gestión aislada.

**¿Por qué TCP?** Porque el equipo sabe al instante si el servidor está caído (conexión rechazada) en lugar de esperar respuestas que no llegan, y puede pasar a otro servidor o a la cuenta local.

**¿Qué significa `priv-lvl=15`?** En Cisco, los niveles de privilegio van de 0 a 15: 1 es el modo usuario (consultar) y 15, el modo privilegiado (configurarlo todo). El servidor puede dar a cada administrador el nivel que le corresponde. En este equipo Linux, `pam_tacplus` lo recibe pero no lo usa.

**¿Por qué los administradores necesitan una cuenta local sin contraseña?** Linux necesita saber quién es cada usuario (UID, carpeta, shell) aunque la contraseña la compruebe otro. En una red real esas cuentas vendrían de LDAP o se crearían al primer acceso; en un equipo Cisco no hace falta.

**¿Por qué la cuenta de emergencia no entra cuando el servidor funciona?** Porque, si entrara siempre, sería una puerta trasera: una contraseña local que nadie controla desde el servidor y cuyo uso no queda registrado en él.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `tac_plus-ng -P` muestra un error con número de línea | Falta una llave o hay una palabra mal escrita | Corrige esa línea del fichero |
| `tacc` dice `error: remote address is required.` (o `service`, `tty name`) | Falta una opción | `tacc` necesita `-r`, `-S`, `-P` y `-y` además del usuario, contraseña, servidor y secreto |
| `Authentication FAILED: (Protocol error)` | Secreto distinto en el cliente y en el servidor | Usa el del bloque `device` |
| `Authentication FAILED: (null)` con la contraseña buena y nada en el registro | Se pregunta desde un equipo que no está en un bloque `device`, o el servidor no está arrancado | `ss -ltnp \| grep :49` en tacacs; revisa `address` en `device` |
| `Authentication FAILED` con la contraseña buena y `login failed` en el registro | El resumen no se escribió bien (`$HASH` vacío al crear el fichero) | `grep crypt /etc/tac_plus-ng/tac_plus-ng.cfg`; repite el paso 1 en la misma terminal en que creaste `HASH` |
| Ana no entra por SSH y no hay nada en el registro | sshd no usa `pam_tacplus` (líneas mal puestas) o el servidor está parado | `grep -n tacplus /etc/pam.d/sshd`; `pgrep tac_plus-ng` |
| Ana no entra y el registro dice `login failed` aunque la contraseña es buena | No existe la cuenta local `ana` en el equipo: para un usuario que no existe, sshd envía una contraseña falsa | `useradd -m -s /bin/bash ana` |
| Los cambios del fichero no tienen efecto | tac_plus-ng lee la configuración al arrancar | `pkill tac_plus-ng` y `tac_plus-ng -b /etc/tac_plus-ng/tac_plus-ng.cfg` |
| `emergencia` no entra con el servidor parado | La cuenta no tiene contraseña o la línea `auth` no tiene `authinfo_unavail=ignore` | `echo emergencia:abc123. \| chpasswd`; revisa la línea |

## Configurar la práctica de una vez (último recurso)

Si has perdido la configuración (por ejemplo, destruiste el laboratorio), el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez los pasos 1 y 3.

Úsalo solo si no hay otra forma: no explica nada, y el porqué de cada orden está en los pasos.

```bash
cd practicas/p5-tacacs
./configurar-todo.sh        # todos los pasos
./configurar-todo.sh 1      # solo el servidor TACACS+
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Escribe la configuración de tac_plus-ng y lo (re)arranca |
| 2 | Nada: es una captura |
| 3 | Crea las cuentas en el equipo, añade `pam_tacplus` a `/etc/pam.d/sshd` y arranca SSH |
| 4 y 5 | Nada: son pruebas (el servidor queda arrancado) |

- Usa los mismos comandos y ficheros de los pasos.
- Se puede repetir: cada vez parte del `/etc/pam.d/sshd` original (`sshd.orig`) y de un fichero de configuración nuevo (el anterior queda como `tac_plus-ng.cfg.copia`).
- Lánzalo desde tu equipo, no dentro de un contenedor, con el laboratorio desplegado.
