# Práctica 6 · Redes inalámbricas (opcional)

Esta práctica opcional cierra la unidad con la seguridad de una red wifi: cómo una red de empresa autentica a sus usuarios con 802.1X y RADIUS, y por qué una contraseña débil en una red doméstica se rompe sin estar conectado a ella.

## Qué vas a aprender

Al terminar sabrás qué protege de verdad el cifrado de una wifi, por qué el cliente debe validar el certificado del servidor de autenticación, en qué se diferencian WPA2 y WPA3 (Enterprise y Personal) y cómo se rompe un *handshake* WPA2-PSK con un diccionario.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Autenticar una wifi de empresa con 802.1X/EAP (PEAP) contra FreeRADIUS | Paso 1 |
| Comprobar por qué el cliente debe validar el certificado del servidor | Paso 2 |
| Autenticar con certificado de cliente (EAP-TLS), sin contraseña | Paso 3 |
| Romper sin conexión un *handshake* WPA2-PSK con `aircrack-ng` | Paso 4 |

## Conceptos clave

Una wifi protegida con WPA cifra el aire para que nadie lea lo que viaja entre el equipo y el punto de acceso (AP). Hay dos formas de decidir **quién** puede entrar y de generar la clave de cifrado:

**WPA-Personal (PSK).** Todos comparten una misma frase de paso (la contraseña de la wifi). A partir de ella y del nombre de la red (SSID) se deriva la clave maestra `PMK = PBKDF2-SHA1(frase, SSID, 4096, 32)`. Es lo normal en casa. Su punto débil: la frase no viaja, pero en el *handshake* de 4 vías (al conectarse un equipo) viajan dos números aleatorios (*nonces*) y un código de integridad (MIC) calculado con la clave. Quien capture ese *handshake* puede **probar frases sin conexión**: por cada candidata calcula la PMK y comprueba el MIC, a toda velocidad y sin tocar la red. Una frase corta o común cae en minutos.

**WPA-Enterprise (802.1X/EAP).** Cada usuario tiene sus propias credenciales y se autentica contra un servidor central (RADIUS), como el proxy de la [práctica 4](../p4-radius/README.md). Ya no hay una contraseña compartida: dar de baja a alguien no obliga a cambiar la wifi de todos, y cada sesión usa una clave distinta. Es lo de `eduroam` y las redes de empresa.

| Papel (802.1X) | Quién es | En esta práctica |
| --- | --- | --- |
| Suplicante | El equipo que quiere conectarse | `ap` (con `eapol_test`) |
| Autenticador | El punto de acceso: deja o no pasar, pero no decide; pregunta al servidor. Es el **NAS**, el cliente de RADIUS | `ap` (con `eapol_test`) |
| Servidor de autenticación | Tiene los usuarios y decide | `radius` (FreeRADIUS) |

**EAP** es el marco en el que viajan esas credenciales. Los métodos que usa una wifi montan antes un **túnel TLS** entre el suplicante y el servidor, igual que HTTPS, para que la contraseña no viaje al descubierto:

- **EAP-PEAP** (o EAP-TTLS): el servidor presenta un certificado, se monta el túnel TLS y **dentro** el usuario envía su contraseña (con MSCHAPv2). Es lo más común.
- **EAP-TLS**: no hay contraseña; el usuario presenta **su propio certificado**. Las dos partes se autentican con certificados. Es lo más fuerte, pero exige repartir certificados a los equipos.

**Por qué importa el certificado del servidor.** El túnel TLS solo protege al usuario si el suplicante **comprueba** que el certificado del servidor es el de su empresa (firmado por su CA, con el nombre esperado). Si no lo comprueba, un atacante monta un AP y un RADIUS falsos con cualquier certificado, el equipo se conecta y entrega dentro del túnel el reto y la respuesta MSCHAPv2 de la víctima, que luego se rompen sin conexión. Es el ataque clásico contra las wifis de empresa mal configuradas (lo hacen herramientas como `hostapd-wpe`).

## Containerlab no tiene radio

