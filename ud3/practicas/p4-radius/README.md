# Práctica 4 · Autenticación: RADIUS

En esta práctica harás que un proxy web solo deje navegar a quien se identifica, y que no guarde ninguna contraseña: se las preguntará a un servidor RADIUS.

## Qué vas a aprender

Al terminar sabrás qué papeles hay en RADIUS (usuario, NAS y servidor), qué protege el secreto compartido y qué no, y cómo un servicio de red delega la autenticación en un servidor central.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Poner en marcha FreeRADIUS con un usuario y probarlo con `radtest` | Paso 1 |
| Dar de alta un NAS con su secreto compartido y ver qué viaja por la red | Paso 2 |
| Configurar Squid para que autentique contra RADIUS | Paso 3 |
| Ver qué viaja entre el usuario y el proxy, y probarlo con el navegador | Paso 4 |
| Guardar las contraseñas como resumen en el servidor | Paso 5 |

## Conceptos clave

**AAA.** Autenticación (quién eres), autorización (qué puedes hacer) y contabilidad o *accounting* (qué has hecho). RADIUS (*Remote Authentication Dial In User Service*) es el protocolo AAA más extendido: nació para los proveedores de acceso telefónico y hoy autentica las redes wifi de empresa (WPA2/WPA3-Enterprise, eduroam), las VPN, los puertos de los switches (802.1X) y servicios como un proxy.

**Tres papeles.**

| Papel | Qué hace | En esta práctica |
| --- | --- | --- |
| Usuario | Quiere acceder a la red o a un servicio | Ana, en cliente (o tú, con el navegador) |
| NAS (*Network Access Server*) | Da el acceso: pide las credenciales al usuario y se las pregunta al servidor RADIUS. Es el **cliente** de RADIUS | El proxy Squid |
| Servidor RADIUS | Tiene los usuarios y decide: `Access-Accept` o `Access-Reject` | FreeRADIUS |

La ventaja es la misma que con LDAP o Kerberos: los usuarios están en un solo sitio. Dar de baja a alguien en el servidor le quita el acceso a todos los NAS a la vez, y ningún NAS guarda contraseñas.

**El secreto compartido.** Cada NAS comparte con el servidor un secreto. Con él:

- el servidor solo atiende a los NAS que conoce, y comprueba que la petición viene de uno de ellos;
- la contraseña del usuario viaja **ofuscada** (con MD5 y el secreto), no en claro;
- el NAS comprueba que la respuesta viene del servidor y no de un impostor.

Lo demás (el nombre de usuario, la IP del NAS, los atributos de la respuesta) viaja **en claro** por UDP (puerto 1812). Y la protección depende de MD5 y de que el secreto sea largo y no se repita entre NAS.

## El escenario

Un servidor RADIUS, un proxy web y un cliente. Fichero: `p4-radius.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud3/</code> y entra en http://localhost:8003).</div>

```
   radius (10.43.0.10)   cliente (10.43.0.100)
          \                  /
           +----- red -----+
                    |
           proxy (eth1 10.43.0.1) ---- Internet (por la red de gestión, eth0)
```

| Equipo | Papel | IP |
| --- | --- | --- |
| radius | Servidor RADIUS (FreeRADIUS) | 10.43.0.10/24 |
| proxy | Proxy web (Squid): el NAS | eth1 10.43.0.1/24 (eth0: gestión) |
| cliente | Equipo de la usuaria | 10.43.0.100/24 |
| red | Switch | — |

- **El proxy tiene la red de gestión** (`eth0`): por ella sale a Internet y publica el puerto 3128 en tu equipo (`127.0.0.1:3128`), para que pruebes con tu navegador. El cliente no tiene salida a Internet: solo navega a través del proxy.
- **FreeRADIUS y Squid están instalados sin configurar**, y la configuración se pierde al destruir el laboratorio.
- Los tres equipos se conocen por su nombre (`radius`, `proxy`, `cliente`).

**Cambios respecto a la práctica con pfSense.** En lugar de pfSense con sus paquetes `freeradius3` y `squid` configurados por la web, cada servicio va en su equipo y se configura con sus ficheros: así se ve que el NAS y el servidor RADIUS son dos máquinas que se hablan por la red, y se puede capturar ese tráfico. El secreto compartido no es la contraseña de la usuaria: son dos secretos distintos y conviene no confundirlos en las capturas. Se añaden la captura de los paquetes RADIUS, lo que ocurre con un secreto equivocado y la protección frente a BlastRADIUS.

## Puesta en marcha

1. Despliega el laboratorio:
   ```bash
   cd practicas/p4-radius
   sudo containerlab deploy -t p4-radius.clab.yml
   ```
2. Comprueba que los 4 contenedores están `running`.
3. Abre **dos** terminales en radius (una para el servidor, otra para capturar y probar), una en proxy y una en cliente: `docker exec -it radius bash`, etc.

**Contraseñas.** La usuaria `ana` tiene la contraseña `abc123.`. El secreto compartido entre el proxy y el servidor RADIUS es `Secreto.NAS.2026`.

Al terminar: `sudo containerlab destroy -t p4-radius.clab.yml --cleanup`.

## Paso 1: FreeRADIUS con un usuario

La configuración de FreeRADIUS está en `/etc/freeradius/3.0/`. Los usuarios, en el fichero `users` (un enlace a `mods-config/files/authorize`). Añade a Ana **al principio** del fichero (las entradas se leen en orden):

```bash
# en radius
cd /etc/freeradius/3.0
sed -i '1i ana\tCleartext-Password := "abc123."\n' mods-config/files/authorize
head -3 users
```

```
ana	Cleartext-Password := "abc123."

