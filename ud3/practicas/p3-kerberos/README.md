# Práctica 3 · Autenticación: Kerberos

En esta práctica montarás un reino Kerberos con su servidor de claves (KDC) y conseguirás que una usuaria entre por SSH en un servidor sin escribir su contraseña y sin que ninguna contraseña viaje por la red.

## Qué vas a aprender

Al terminar sabrás qué es un tique de Kerberos, qué papel tienen el KDC, el TGT y los tiques de servicio, cómo se da de alta un servicio con una *keytab* y por qué la preautenticación importa.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Configurar el reino Kerberos en los tres equipos y crear la base de datos del KDC | Paso 1 |
| Crear los principales de la usuaria y del servidor, y la *keytab* del servidor | Paso 2 |
| Configurar SSH para aceptar Kerberos | Paso 3 |
| Obtener un tique, entrar por SSH con él y ver el intercambio en una captura | Paso 4 |
| Delegar el tique en el servidor | Paso 5 |
| Ver qué protege la preautenticación | Paso 6 |

## Conceptos clave

**El problema.** Con contraseñas, cada servicio (SSH, correo, ficheros) recibe la contraseña del usuario y la comprueba. Cada uno es un punto donde robarla, y el usuario la escribe una y otra vez. Kerberos centraliza la autenticación en un servidor de confianza, el **KDC** (*Key Distribution Center*), y los servicios nunca ven la contraseña: reciben **tiques** cifrados que demuestran que el usuario ya se autenticó.

**Reino y principales.** Un **reino** (*realm*) es el ámbito de un KDC; se escribe en mayúsculas, normalmente como el dominio: `BASTIONADO.ISC`. Cada identidad del reino es un **principal**: usuarios (`ana@BASTIONADO.ISC`) y servicios (`host/servidor.bastionado.isc@BASTIONADO.ISC`, el servicio `host`, que incluye SSH, de ese equipo). El KDC guarda una clave secreta por principal: la de un usuario sale de su contraseña; la de un servicio es aleatoria y se guarda en una **keytab** en el servidor.

**Los dos intercambios.**

| Intercambio | Qué se pide | Qué devuelve el KDC | Cuándo |
| --- | --- | --- | --- |
| AS (*Authentication Service*) | Un **TGT** (*Ticket Granting Ticket*) | El TGT y una clave de sesión cifrada con la clave de la usuaria: solo quien sabe la contraseña puede usarla | Una vez, al iniciar la sesión (`kinit`) |
| TGS (*Ticket Granting Service*) | Un tique para un servicio concreto, presentando el TGT | El **tique de servicio**, cifrado con la clave del servicio | Una vez por servicio, sin volver a pedir la contraseña |

El cliente presenta el tique de servicio al servidor SSH, que lo descifra con su keytab: si puede, el tique lo emitió el KDC y la usuaria es quien dice. Es el **inicio de sesión único** (SSO): una contraseña al empezar el día y acceso a todos los servicios del reino. Es el mecanismo de autenticación de Active Directory.

**Los tiques caducan.** Un TGT dura unas horas (10 en esta práctica). Por eso los relojes de todos los equipos deben estar sincronizados: con más de 5 minutos de diferencia, el KDC rechaza las peticiones (`Clock skew too great`), para que no se puedan reutilizar tiques capturados.

## El escenario

El KDC, el servidor SSH y el cliente. Fichero: `p3-kerberos.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud3/</code> y entra en http://localhost:8003).</div>

```
   kdc (10.42.0.10)   servidor (10.42.0.20)   cliente (10.42.0.100)
          \                  |                  /
           +---------------- red --------------+