En este laboratorio no hay wifi de verdad (los contenedores no pueden crear interfaces de radio). Eso no impide practicar lo que de verdad importa, que no es la radio sino la **autenticación**:

- La parte de empresa se prueba con `eapol_test` (del proyecto `wpa_supplicant`), que hace a la vez de **punto de acceso y de suplicante**: habla EAP con el servidor RADIUS exactamente igual que lo haría un AP real con un cliente conectado. Si `eapol_test` obtiene la clave, un AER real también.
- La parte doméstica se prueba sobre una **captura** de un *handshake* WPA2-PSK. Como no hay radio para capturarlo en directo, lo genera la orden `lab-wpa-captura` (crea un `.pcap` con el *beacon* y el *handshake* válidos para un SSID y una frase), y lo rompe `aircrack-ng` igual que rompería una captura real.

## El escenario

Un servidor RADIUS legítimo, uno falso, el punto de acceso y un atacante. Fichero: `p6-wifi.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud3/</code> y entra en http://localhost:8003).</div>

```
   radius (10.45.0.10)   impostor (10.45.0.20)   atacante (10.45.0.100)
          \                   |                      /
           +--------------- red ------------------+
                              |
                      ap (10.45.0.1)
```

| Equipo | Papel | IP |
| --- | --- | --- |
| radius | Servidor RADIUS legítimo (FreeRADIUS) con su CA y su certificado | 10.45.0.10/24 |
| impostor | Servidor RADIUS falso, con un certificado autofirmado | 10.45.0.20/24 |
| ap | Punto de acceso: con `eapol_test` hace de AP (NAS) y de cliente (suplicante) | 10.45.0.1/24 |
| atacante | Rompe un *handshake* WPA2-PSK con `aircrack-ng` | 10.45.0.100/24 |
| red | Switch | — |

- **FreeRADIUS está instalado sin configurar** en `radius` y en `impostor`, y la configuración se pierde al destruir el laboratorio.
- El `atacante` trabaja **sin conexión**, sobre una captura: no usa la red para romper la frase (así es el ataque real; el atacante solo tuvo que estar cerca un momento para capturar el *handshake*).
- Los equipos se conocen por su nombre (`radius`, `impostor`, `ap`, `atacante`).

## Puesta en marcha

1. Despliega el laboratorio:
   ```bash
   cd practicas/p6-wifi
   sudo containerlab deploy -t p6-wifi.clab.yml
   ```
2. Comprueba que los 5 contenedores están `running`.
3. Abre **dos** terminales en radius (una para el servidor, otra para capturar y probar), una en impostor, dos en ap y una en atacante: `docker exec -it radius bash`, etc.

**Contraseñas.** La usuaria `ana` tiene la contraseña `abc123.`, y las claves privadas que generes se protegen con `abc123.`. El secreto compartido entre el punto de acceso y el servidor RADIUS es `Secreto.NAS.2026`.

Al terminar: `sudo containerlab destroy -t p6-wifi.clab.yml --cleanup`.

## Paso 1: una wifi de empresa con 802.1X (PEAP)

Vas a montar en `radius` un servidor que autentique a `ana` por PEAP, y a conectarte desde `ap` como lo haría un punto de acceso con un cliente.

**El servidor necesita un certificado.** Como en la [práctica 2](../p2-certificados/README.md), creas una CA propia y, con ella, el certificado del servidor RADIUS. El nombre del certificado (`radius.bastionado.isc`) es el que los clientes exigirán después. OpenSSL te pedirá una contraseña para cada clave: pon `abc123.`.

```bash
# en radius (en /trabajo)
openssl req -x509 -newkey rsa:2048 -keyout CA.key -out CA.pem -days 3650 \
  -subj "/O=Bastionado ISC/CN=Bastionado Wifi CA"
openssl req -newkey rsa:2048 -keyout server.key -out server.csr \
  -subj "/O=Bastionado ISC/CN=radius.bastionado.isc" -addext "subjectAltName=DNS:radius.bastionado.isc"