#
```

`Cleartext-Password` es la contraseña de referencia con la que se comparará la que llegue (en el paso 5 la cambiarás por un resumen). Arranca el servidor en **modo depuración**, en primer plano: muestra cada petición y cómo la decide.

```bash
# en radius (primera terminal)
freeradius -X
```

```
...
Listening on auth address * port 1812 bound to server default
Listening on acct address * port 1813 bound to server default
...
Ready to process requests
```

Escucha en el 1812 (autenticación) y el 1813 (contabilidad). Si hay un error en la configuración, `-X` lo dice aquí y no arranca. En la segunda terminal, prueba con `radtest`, que hace de NAS: usuario, contraseña, servidor, número de puerto del NAS (da igual) y secreto. FreeRADIUS trae de serie un cliente `localhost` con el secreto `testing123`:

```bash
# en radius (segunda terminal)
radtest ana abc123. localhost 0 testing123
radtest ana malo localhost 0 testing123
```

```
Sent Access-Request Id 161 from 0.0.0.0:37994 to 127.0.0.1:1812 length 73
	User-Name = "ana"
	User-Password = "abc123."
	NAS-IP-Address = 10.43.0.10
	NAS-Port = 0
	Message-Authenticator = 0x00
	Cleartext-Password = "abc123."
Received Access-Accept Id 161 from 127.0.0.1:1812 to 127.0.0.1:37994 length 38
	Message-Authenticator = 0xeefcf41f5a199bfa662691d0e994b013
...
Received Access-Reject Id 161 from 127.0.0.1:1812 to 127.0.0.1:46825 length 38
...
(0) -: Expected Access-Accept got Access-Reject
```

`Access-Accept` con la contraseña buena, `Access-Reject` con la mala. En la primera terminal, `freeradius -X` muestra la decisión: `files: users: Matched entry ana at line 1` y `pap: User authenticated successfully` o `pap: Passwords don't match`. La respuesta al rechazo tarda un segundo a propósito, para frenar a quien pruebe contraseñas.

## Paso 2: el proxy, cliente de RADIUS

El servidor solo atiende a los NAS que tiene en `clients.conf`, cada uno con su secreto. Para un servidor RADIUS, el *cliente* es el proxy, no la usuaria. Detén el servidor (`Ctrl+C` en la primera terminal) y da de alta el proxy:

```bash
# en radius
cat << 'EOF' >> /etc/freeradius/3.0/clients.conf

client proxy {
	ipaddr = 10.43.0.1
	secret = Secreto.NAS.2026
	shortname = proxy
}
EOF
freeradius -X
```

El servidor reconoce al NAS por la **IP de origen** de la petición y usa el secreto de ese NAS. En la segunda terminal de radius, captura el tráfico RADIUS:

```bash
# en radius (segunda terminal)
tshark -i eth0 -f "udp port 1812" -w /trabajo/radius.pcap
```

Desde **proxy**, prueba con el secreto bueno, con uno equivocado, y luego desde **cliente**, que no es un NAS:

```bash
# en proxy
radtest ana abc123. radius 0 Secreto.NAS.2026
radtest ana abc123. radius 0 otrosecreto
```