```

| Equipo | Papel | Nombre | IP |
| --- | --- | --- | --- |
| kdc | KDC y administración del reino | `kdc.bastionado.isc` | 10.42.0.10/24 |
| servidor | Servidor SSH que acepta Kerberos | `servidor.bastionado.isc` | 10.42.0.20/24 |
| cliente | Equipo de la usuaria | `cliente.bastionado.isc` | 10.42.0.100/24 |
| red | Switch | — | — |

- **Kerberos depende de los nombres.** El tique se pide para `host/servidor.bastionado.isc`: hay que conectarse por ese nombre exacto, no por IP ni por `servidor`. Los tres equipos los resuelven con `/etc/hosts`, con el nombre completo primero.
- **Los paquetes de Kerberos están instalados sin configurar**, y la configuración se pierde al destruir el laboratorio.
- **Los relojes coinciden**: todos los contenedores usan el reloj de tu equipo.
- Los ficheros se pasan con `scp`, usuario `root` y contraseña `abc123.` (ver [Trabajar en el laboratorio](../../docs/laboratorio.md)).

**Cambios respecto a la práctica con docker compose.** El reino se llama `BASTIONADO.ISC`, como el dominio, y el servidor usa su nombre completo (`host/servidor.bastionado.isc`), que es lo que espera SSH. `krb5.conf` se escribe a mano en lugar de con `dpkg-reconfigure krb5-config`: el asistente no cambia un fichero que ya existe y así se ve qué hace cada línea. La usuaria tiene contraseña en lugar de keytab: es lo normal para una persona, y permite comprobar que la contraseña no viaja. Las keytab no pasan por una carpeta compartida sino por `scp`, y la del cliente desaparece. Se añaden la delegación del tique y la preautenticación.

## Puesta en marcha

1. Despliega el laboratorio:
   ```bash
   cd practicas/p3-kerberos
   sudo containerlab deploy -t p3-kerberos.clab.yml
   ```
2. Comprueba que los 4 contenedores están `running`.
3. Abre una terminal en cada equipo: `docker exec -it kdc bash`, `docker exec -it servidor bash` y `docker exec -it cliente bash`. Para las capturas, abre una segunda terminal en kdc.

**Contraseñas.** `abc123.` para la clave maestra del KDC, la usuaria `ana` y `scp`.

Al terminar: `sudo containerlab destroy -t p3-kerberos.clab.yml --cleanup`.

## Paso 1: el reino

**En los tres equipos**, escribe la configuración de Kerberos. Es la misma en todos:

```bash
# en kdc, en servidor y en cliente
cat << 'EOF' > /etc/krb5.conf
[libdefaults]
    default_realm = BASTIONADO.ISC
    rdns = false
    dns_lookup_kdc = false
    forwardable = true

[realms]
    BASTIONADO.ISC = {
        kdc = kdc.bastionado.isc
        admin_server = kdc.bastionado.isc
    }

[domain_realm]
    .bastionado.isc = BASTIONADO.ISC
    bastionado.isc = BASTIONADO.ISC
EOF
```

| Línea | Qué hace |
| --- | --- |
| `default_realm` | El reino que se usa si no se indica otro: `kinit ana` es `ana@BASTIONADO.ISC` |
| `rdns = false` | No usar DNS inverso para averiguar el nombre del servidor: se usa el nombre tal como lo escribes |
| `dns_lookup_kdc = false` | No buscar el KDC en DNS: está en `[realms]` |
| `forwardable = true` | Pedir tiques que se puedan delegar (paso 5) |
| `[realms]` | Dónde está el KDC del reino y su servidor de administración |
| `[domain_realm]` | A qué reino pertenecen los equipos de `bastionado.isc` |

Ahora, **solo en kdc**, prepara la configuración del propio KDC y crea el reino. El `kdc.conf` de Debian trae su configuración para un reino de ejemplo, `EXAMPLE.COM`: si no se cambia, el reino nuevo se crea con los valores por defecto, sin preautenticación (paso 6).

```bash
# en kdc
sed -i 's/EXAMPLE.COM/BASTIONADO.ISC/' /etc/krb5kdc/kdc.conf
grep -A12 "BASTIONADO.ISC = {" /etc/krb5kdc/kdc.conf
krb5_newrealm
```

```
    BASTIONADO.ISC = {
        database_name = /var/lib/krb5kdc/principal
        admin_keytab = FILE:/etc/krb5kdc/kadm5.keytab
        acl_file = /etc/krb5kdc/kadm5.acl
        key_stash_file = /etc/krb5kdc/stash
        kdc_ports = 750,88
        max_life = 10h 0m 0s
        max_renewable_life = 7d 0h 0m 0s
        #master_key_type = aes256-cts
        #supported_enctypes = aes256-cts:normal aes128-cts:normal
        default_principal_flags = +preauth
    }