openssl x509 -req -in server.csr -CA CA.pem -CAkey CA.key -CAcreateserial -days 825 \
  -copy_extensions copy -out server.pem
```

FreeRADIUS se ejecuta con el usuario `freerad`, que pertenece al grupo `ssl-cert`. Para que pueda leer la clave privada sin dejarla al alcance de todos (y porque **se niega a arrancar con un certificado que cualquiera pueda escribir**), ajusta el grupo y los permisos:

```bash
# en radius
chgrp ssl-cert server.key server.pem CA.pem
chmod 640 server.key      # la clave: solo su dueño y el grupo ssl-cert
chmod 644 server.pem CA.pem
```

**Configura EAP.** La configuración de EAP está en `/etc/freeradius/3.0/mods-available/eap`. De serie usa el certificado de ejemplo del sistema y el método `md5` (inservible para una wifi). Cámbialo para que use PEAP y tus certificados:

```bash
# en radius
cd /etc/freeradius/3.0
sed -i 's/^\tdefault_eap_type = md5/\tdefault_eap_type = peap/' mods-available/eap
sed -i 's#private_key_password = whatever#private_key_password = abc123.#' mods-available/eap
sed -i 's#private_key_file = /etc/ssl/private/ssl-cert-snakeoil.key#private_key_file = /trabajo/server.key#' mods-available/eap
sed -i 's#certificate_file = /etc/ssl/certs/ssl-cert-snakeoil.pem#certificate_file = /trabajo/server.pem#' mods-available/eap
sed -i 's#ca_file = /etc/ssl/certs/ca-certificates.crt#ca_file = /trabajo/CA.pem#' mods-available/eap
```

`default_eap_type = peap` es el método que ofrece el servidor; dentro de PEAP, FreeRADIUS usa MSCHAPv2 por defecto. `private_key_password` es la contraseña de `server.key` (la que pusiste al crearla).

**Da de alta a la usuaria y al punto de acceso.** `ana` va en el fichero `users` con su contraseña; el punto de acceso (el NAS) va en `clients.conf` con el secreto compartido, igual que el proxy de la práctica 4:

```bash
# en radius
sed -i '1i ana\tCleartext-Password := "abc123."' /etc/freeradius/3.0/mods-config/files/authorize
cat << 'EOF' >> /etc/freeradius/3.0/clients.conf

client ap {
	ipaddr = 10.45.0.1
	secret = Secreto.NAS.2026
	shortname = ap
}
EOF
```

PEAP-MSCHAPv2 necesita la contraseña en claro (`Cleartext-Password`) en el servidor: MSCHAPv2 nunca envía la contraseña, sino un reto y su respuesta, y el servidor tiene que calcular la misma respuesta para compararla. Arranca el servidor en **modo depuración**:

```bash
# en radius (primera terminal)
freeradius -X
```

```
...
Ready to process requests
```

**Conéctate desde el punto de acceso.** En `ap`, `eapol_test` hace de AP y de suplicante. Necesita el certificado de la CA para validar al servidor (cópialo de radius) y un fichero de configuración con las credenciales de `ana`:

```bash
# en ap (en /trabajo), trae la CA del servidor
scp root@radius:/trabajo/CA.pem /trabajo/
```

```bash
# en ap, crea peap.conf
cat << 'EOF' > /trabajo/peap.conf
network={
	ssid="bastionado-corp"
	key_mgmt=WPA-EAP
	eap=PEAP
	identity="ana"
	password="abc123."
	ca_cert="/trabajo/CA.pem"
	phase2="auth=MSCHAPV2"
	domain_suffix_match="radius.bastionado.isc"
}
EOF
```

`ca_cert` y `domain_suffix_match` son la parte importante: el cliente solo seguirá si el servidor presenta un certificado **firmado por esa CA** y con el nombre `radius.bastionado.isc`. Lanza la autenticación (`-a` es el servidor RADIUS; `-s`, el secreto compartido del NAS):

```bash
# en ap (segunda terminal)
eapol_test -c /trabajo/peap.conf -a 10.45.0.10 -s Secreto.NAS.2026
```

```
...
CTRL-EVENT-EAP-SUCCESS EAP authentication completed successfully
EAPOL: Successfully fetched key (len=32)
MPPE keys OK: 1  mismatch: 0
SUCCESS
```

`SUCCESS`, y `eapol_test` obtiene una clave (`len=32`): esa es la PMK que el AP y el cliente usarían para cifrar la wifi, distinta en cada sesión. En la terminal de `freeradius -X` verás toda la conversación: el túnel TLS (`eap_peap`), el `User-Name = "ana"` y, al final, `Login OK: [ana]` y el `Access-Accept`.

## Paso 2: por qué el cliente debe validar el certificado

Vas a montar un servidor RADIUS **falso** en `impostor`, con un certificado autofirmado (no firmado por tu CA), y a ver qué pasa cuando el cliente valida y cuando no.

```bash
# en impostor (en /trabajo): certificado autofirmado, con el MISMO nombre que el bueno
openssl req -x509 -newkey rsa:2048 -keyout falso.key -out falso.pem -days 825 \
  -subj "/O=Red Falsa/CN=radius.bastionado.isc" -addext "subjectAltName=DNS:radius.bastionado.isc"