```bash
# en cliente
radtest ana abc123. radius 0 Secreto.NAS.2026
```

| Prueba | Qué responde `radtest` | Qué dice `freeradius -X` |
| --- | --- | --- |
| proxy, secreto bueno | `Received Access-Accept` | `Sent Access-Accept` |
| proxy, otro secreto | Repite la petición 3 veces y `No reply from server` | `Dropping packet without response because of error: Received packet from 10.43.0.1 with invalid Message-Authenticator!  (Shared secret is incorrect.) (from client proxy)` |
| cliente | Igual: `No reply from server` | `Ignoring request to auth address * port 1812 bound to server default from unknown client 10.43.0.100 port 47224 proto udp` |

El servidor **no contesta** a quien no sabe el secreto: ni siquiera le dice que la contraseña es incorrecta. Así nadie puede usarlo para probar contraseñas desde cualquier equipo de la red. (En `radtest` verás `NAS-IP-Address = 172.20.46.2`, la IP de gestión del proxy: es un dato que el NAS escribe en la petición, y el servidor no lo usa para identificarlo; usa la IP de origen.)

Para la captura (`Ctrl+C`) y ábrela con el detalle de la primera petición:

```bash
# en radius
tshark -r /trabajo/radius.pcap
tshark -r /trabajo/radius.pcap -V -Y "frame.number==1" | grep -E "User-Name:|User-Password|NAS-IP"
```

```
    1 0.000000000    10.43.0.1 → 10.43.0.10   RADIUS 115 Access-Request id=8
    2 0.000330396   10.43.0.10 → 10.43.0.1    RADIUS 80 Access-Accept id=8
    3 0.319230240    10.43.0.1 → 10.43.0.10   RADIUS 115 Access-Request id=194
    4 5.324322214    10.43.0.1 → 10.43.0.10   RADIUS 115 Access-Request id=194, Duplicate Request
    5 10.330325712    10.43.0.1 → 10.43.0.10   RADIUS 115 Access-Request id=194, Duplicate Request
    6 15.617885896  10.43.0.100 → 10.43.0.10   RADIUS 115 Access-Request id=179
...
            User-Name: ana
        AVP: t=User-Password(2) l=18 val=Encrypted
            User-Password (encrypted): 44cc9d99262aa7cf43e3f85fc495b4ef
        AVP: t=NAS-IP-Address(4) l=6 val=172.20.46.2
```

El nombre de usuario va en claro; la contraseña, ofuscada. Pero ofuscada **con el secreto compartido**: quien lo conozca y tenga la captura la recupera. Pruébalo dándole el secreto a tshark:

```bash
# en radius
tshark -r /trabajo/radius.pcap -o "radius.shared_secret:Secreto.NAS.2026" -V -Y "frame.number==1" | grep "User-Password:"
```

```
            User-Password: abc123.
```

Por eso el secreto debe ser largo, distinto en cada NAS y guardado como una contraseña: un secreto débil se puede averiguar por fuerza bruta a partir de una sola captura, y con él se leen todas las contraseñas que han pasado por la red.

## Paso 3: Squid autentica contra RADIUS

Arranca Squid en **proxy** y prueba a navegar desde **cliente** a través de él (`-x` indica el proxy a `curl`):

```bash
# en proxy
service squid start
```

```bash
# en cliente
curl -s -o /dev/null -w "%{http_code}\n" -x http://proxy:3128 http://example.com
```

```
403
```

La configuración de Debian solo deja usar el proxy desde el propio equipo (`http_access allow localhost`). Vas a dejar pasar a quien se autentique. Squid no habla RADIUS directamente: usa un programa auxiliar, `basic_radius_auth`, que recibe el usuario y la contraseña y pregunta al servidor. Su configuración (servidor y secreto) va en un fichero que solo pueden leer root y Squid:

```bash
# en proxy
cd /etc/squid
printf 'server 10.43.0.10\nsecret Secreto.NAS.2026\n' > radius.conf
chown root:proxy radius.conf
chmod 640 radius.conf
```

Y las reglas, en `conf.d/` (Debian incluye esos ficheros justo antes del `http_access deny all` final):

```bash
# en proxy
cat << 'EOF' > /etc/squid/conf.d/radius.conf
auth_param basic program /usr/lib/squid/basic_radius_auth -f /etc/squid/radius.conf
auth_param basic realm Proxy Bastionado ISC
acl autenticados proxy_auth REQUIRED
http_access allow autenticados
EOF
squid -k parse && service squid reload
```