...
Initializing database '/var/lib/krb5kdc/principal' for realm 'BASTIONADO.ISC',
master key name 'K/M@BASTIONADO.ISC'
You will be prompted for the database Master Password.
It is important that you NOT FORGET this password.
Enter KDC database master key: 
Re-enter KDC database master key to verify: 
Starting Kerberos KDC: krb5kdc.
Starting Kerberos administrative servers: kadmind.
...
```

`krb5_newrealm` crea la base de datos del KDC, cifrada con la **clave maestra** que te pide (`abc123.`), la guarda en `/etc/krb5kdc/stash` para que el KDC arranque sin preguntarla, y arranca el KDC (`krb5kdc`, puerto 88) y el servidor de administración (`kadmind`). La base de datos contiene la clave de cada principal: **el KDC es el equipo más valioso de la red**. Quien lo controle puede hacerse pasar por cualquiera.

## Paso 2: los principales y la keytab

Sigue en **kdc**. `kadmin.local` administra la base de datos directamente, como root del KDC. Crea la usuaria, con contraseña, y el servicio del servidor, con clave aleatoria:

```bash
# en kdc
kadmin.local -q "addprinc ana"
kadmin.local -q "addprinc -randkey host/servidor.bastionado.isc"
kadmin.local -q "listprincs"
```

```
Authenticating as principal root/admin@BASTIONADO.ISC with password.
No policy specified for ana@BASTIONADO.ISC; defaulting to no policy
Enter password for principal "ana@BASTIONADO.ISC": 
Re-enter password for principal "ana@BASTIONADO.ISC": 
Principal "ana@BASTIONADO.ISC" created.
...
Principal "host/servidor.bastionado.isc@BASTIONADO.ISC" created.
...
K/M@BASTIONADO.ISC
ana@BASTIONADO.ISC
host/servidor.bastionado.isc@BASTIONADO.ISC
kadmin/admin@BASTIONADO.ISC
kadmin/changepw@BASTIONADO.ISC
krbtgt/BASTIONADO.ISC@BASTIONADO.ISC
```

| Principal | Qué es |
| --- | --- |
| `K/M` | La clave maestra de la base de datos |
| `krbtgt/BASTIONADO.ISC` | La clave con la que el KDC cifra los TGT. Quien la robe puede fabricar TGT para cualquiera (el ataque *golden ticket* en Active Directory) |
| `kadmin/...` | Los servicios de administración |
| `ana` | La usuaria: su clave sale de su contraseña |
| `host/servidor.bastionado.isc` | El servidor SSH: clave aleatoria (`-randkey`), porque nadie tiene que escribirla |

Mira los datos de Ana:

```bash
# en kdc
kadmin.local -q "getprinc ana"
```

```
Principal: ana@BASTIONADO.ISC
...
Maximum ticket life: 0 days 10:00:00
...
Key: vno 1, aes256-cts-hmac-sha1-96
Key: vno 1, aes128-cts-hmac-sha1-96
MKey: vno 1
Attributes: REQUIRES_PRE_AUTH
```

El KDC no guarda la contraseña, sino claves derivadas de ella para cada tipo de cifrado (AES de 256 y 128 bits). `REQUIRES_PRE_AUTH` viene de `default_principal_flags = +preauth` (paso 6).

El servidor necesita su clave para descifrar los tiques. Expórtala a una keytab y envíala:

```bash
# en kdc
kadmin.local -q "ktadd -k /root/servidor.keytab host/servidor.bastionado.isc"
scp /root/servidor.keytab root@servidor:/etc/krb5.keytab
rm /root/servidor.keytab
```

```
Entry for principal host/servidor.bastionado.isc with kvno 2, encryption type aes256-cts-hmac-sha1-96 added to keytab WRFILE:/root/servidor.keytab.
Entry for principal host/servidor.bastionado.isc with kvno 2, encryption type aes128-cts-hmac-sha1-96 added to keytab WRFILE:/root/servidor.keytab.
```

`ktadd` genera una clave nueva para el principal (por eso `kvno 2`, versión 2 de la clave) y la escribe en la keytab. **La keytab equivale a la contraseña del servidor**: quien la tenga puede descifrar los tiques para ese servicio y hacerse pasar por él. Por eso viaja por `scp` y se borra la copia del KDC.

## Paso 3: SSH con Kerberos

En **servidor**, protege la keytab y comprueba lo que contiene:

```bash
# en servidor
chmod 600 /etc/krb5.keytab
klist -k /etc/krb5.keytab
```

```
Keytab name: FILE:/etc/krb5.keytab
KVNO Principal
---- --------------------------------------------------------------------------
   2 host/servidor.bastionado.isc@BASTIONADO.ISC
   2 host/servidor.bastionado.isc@BASTIONADO.ISC