chgrp ssl-cert falso.key falso.pem && chmod 640 falso.key && chmod 644 falso.pem
```

Configura su EAP igual que el del servidor bueno, pero con su propio certificado (como no tiene CA, su `ca_file` es su propio certificado), y date de alta el mismo punto de acceso:

```bash
# en impostor
cd /etc/freeradius/3.0
sed -i 's/^\tdefault_eap_type = md5/\tdefault_eap_type = peap/' mods-available/eap
sed -i 's#private_key_password = whatever#private_key_password = abc123.#' mods-available/eap
sed -i 's#private_key_file = /etc/ssl/private/ssl-cert-snakeoil.key#private_key_file = /trabajo/falso.key#' mods-available/eap
sed -i 's#certificate_file = /etc/ssl/certs/ssl-cert-snakeoil.pem#certificate_file = /trabajo/falso.pem#' mods-available/eap
sed -i 's#ca_file = /etc/ssl/certs/ca-certificates.crt#ca_file = /trabajo/falso.pem#' mods-available/eap
cat << 'EOF' >> clients.conf

client ap {
	ipaddr = 10.45.0.1
	secret = Secreto.NAS.2026
	shortname = ap
}
EOF
freeradius -X
```

**Primero, un cliente que NO valida.** Es el error de configuración habitual: el usuario (o una configuración descuidada) acepta cualquier certificado. En `ap`, crea una configuración **sin** `ca_cert`:

```bash
# en ap
cat << 'EOF' > /trabajo/peap-sinvalidar.conf
network={
	ssid="bastionado-corp"
	key_mgmt=WPA-EAP
	eap=PEAP
	identity="ana"
	password="abc123."
	phase2="auth=MSCHAPV2"
}
EOF
eapol_test -c /trabajo/peap-sinvalidar.conf -a 10.45.0.20 -s Secreto.NAS.2026
```

El cliente se conecta al servidor **falso** sin rechistar. En la terminal de `freeradius -X` del `impostor` verás que ha llegado hasta MSCHAPv2 y tiene lo que buscaba:

```
(6) mschap: Creating challenge hash with username: ana
(6) mschap: Client is using MS-CHAPv2
(6) mschap: ERROR: FAILED: No NT-Password.  Cannot perform authentication
```

El servidor falso no conoce la contraseña de `ana` (por eso falla al final), pero **ya tiene lo que necesita**: el nombre de la usuaria y su reto y respuesta MSCHAPv2. Con ellos, una herramienta como `asleap` prueba frases sin conexión hasta dar con la contraseña. El cliente ha entregado las credenciales a un desconocido solo por no mirar su certificado.

**Ahora, un cliente que SÍ valida.** Repite con `peap.conf`, que sí lleva `ca_cert` y `domain_suffix_match`, contra el `impostor`:

```bash
# en ap
eapol_test -c /trabajo/peap.conf -a 10.45.0.20 -s Secreto.NAS.2026
```

```
CTRL-EVENT-EAP-TLS-CERT-ERROR reason=1 depth=0 subject='/O=Red Falsa/CN=radius.bastionado.isc' err='self-signed certificate'
OpenSSL: openssl_handshake ... error:0A000086:SSL routines::certificate verify failed
EAP: Received EAP-Failure
...
FAILURE
```

`FAILURE`, y el túnel TLS **ni siquiera se abre**: el certificado del impostor no está firmado por la CA de confianza. En el `freeradius -X` del impostor no aparece ningún `mschap`: no ha visto nada de `ana`. Validar el certificado del servidor es lo que convierte a WPA-Enterprise en seguro; sin esa comprobación, el cifrado de la wifi no sirve de nada.

**WPA3-Enterprise** no cambia este esquema (sigue usando 802.1X/EAP y RADIUS), pero obliga a usar PMF (ver paso 4) y añade un **modo de 192 bits** para entornos muy exigentes, que impone criptografía fuerte de punta a punta: EAP-TLS obligatorio, curvas y cifrados concretos (AES-256-GCM, SHA-384) y certificados de al menos 3072 bits o curva P-384. En la práctica, un AP real hace exactamente lo que ha hecho aquí `eapol_test`: reenvía el EAP entre el cliente y el RADIUS.

## Paso 3: EAP-TLS con certificado de cliente

Con PEAP, el usuario se autentica con una contraseña (que se puede robar o adivinar). Con **EAP-TLS** se autentica con un certificado: no hay contraseña que robar. Vas a emitir, con tu CA, un certificado para `ana` y a usarlo.

```bash
# en radius (en /trabajo)
openssl req -newkey rsa:2048 -keyout ana.key -out ana.csr \
  -subj "/O=Bastionado ISC/CN=ana"