| Línea | Qué hace |
| --- | --- |
| `auth_param basic program` | Autenticación HTTP *Basic*, comprobada con `basic_radius_auth` (el secreto en un fichero y no en la orden, donde lo vería cualquiera con `ps`) |
| `auth_param basic realm` | El texto que el navegador muestra al pedir las credenciales |
| `acl autenticados proxy_auth REQUIRED` | Cualquier usuario que se haya autenticado bien |
| `http_access allow autenticados` | Permite el acceso a esos usuarios; a los demás les pide credenciales |

Prueba sin credenciales, con una contraseña mala y con la buena:

```bash
# en cliente
curl -s -o /dev/null -w "%{http_code}\n" -x http://proxy:3128 http://example.com
curl -s -o /dev/null -w "%{http_code}\n" -x http://proxy:3128 -U ana:malo http://example.com
curl -s -o /dev/null -w "%{http_code}\n" -x http://proxy:3128 -U ana:abc123. http://example.com
```

```
407
407
407
```

Todo 407 (*Proxy Authentication Required*), también con la contraseña buena, y las dos últimas tardan 10 segundos. Mira la terminal de `freeradius -X`:

```
Receive - Insecure packet from host 10.43.0.1:  Packet does not contain required Message-Authenticator attribute.  You may need to set "require_message_authenticator = no" in the configuration.
```

En 2024 se publicó **BlastRADIUS** (CVE-2024-3596): un atacante que esté en medio, entre el NAS y el servidor, puede convertir un `Access-Reject` en un `Access-Accept` aprovechando la debilidad de MD5. La defensa es el atributo `Message-Authenticator` (una firma HMAC de todo el paquete con el secreto), y las versiones actuales de FreeRADIUS lo exigen. `radtest` lo envía; el auxiliar de Squid, no. Tienes dos opciones: un NAS que lo envíe, o aceptar el riesgo **solo para este NAS**. Aquí la segunda: añade la excepción al cliente `proxy` y reinicia el servidor (`Ctrl+C` y otra vez `freeradius -X`):

```bash
# en radius
sed -i 's/^\tshortname = proxy$/&\n\trequire_message_authenticator = no/' /etc/freeradius/3.0/clients.conf
tail -6 /etc/freeradius/3.0/clients.conf
freeradius -X
```

```
client proxy {
	ipaddr = 10.43.0.1
	secret = Secreto.NAS.2026
	shortname = proxy
	require_message_authenticator = no
}
```

Repite las tres pruebas de `curl`:

```
407
407
200
```

Ahora sí: sin credenciales o con la contraseña mala, 407; con la buena, la página (200). En `freeradius -X` verás las dos peticiones del proxy (`Received Access-Request ... from 10.43.0.1`, `User-Name = "ana"`, `NAS-IP-Address = 10.43.0.1`) y sus respuestas. Y Squid registra **quién** ha pedido cada página:

```bash
# en proxy
tail -3 /var/log/squid/access.log
```

```
1796428877.214      0 10.43.0.100 TCP_DENIED/407 3452 GET http://example.com/ - HIER_NONE/- text/html
1796428878.267   1003 10.43.0.100 TCP_DENIED/407 3452 GET http://example.com/ ana HIER_NONE/- text/html
1796428878.366     50 10.43.0.100 TCP_MISS/200 1002 GET http://example.com/ ana HIER_DIRECT/172.66.147.243 text/html
```

La cuarta columna es el resultado y la octava, el usuario: es la parte de **contabilidad** de AAA, que con un proxy abierto solo diría `-`.

## Paso 4: lo que viaja entre el usuario y el proxy

El tramo proxy–RADIUS protege la contraseña. ¿Y el tramo cliente–proxy? Captura en **proxy** el tráfico que llega del cliente y repite la petición:

```bash
# en proxy
tshark -i eth1 -f "tcp port 3128" -Y http.request -T fields -e ip.src -e http.request.uri -e http.proxy_authorization
```

```bash
# en cliente
curl -s -o /dev/null -x http://proxy:3128 -U ana:abc123. http://example.com
```

```
10.43.0.100	http://example.com/	Basic YW5hOmFiYzEyMy4=
```