```

`/etc/krb5.keytab` es donde los servicios buscan su clave por defecto. Crea la cuenta local de Ana, **sin contraseña**: Kerberos dice quién es, pero el sistema necesita su cuenta (UID, carpeta personal, shell).

```bash
# en servidor
useradd -m -s /bin/bash ana
grep ^ana /etc/shadow
```

```
ana:!:20791:0:99999:7:::
```

El `!` en el campo de la contraseña significa que no tiene: no puede entrar con contraseña. Activa Kerberos en el servidor SSH (GSSAPI es la interfaz con la que los programas usan Kerberos) y reinícialo:

```bash
# en servidor
sed -i 's/^#GSSAPIAuthentication no/GSSAPIAuthentication yes/' /etc/ssh/sshd_config
grep ^GSSAPI /etc/ssh/sshd_config
sshd -t && service ssh restart
```

```
GSSAPIAuthentication yes
Restarting OpenBSD Secure Shell server: sshd.
```

En el cliente no hace falta tocar nada: el `ssh_config` de Debian ya trae `GSSAPIAuthentication yes`.

## Paso 4: el tique y el acceso

En la segunda terminal de **kdc**, captura el tráfico de Kerberos (puerto 88):

```bash
# en kdc
tshark -i eth0 -f "port 88"
```

En **cliente**, pide un TGT como Ana y míralo:

```bash
# en cliente
kinit ana
klist
```

```
Password for ana@BASTIONADO.ISC: 
Ticket cache: FILE:/tmp/krb5cc_0
Default principal: ana@BASTIONADO.ISC

Valid starting     Expires            Service principal
12/04/26 23:54:01  12/05/26 09:54:01  krbtgt/BASTIONADO.ISC@BASTIONADO.ISC
	renew until 12/05/26 23:54:01
```

Tienes un TGT (`krbtgt/...`) válido 10 horas, guardado en `/tmp/krb5cc_0`. Ahora entra en el servidor:

```bash
# en cliente
ssh ana@servidor.bastionado.isc
```

La primera vez pregunta por la huella del servidor (`yes`). **No pide contraseña**: estás en `ana@servidor`. Sal con `exit` y vuelve a mirar los tiques:

```bash
# en cliente
klist
```

```
Valid starting     Expires            Service principal
12/04/26 23:54:01  12/05/26 09:54:01  krbtgt/BASTIONADO.ISC@BASTIONADO.ISC
	renew until 12/05/26 23:54:01
12/04/26 23:54:01  12/05/26 09:54:01  host/servidor.bastionado.isc@BASTIONADO.ISC
	renew until 12/05/26 23:54:01
```

Hay un segundo tique: el del servicio `host/servidor.bastionado.isc`. La captura de kdc muestra cómo se consiguieron:

```
    1 0.000000000  10.42.0.100 → 10.42.0.10   KRB5 229 AS-REQ
    2 0.000724952   10.42.0.10 → 10.42.0.100  KRB5 283 KRB Error: KRB5KDC_ERR_PREAUTH_REQUIRED
    3 0.008915896  10.42.0.100 → 10.42.0.10   KRB5 324 AS-REQ
    4 0.013514286   10.42.0.10 → 10.42.0.100  KRB5 842 AS-REP
    5 0.148334730  10.42.0.100 → 10.42.0.10   KRB5 1079 TGS-REQ
    6 0.149226443   10.42.0.10 → 10.42.0.100  KRB5 1050 TGS-REP