printf 'extendedKeyUsage=clientAuth\n' > ext.cnf
openssl x509 -req -in ana.csr -CA CA.pem -CAkey CA.key -CAcreateserial -days 825 \
  -extfile ext.cnf -out ana.crt
```

`extendedKeyUsage=clientAuth` marca el certificado como de cliente. El servidor no necesita ningún cambio: ya tiene la CA (`ca_file`), así que acepta cualquier certificado de cliente que esa CA haya firmado. Lleva la clave y el certificado de `ana` al punto de acceso y crea la configuración EAP-TLS:

```bash
# en ap
scp root@radius:/trabajo/ana.key root@radius:/trabajo/ana.crt /trabajo/
cat << 'EOF' > /trabajo/eaptls.conf
network={
	ssid="bastionado-corp"
	key_mgmt=WPA-EAP
	eap=TLS
	identity="ana"
	ca_cert="/trabajo/CA.pem"
	client_cert="/trabajo/ana.crt"
	private_key="/trabajo/ana.key"
	private_key_passwd="abc123."
	domain_suffix_match="radius.bastionado.isc"
}
EOF
eapol_test -c /trabajo/eaptls.conf -a 10.45.0.10 -s Secreto.NAS.2026
```

```
...
CTRL-EVENT-EAP-SUCCESS EAP authentication completed successfully
SUCCESS
```

`SUCCESS` sin ninguna contraseña: las dos partes se han autenticado con certificados. En `freeradius -X` verás el cifrado negociado (`TLS-Session-Cipher-Suite = "ECDHE-RSA-AES256-GCM-SHA384"`).

**Un certificado que la CA no ha firmado no vale.** Crea en `ap` un certificado autofirmado (como haría un atacante) y prueba:

```bash
# en ap
openssl req -x509 -newkey rsa:2048 -keyout falsa.key -out falsa.crt -days 825 -noenc \
  -subj "/O=Impostora/CN=ana" -addext "extendedKeyUsage=clientAuth"