La autenticación *Basic* envía `usuario:contraseña` en Base64, que no es cifrado: `echo YW5hOmFiYzEyMy4= | base64 -d` da `ana:abc123.`. Y la envía **en cada petición**. Quien escuche en la red de los usuarios tiene las contraseñas, aunque el tramo RADIUS esté protegido. RADIUS centraliza la autenticación, pero no protege el protocolo con el que el usuario habla con el NAS: eso depende del servicio. En una wifi de empresa, por ejemplo, las credenciales viajan dentro de un túnel TLS (EAP-PEAP, EAP-TTLS) o se sustituyen por certificados (EAP-TLS).

Prueba ahora con **tu navegador**. El proxy está publicado en tu equipo: configura en el navegador un proxy HTTP manual `127.0.0.1`, puerto `3128` (en Firefox: Ajustes → General → Configuración de red; usa un perfil aparte o deshazlo al terminar). Al abrir una web, el navegador muestra una ventana que pide usuario y contraseña para `Proxy Bastionado ISC`: es la respuesta 407. Con `ana` / `abc123.` navegas, y en `access.log` aparece `ana` con la IP de la red de gestión (`172.20.46.1`).

Las webs HTTPS también funcionan: el navegador pide al proxy un túnel (`CONNECT example.com:443`) con la misma autenticación, y dentro va el TLS de extremo a extremo. Pero la cabecera `Proxy-Authorization` de ese `CONNECT` va en claro, como en HTTP.

## Paso 5: contraseñas como resumen en el servidor

`Cleartext-Password` guarda la contraseña tal cual en `users`: quien lea el fichero (una copia de seguridad, un administrador) la tiene. FreeRADIUS puede guardar un resumen con sal, como `/etc/shadow`, y comparar con él la contraseña que llega. Genera el resumen SHA-512 y sustituye la línea de Ana:

```bash
# en radius
HASH=$(openssl passwd -6 abc123.)
echo $HASH
sed -i "1s|.*|ana\tCrypt-Password := \"$HASH\"|" /etc/freeradius/3.0/mods-config/files/authorize
head -1 /etc/freeradius/3.0/users
```

```
$6$8VB2ygNvWFY5JYL4$9xUgMP2dOkyeEUzLWrufasnV95r1G3FmeTliA1nhSOVleWYEDN/SbsaR0KAalgrii2E9voqB.SsfEvaDiMDqv1
ana	Crypt-Password := "$6$8VB2ygNvWFY5JYL4$9xUgMP2dOkyeEUzLWrufasnV95r1G3FmeTliA1nhSOVleWYEDN/SbsaR0KAalgrii2E9voqB.SsfEvaDiMDqv1"
```

Las comillas dobles del `sed` hacen que el shell sustituya `$HASH`; dentro, las comillas escapadas (`\"`) son las del fichero. Reinicia el servidor (`Ctrl+C` y `freeradius -X`) y prueba de nuevo con `radtest` y con `curl`: funciona igual, y `freeradius -X` dice ahora `pap: Comparing with "known-good" Crypt-password`.

Esto solo es posible porque el NAS envía la contraseña (ofuscada) y el servidor la recupera para calcular su resumen: es PAP. Métodos como CHAP o MS-CHAPv2 nunca envían la contraseña, pero a cambio el servidor necesita guardarla en claro o en un formato equivalente. En una red real, FreeRADIUS no suele tener los usuarios en un fichero: los consulta en LDAP o en Active Directory.

Para terminar, deja FreeRADIUS como servicio, en segundo plano: `Ctrl+C` en la primera terminal y `service freeradius start`.

## Cuestiones de la práctica explicadas

**¿Por qué el secreto compartido no es la contraseña de la usuaria?** Son dos relaciones de confianza distintas. La contraseña identifica a Ana; el secreto identifica al proxy ante el servidor RADIUS. Cada NAS tiene el suyo; los usuarios no lo conocen.

**¿Por qué el servidor no responde a un NAS desconocido?** Para no servir de oráculo: si respondiera `Access-Reject` a cualquiera, desde cualquier equipo se podrían probar contraseñas. Callar tampoco revela si el servidor existe.

**¿Qué viaja en claro en RADIUS?** Todo menos la contraseña: el nombre de usuario, la IP y el puerto del NAS y los atributos de la respuesta (por ejemplo, la VLAN que se asigna al usuario en 802.1X). Por eso el tráfico RADIUS debe ir por una red de gestión aislada, o cifrado con RADIUS sobre TLS (RadSec). TACACS+ (práctica 5) cifra el paquete entero.