```

- **AS-REQ / AS-REP** (`kinit`): el KDC exige preautenticación, el cliente la envía y recibe el TGT.
- **TGS-REQ / TGS-REP** (`ssh`): el cliente presenta el TGT y recibe el tique para el servidor. **No ha hecho falta la contraseña.**
- La conexión SSH va directamente del cliente al servidor; el KDC no participa.

En ningún paquete va la contraseña: la contraseña solo sirve, en el cliente, para obtener la clave que descifra la respuesta del KDC. Compruébalo: `tshark -i eth0 -f "port 88" -V | grep -i abc123` no encuentra nada.

Destruye los tiques y prueba otra vez:

```bash
# en cliente
kdestroy
ssh ana@servidor.bastionado.isc
```

```
ana@servidor.bastionado.isc: Permission denied (publickey,gssapi-keyex,gssapi-with-mic,password).
```

Sin tique no hay acceso, y Ana no tiene contraseña en el servidor. Prueba también `ssh ana@10.42.0.20` con un tique: tampoco entra, porque el cliente pediría un tique para un nombre que no existe en el reino. Vuelve a hacer `kinit ana` para el paso siguiente.

## Paso 5: delegar el tique

Dentro del servidor, Ana no tiene ningún tique: si desde allí quisiera entrar en otro servicio del reino, tendría que hacer `kinit` otra vez. Con la **delegación**, el cliente envía al servidor una copia de su TGT:

```bash
# en cliente
ssh -o GSSAPIDelegateCredentials=yes ana@servidor.bastionado.isc klist
```

```
Ticket cache: FILE:/tmp/krb5cc_1000_k5LhBPlHT1
Default principal: ana@BASTIONADO.ISC

Valid starting     Expires            Service principal
12/04/26 23:54:19  12/05/26 09:54:19  krbtgt/BASTIONADO.ISC@BASTIONADO.ISC
	renew until 12/05/26 23:54:19
```

Ahora Ana tiene un TGT en el servidor. Es cómodo, pero **el servidor puede usarlo para hacerse pasar por Ana** ante cualquier servicio del reino hasta que caduque. Solo se debe delegar en servidores de total confianza: por eso `GSSAPIDelegateCredentials` viene desactivado por defecto (el enunciado original lo activaba para todos los servidores en `ssh_config`). La delegación solo es posible porque el TGT es *forwardable* (`forwardable = true` en `krb5.conf`; `klist -f` muestra la marca `F`).

## Paso 6: la preautenticación

Mira otra vez las dos primeras líneas de la captura del paso 4: el KDC contestó al primer AS-REQ con `PREAUTH_REQUIRED`. Con la preautenticación, el cliente tiene que demostrar que conoce la contraseña (cifra la hora actual con su clave) **antes** de que el KDC le dé nada. Quita ese requisito a Ana y repite el `kinit` con la captura en marcha:

```bash
# en kdc
kadmin.local -q "modprinc -requires_preauth ana"
```

```bash
# en cliente
kdestroy
kinit ana
```

```
    1 0.000000000  10.42.0.100 → 10.42.0.10   KRB5 229 AS-REQ
    2 0.001653661   10.42.0.10 → 10.42.0.100  KRB5 881 AS-REP