cat << 'EOF' > /trabajo/eaptls-falsa.conf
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
EOF
eapol_test -c /trabajo/eaptls-falsa.conf -a 10.45.0.10 -s Secreto.NAS.2026
```

```
...
FAILURE
```

El servidor rechaza el certificado porque no lo ha firmado su CA (`freeradius -X`: `Failed continuing EAP TLS ... EAP sub-module failed`). La autenticación es mutua: el cliente valida al servidor y el servidor valida al cliente.

## Paso 4: romper un WPA2-PSK sin conexión

Dejas la red de empresa y pasas a una red doméstica con WPA2-PSK. Vas a ponerte en el lugar del atacante: capturaste (o, aquí, generaste) el *handshake* de una red y vas a probar frases sin conexión.

Genera en `atacante` la captura de una red `bastionado-casa` cuya contraseña es `familia2024` (una frase corta y previsible, como tantas):

```bash
# en atacante (en /trabajo)
lab-wpa-captura bastionado-casa "familia2024" captura.pcap
```

```
[lab-wpa-captura] captura.pcap: beacon de "bastionado-casa" y handshake de 4 vias (2 mensajes)
```

`captura.pcap` es lo que un atacante obtiene escuchando el aire unos segundos mientras alguien se conecta a la red: el *beacon* del AP (que da el SSID) y el *handshake* de 4 vías. No hace falta estar dentro de la red ni conocer la contraseña para capturarlo. Prepara un diccionario (en un ataque real serían millones de frases; aquí bastan unas pocas) y pásaselo a `aircrack-ng`:

```bash
# en atacante
printf '12345678\nadmin123\nfamilia2024\ncontrasena\nverano2023\n' > diccionario.txt
aircrack-ng -w diccionario.txt captura.pcap
```

```
   #  BSSID              ESSID                     Encryption
   1  02:00:00:00:AA:00  bastionado-casa           WPA (1 handshake)
...
                               KEY FOUND! [ familia2024 ]
```

`aircrack-ng` prueba cada frase del diccionario: calcula su PMK con el SSID, deriva la clave y comprueba si el MIC del *handshake* coincide. Todo **sin conexión** y a cientos de miles de frases por segundo. La contraseña débil cae enseguida.

**Una frase larga aguanta.** Genera la misma red pero con una frase larga y aleatoria, y prueba con el mismo diccionario:

```bash
# en atacante
lab-wpa-captura bastionado-casa "mko0-Nji9-bhu8-vfr4" fuerte.pcap
aircrack-ng -w diccionario.txt fuerte.pcap
```

```
                               KEY NOT FOUND