**¿Qué protege `Message-Authenticator`?** La integridad de todo el paquete. Sin él, la respuesta del servidor solo está protegida por un MD5 que, desde BlastRADIUS, un atacante en medio puede falsificar para convertir un rechazo en una aceptación. `require_message_authenticator = no` debe ser una excepción documentada, por NAS, mientras se actualiza.

**¿Por qué UDP?** Por sencillez y por historia: cada petición es un paquete y su respuesta. Si no hay respuesta, el NAS repite (lo has visto: tres intentos y 5 segundos de espera) y, si tiene varios servidores, pasa al siguiente. TACACS+ usa TCP.

**¿Qué pasa si cae el servidor RADIUS?** Nadie se autentica en ningún NAS. En producción hay al menos dos servidores, y los NAS los prueban en orden. Squid, además, recuerda durante un tiempo las credenciales que ya ha validado (`credentialsttl`, 2 horas por defecto): eso le permite seguir funcionando un rato, pero también hace que un cambio de contraseña o una baja no se apliquen al momento en el proxy.

**¿Basic es seguro?** No por sí mismo: la contraseña va en Base64 en cada petición. El proxy debería aceptar las credenciales por un canal cifrado (un proxy HTTPS) o usar autenticación integrada (Kerberos, práctica 3), con la que la contraseña no viaja.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `freeradius -X` termina con `Failed binding to auth address * port 1812 ... Address already in use` | Ya hay un FreeRADIUS en marcha (en otra terminal o como servicio) | Ciérralo con `Ctrl+C` o `service freeradius stop` (o `pkill freeradius`) |
| `freeradius -X` termina con un error de sintaxis en `users` o `clients.conf` | Falta una llave o unas comillas | El error indica el fichero y la línea |
| `radtest` repite la petición y da `No reply from server` | Secreto distinto, el equipo no está en `clients.conf` o FreeRADIUS no está arrancado | Mira `freeradius -X`: `Shared secret is incorrect` o `unknown client`; si no muestra nada, no está escuchando |
| `Access-Reject` con la contraseña buena | La línea de Ana no está al principio de `users`, o tiene un error | `head -3 /etc/freeradius/3.0/users`; `freeradius -X` dice qué entrada coincide |
| `curl` da 403 | Squid no tiene la configuración de `conf.d/radius.conf` o no la has recargado | `squid -k parse` y `service squid reload` |
| `curl` da 407 con la contraseña buena y tarda 10 segundos | El servidor descarta las peticiones del proxy (`Message-Authenticator`) o no está arrancado | Paso 3: `require_message_authenticator = no` en el cliente `proxy` y reinicia FreeRADIUS |
| Después de cambiar la contraseña, el proxy sigue aceptando la antigua | Squid recuerda las credenciales validadas (`credentialsttl`) | `service squid restart` |
| El navegador no muestra la ventana de credenciales | No usa el proxy (configuración no guardada) o la web está en la lista de excepciones | Revisa la configuración de red del navegador: proxy HTTP `127.0.0.1`, puerto `3128`, también para HTTPS |
| `curl` da 503 o no carga con la contraseña buena | El proxy no tiene salida a Internet desde tu equipo | Prueba en proxy: `curl -sI http://example.com` |

## Configurar la práctica de una vez (último recurso)

Si has perdido la configuración (por ejemplo, destruiste el laboratorio), el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez los pasos 1 a 5.

Úsalo solo si no hay otra forma: no explica nada, y el porqué de cada orden está en los pasos.

```bash
cd practicas/p4-radius
./configurar-todo.sh        # pasos 1 a 5
./configurar-todo.sh 2      # solo hasta el paso 2: FreeRADIUS con el proxy como NAS
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Añade a Ana en `users` |
| 2 | Da de alta el proxy en `clients.conf` y arranca FreeRADIUS como servicio (no en modo depuración) |
| 3 | Configura Squid con la autenticación RADIUS y la excepción de `Message-Authenticator` |
| 4 | Nada: es una prueba |
| 5 | Sustituye la contraseña de Ana por su resumen |

- Usa los mismos comandos y ficheros de los pasos. FreeRADIUS queda como servicio: para verlo en modo depuración, `service freeradius stop` y `freeradius -X`.
- Se puede repetir: cada vez borra a Ana y al cliente `proxy` antes de añadirlos.
- Lánzalo desde tu equipo, no dentro de un contenedor, con el laboratorio desplegado.