```

Ahora el KDC entrega el AS-REP al primero que lo pida. Y el AS-REP lleva una parte cifrada con la clave de Ana, es decir, con su contraseña: un atacante puede pedirlo sin saber nada y probar contraseñas contra él en su propio equipo, sin límite de intentos ni registros en el KDC. Es el ataque **AS-REP roasting**, habitual contra cuentas de Active Directory con la preautenticación desactivada. Vuelve a activarla:

```bash
# en kdc
kadmin.local -q "modprinc +requires_preauth ana"
```

Sin el cambio de `kdc.conf` del paso 1, todos los principales se habrían creado así.

## Cuestiones de la práctica explicadas

**¿Por qué no viaja la contraseña?** Porque el KDC y el cliente comparten un secreto derivado de ella: el KDC cifra la respuesta con ese secreto y el cliente la descifra con la contraseña que escribe. Si la contraseña es incorrecta, el cliente no puede descifrar la respuesta (`kinit: Password incorrect`). Nadie más en la red puede usar esa respuesta sin conocer la contraseña.

**¿Qué ganan los servidores?** No reciben ni guardan contraseñas: un servidor comprometido no revela la contraseña de quienes entran en él. Y los usuarios no la escriben en cada servicio, así que hay menos ocasiones de que se la roben (una web falsa, un registro de teclas en un servidor comprometido).

**¿Cuál es el punto débil?** El KDC: tiene las claves de todos. Y los tiques: un TGT robado del equipo de un usuario (`/tmp/krb5cc_0`) permite hacerse pasar por él hasta que caduque, sin conocer su contraseña (*pass-the-ticket*). Por eso caducan en horas y la caché solo la lee su dueño.

**¿Por qué hay que conectarse por el nombre completo?** Porque el cliente pide al KDC un tique para `host/<nombre>`, y el KDC solo tiene el principal `host/servidor.bastionado.isc`. Con `rdns = false`, el nombre es el que escribes; con `rdns = true`, el cliente lo buscaría por DNS inverso, que un atacante podría falsear.

**¿Por qué importa el reloj?** Los tiques y la preautenticación llevan la hora. El KDC rechaza peticiones con más de 5 minutos de diferencia, para que un tique o una preautenticación capturados no se puedan reutilizar más tarde. En una red real todos los equipos sincronizan la hora con NTP; si falla, Kerberos deja de funcionar.

**¿Keytab o contraseña para un usuario?** El enunciado original daba al usuario una keytab, que permite `kinit -k -t` sin escribir nada. Para una persona no es buena idea: la keytab es un fichero que equivale a su contraseña y que se puede copiar. Las keytab son para servicios y procesos automáticos.

**¿Y Active Directory?** Usa este mismo protocolo: los controladores de dominio son KDC, el reino es el dominio en mayúsculas y los equipos tienen su principal y su keytab. Los ataques mencionados (*golden ticket*, *pass-the-ticket*, AS-REP roasting) son los de los informes de auditoría de AD.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `krb5_newrealm` crea el reino `ATHENA.MIT.EDU` | No has escrito `/etc/krb5.conf` en kdc antes | Destruye la base de datos (`kdb5_util destroy -f`, `rm /etc/krb5kdc/stash`), escribe `krb5.conf` y repite |
| `kinit: Cannot contact any KDC for realm 'BASTIONADO.ISC'` | El KDC no está arrancado o el cliente no tiene bien `krb5.conf` | `service krb5-kdc start` en kdc; revisa `krb5.conf` en el cliente |
| `kinit: Client 'ana@BASTIONADO.ISC' not found in Kerberos database` | No has creado el principal o lo has escrito distinto | `kadmin.local -q "listprincs"` |
| `kinit: Password incorrect while getting initial credentials` | Contraseña mal escrita | Es `abc123.` |
| `ssh` pide contraseña o da `Permission denied` con tique | Te conectas por IP o por `servidor`, o el servidor no tiene keytab o GSSAPI | Usa `ana@servidor.bastionado.isc`; `klist -k` en servidor; revisa `GSSAPIAuthentication yes` y reinicia sshd |
| `Permission denied` y `klist` en el servidor no muestra nada | Has rehecho la keytab (`ktadd` otra vez) y la del servidor es la anterior | Vuelve a exportarla y copiarla: cada `ktadd` cambia la clave |
| `klist: No credentials cache found` | No has hecho `kinit`, o lo hiciste con otro usuario | `kinit ana` con el mismo usuario que hace el `ssh` |
| `Clock skew too great` | Los relojes difieren más de 5 minutos | En el laboratorio no ocurre; en equipos reales, sincroniza con NTP |
| `kadmin.local: Database is locked or in use` | Otro `kadmin.local` abierto | Cierra el otro con `quit` |

## Configurar la práctica de una vez (último recurso)

Si has perdido la configuración (por ejemplo, destruiste el laboratorio), el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez los pasos 1 a 3 y obtiene el tique del paso 4.

Úsalo solo si no hay otra forma: no explica nada, y el porqué de cada orden está en los pasos.

```bash
cd practicas/p3-kerberos
./configurar-todo.sh        # pasos 1 a 4
./configurar-todo.sh 2      # solo hasta el paso 2: reino y principales, sin SSH
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Escribe `krb5.conf` en los tres equipos y crea el reino desde cero (**borra la base de datos anterior**) |
| 2 | Crea los principales y lleva la keytab al servidor |
| 3 | Crea la cuenta de Ana en el servidor y activa GSSAPI en SSH |
| 4 | Hace `kinit ana` en el cliente |
| 5 y 6 | Nada: son pruebas |

- Usa los mismos comandos de los pasos, con las contraseñas en la orden (`-pw`) y copiando la keytab directamente, sin `scp`.
- Se puede repetir: cada vez empieza el reino de cero.
- Lánzalo desde tu equipo, no dentro de un contenedor, con el laboratorio desplegado.