```

El *handshake* es igual de capturable, pero la frase no está en el diccionario y probar todas las combinaciones posibles llevaría millones de años. Contra el ataque sin conexión, la única defensa de WPA2-PSK es una **frase larga e impredecible**.

**WPA3-Personal (SAE)** resuelve el problema de raíz: en lugar del *handshake* de 4 vías, usa SAE (*Simultaneous Authentication of Equals*, un intercambio tipo Dragonfly). De la captura ya no se puede probar frases sin conexión: cada intento obliga a hablar con el AP, que así puede frenar y detectar los ataques. Una frase débil con WPA3 sigue siendo mala idea, pero deja de romperse en diez minutos desde un portátil.

## Cuestiones de la práctica explicadas

**¿Qué protege el cifrado de la wifi y qué no?** Protege lo que viaja por el aire entre el equipo y el AP de quien escuche cerca. No protege de una contraseña débil (PSK) ni de un servidor de autenticación falso (Enterprise sin validar el certificado): en los dos casos el atacante no rompe el cifrado, se cuela por la autenticación.

**¿Por qué `eapol_test` hace de AP y de cliente a la vez?** Porque en 802.1X el AP (autenticador) no decide nada: solo transporta el EAP entre el cliente y el RADIUS. Lo que se prueba aquí es esa conversación EAP-RADIUS, que es idéntica con `eapol_test` o con un AP real; la radio que falta solo afecta al tramo cliente-AP, no a la autenticación.

**¿PEAP o EAP-TLS?** PEAP es más cómodo (basta un usuario y una contraseña), pero depende de que el cliente valide bien el certificado del servidor y de la fortaleza de la contraseña. EAP-TLS es más seguro (nada de contraseñas) pero obliga a emitir, repartir y revocar un certificado por equipo. Muchas empresas usan PEAP con contraseñas fuertes y `domain_suffix_match` bien puesto; las más exigentes, EAP-TLS.

**¿Por qué el *handshake* se puede atacar sin conexión?** Porque contiene todo lo necesario para verificar una frase candidata (los *nonces* y el MIC) sin volver a hablar con el AP. El atacante no prueba contra la red (que lo frenaría), sino contra su copia de la captura, a la velocidad de su ordenador. Por eso una frase de 8 caracteres comunes no basta.

**¿Qué más endurece un AP, además de la contraseña?** La configuración recomendada hoy:

- **WPA3**, o WPA2/WPA3 en modo de transición si hay equipos antiguos; nunca WPA ni WEP.
- **PMF (802.11w)** activado: protege las tramas de gestión (las de asociación y desconexión), que en WPA2 van sin autenticar y permiten expulsar a un cliente para forzar un nuevo *handshake* o montar un AP gemelo. WPA3 lo exige.
- **WPS desactivado**: su PIN de 8 dígitos se rompe por fuerza bruta y salta toda la fortaleza de la contraseña.
- **Red de invitados aislada** de la red interna, y **firmware actualizado**.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `freeradius -X` termina con `Refusing to start due to insecure configuration` | El certificado o la clave tienen permisos de escritura para todos | Paso 1: `chmod 644 server.pem CA.pem` y `chmod 640 server.key` |
| `freeradius -X` termina con `Failed ... SSL context` y `Permission denied` | `freerad` no puede leer la clave privada | `chgrp ssl-cert server.key` y `chmod 640 server.key` |
| `eapol_test` da `FAILURE` validando contra el servidor **bueno** | El nombre del certificado no coincide con `domain_suffix_match`, o la CA copiada no es la correcta | Comprueba el `CN` del certificado y que `/trabajo/CA.pem` en `ap` es el de `radius` |
| `eapol_test` se queda parado y da `No reply` | FreeRADIUS no está arrancado, el secreto no coincide o el `ap` no está en `clients.conf` | Mira `freeradius -X`: `Ready to process` y, al llegar la petición, nada de `unknown client` |
| `freeradius -X`: `Login incorrect ... No Cleartext-Password` | Falta la línea de `ana` en `users`, o no es la primera | `head -3 /etc/freeradius/3.0/users` |
| `aircrack-ng` dice `No valid WPA handshakes found` | La captura no es la generada o está incompleta | Vuelve a crearla con `lab-wpa-captura` |
| `scp` pregunta por una huella y se queda esperando | Primera conexión al equipo | Responde `yes`; la contraseña de `root` es `abc123.` |

## Configurar la práctica de una vez (último recurso)

Si has perdido la configuración (por ejemplo, destruiste el laboratorio), el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez los pasos 1 a 4.

Úsalo solo si no hay otra forma: no explica nada, y el porqué de cada orden está en los pasos.

```bash
cd practicas/p6-wifi
./configurar-todo.sh        # pasos 1 a 4
./configurar-todo.sh 2      # solo hasta el paso 2: el RADIUS falso
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | CA y certificado en radius, EAP con PEAP, `ana` y el `ap`, y `peap.conf` en ap |
| 2 | Certificado autofirmado y EAP en impostor, y `peap-sinvalidar.conf` en ap |
| 3 | Certificado de cliente de `ana` y las configuraciones EAP-TLS en ap |
| 4 | Captura con frase débil, captura con frase larga y diccionario en atacante |

- Usa los mismos comandos y ficheros de los pasos. Los servidores RADIUS quedan en modo depuración (`freeradius -X`) en segundo plano, con el registro en `/trabajo/radius.log` y `/trabajo/impostor.log`.
- Se puede repetir: cada paso rehace su configuración.
- Lánzalo desde tu equipo, no dentro de un contenedor, con el laboratorio desplegado.
