# Práctica 2 · Certificados digitales: servidor y cliente

En esta práctica crearás una autoridad de certificación (CA) propia y la usarás para todo: el certificado de un servidor web con HTTPS, el de una intranet publicada a través de un proxy inverso y el certificado de cliente con el que una usuaria demuestra quién es antes de entrar en esa intranet.

## Qué vas a aprender

Al terminar sabrás qué contiene un certificado X.509, cómo se pide y cómo lo firma una CA, por qué el nombre del servicio debe estar en el certificado, cómo decide un cliente si confía en un servidor y cómo TLS puede autenticar también al cliente.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Crear una CA: su clave privada y su certificado raíz | Paso 1 |
| Generar la clave de un servidor y su petición de firma (CSR) | Paso 2 |
| Firmar la CSR con la CA, con las extensiones adecuadas (subjectAltName) | Paso 3 |
| Configurar HTTPS en nginx y comprobar la confianza desde un cliente | Paso 4 |
| Hacer que el navegador de tu equipo confíe en la CA | Paso 5 |
| Convertir entre formatos (PEM, DER, PKCS#12) e inspeccionar certificados reales | Paso 6 |
| Publicar una aplicación a través de un proxy inverso y ver la contraseña en una captura | Paso 7 |
| Emitir con la misma CA el certificado de otro servicio | Paso 8 |
| Emitir un certificado de cliente para una persona | Paso 9 |
| Exigir el certificado de cliente en nginx y pasar la identidad a la aplicación | Paso 10 |
| Usar el certificado de cliente desde el navegador de tu equipo | Paso 11 |

## Conceptos clave

**El problema que resuelve.** En la práctica 1 viste que nada en una clave pública dice de quién es: si alguien te la cambia por la suya en el camino, cifrarás para el atacante. Un **certificado digital** es un documento que une una clave pública con una identidad (una persona, una empresa, un nombre de dominio) y que está **firmado por una autoridad de certificación** que garantiza esa unión.

**Qué contiene un certificado X.509.**

| Campo | Contenido |
| --- | --- |
| Subject | A quién identifica: país (C), provincia (ST), localidad (L), organización (O), nombre común (CN) |
| Issuer | Quién lo firma: la CA |
| Validity | Desde y hasta cuándo es válido |
| Subject Public Key Info | La clave pública del titular |
| Serial Number | Número único dentro de la CA, para poder revocarlo |
| Extensiones | Para qué sirve y qué nombres cubre: `subjectAltName`, `basicConstraints`, `keyUsage`... |
| Firma | El resumen de todo lo anterior firmado con la clave privada de la CA |

**Autoridad de certificación y cadena de confianza.** Para comprobar un certificado, el cliente verifica su firma con la clave pública de la CA que lo emitió, que obtiene del **certificado de esa CA**. Ese certificado puede estar firmado por otra CA, y así hasta llegar a un **certificado raíz**, firmado por sí mismo, que el cliente ya tiene en su **almacén de confianza**. Los navegadores y los sistemas operativos traen de serie unos 150 certificados raíz de CA públicas (Let's Encrypt, DigiCert, Sectigo, la FNMT...). Una CA propia sirve para los servicios internos de una organización, y sus certificados solo son válidos en los equipos donde se instala su raíz.

**Petición de firma de certificado (CSR).** El servidor genera su par de claves y envía a la CA una petición con su clave pública y los datos que quiere en el certificado, firmada con su clave privada para demostrar que la tiene. **La clave privada no sale nunca del servidor.** La CA comprueba la identidad del solicitante y, si todo está bien, devuelve el certificado firmado.

**subjectAltName (SAN).** La extensión que lista los nombres (o IPs) para los que vale el certificado. Los navegadores comparan el nombre de la URL con esta lista e **ignoran el CN** desde 2017: un certificado sin SAN da error aunque su CN sea correcto.

**Formatos.**

| Formato | Contenido | Uso habitual |
| --- | --- | --- |
| PEM (`.pem`, `.crt`, `.key`) | Base64 entre líneas `-----BEGIN ...-----` | Linux, nginx, Apache, OpenSSL |
| DER (`.der`, `.cer`) | El mismo certificado en binario | Windows, Java, algunos dispositivos |
| PKCS#12 (`.p12`, `.pfx`) | Certificado, clave privada y cadena en un solo fichero protegido con contraseña | Importar una identidad completa en un navegador, en Windows o en Autofirma |

**Proxy inverso.** Un servidor que recibe las peticiones de los clientes y las reenvía a la aplicación, que está detrás y no es accesible directamente. Concentra en un punto lo que la aplicación no hace o hace mal: HTTPS, autenticación adicional, registros, límites. Es lo habitual para publicar aplicaciones internas (un gestor de proyectos, un ERP, el correo web) en Internet.

**Autenticación HTTP Basic.** La forma más simple de pedir usuario y contraseña en HTTP: el navegador envía en cada petición la cabecera `Authorization: Basic` seguida de `usuario:contraseña` en Base64. Base64 no es cifrado: sin HTTPS, cualquiera que capture el tráfico tiene la contraseña.

**Autenticación mutua en TLS.** En el HTTPS normal solo se autentica el servidor, con su certificado. TLS permite que el servidor pida también un **certificado al cliente** durante el saludo: el cliente lo envía y firma con su clave privada parte del saludo, para demostrar que la tiene. El servidor comprueba que el certificado está firmado por una CA en la que confía. Es "algo que tienes" (el certificado y su clave) y se suma a la contraseña, "algo que sabes".

**Certificado de cliente.** Es como el de servidor, pero con `extendedKeyUsage = clientAuth` y la identidad de una persona en lugar de un nombre de dominio. Se entrega al usuario en un PKCS#12 (`.p12`) que importa en su navegador o en su móvil. Así funcionan el certificado de la FNMT y el DNI electrónico para entrar en la sede electrónica de la Administración.

## El escenario

La CA, el servidor web y un cliente en la red de los usuarios, y una intranet en su propia red, detrás del servidor web. El servidor publica además su HTTPS en tu equipo para probarlo con el navegador. Fichero: `p2-certificados.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud3/</code> y entra en http://localhost:8003).</div>

```
   ca (10.32.0.10)     www (10.32.0.80)     cliente (10.32.0.100)
         \                  |                  /
          +---------------- red --------------+
                            |
                   www (eth2 10.32.1.1) ---- intranet (10.32.1.80)
                            |
             tu equipo: https://www.bastionado.localhost:8443
                        https://intranet.bastionado.localhost:8443
```

| Equipo | Papel | IP | Carpeta de trabajo |
| --- | --- | --- | --- |
| ca | Autoridad de certificación | 10.32.0.10/24 | `/trabajo` = `trabajo/ca/` |
| www | Servidor web `www.bastionado.isc` y proxy inverso de `intranet.bastionado.isc` (nginx) | 10.32.0.80/24 en `eth1` y 10.32.1.1/24 en `eth2` | `/trabajo` = `trabajo/www/` |
| intranet | La aplicación: nginx con usuario y contraseña | 10.32.1.80/24 | — |
| cliente | Cliente del laboratorio (curl, openssl) | 10.32.0.100/24 | `/trabajo` = `trabajo/cliente/` |
| red | Switch de la red de los usuarios | — | — |

Detalles que importan:

- **Los nombres ya resuelven**: en ca y en cliente, `www.bastionado.isc` e `intranet.bastionado.isc` son 10.32.0.80 (los dos los atiende www), y `ca` y `cliente` son los otros equipos.
- **www tiene además la red de gestión de Containerlab** (`eth0`, 172.20.42.0/24). Por ella publica su puerto 443 en el 8443 de tu equipo, solo en `127.0.0.1`, y sale a Internet, que usarás en el paso 6. Sus datos van por `eth1` y `eth2`.
- **La intranet está en otra red** y no tiene ruta hacia la de los usuarios: solo se llega a ella a través de www, así que lo que exija www no se puede saltar.
- **La intranet ya está configurada** (ficheros de la carpeta `intranet/`): pide usuario y contraseña (`ana` / `abc123.`) y responde quién ha entrado y con qué certificado. Hace el papel de cualquier aplicación con su propio inicio de sesión.
- **nginx está instalado pero sin ningún sitio en www.** Lo configuras en el paso 4.
- Los ficheros se pasan entre equipos con `scp`, usuario `root` y contraseña `abc123.` (ver [Trabajar en el laboratorio](../../docs/laboratorio.md)).

**Cambios respecto a las prácticas de certificados y de certificados de cliente.** Eran dos prácticas, cada una con su CA; aquí es una sola CA que emite los tres certificados (www, intranet y Ana), como en una organización real. Antes la CA, el servidor y el navegador estaban en el mismo contenedor, y el navegador se abría en él con X11. Aquí cada papel tiene su equipo: las CSR viajan a la CA, los certificados vuelven, y la clave privada de cada uno no sale de su equipo. El navegador es el de tu equipo. La aplicación es una intranet mínima en lugar de Redmine, que necesita una base de datos y tarda en arrancar: lo que importa es que tiene su propio usuario y contraseña. Los certificados llevan `subjectAltName` y `extendedKeyUsage`, y nginx usa TLS 1.2 y 1.3 (la configuración original admitía TLS 1.0 y 1.1, ya prohibidos).

## Puesta en marcha

1. Despliega el laboratorio:
   ```bash
   cd practicas/p2-certificados
   sudo containerlab deploy -t p2-certificados.clab.yml
   ```
2. Comprueba que los 5 contenedores están `running`. `www` es el único con dirección en la columna IPv4: la de gestión.
3. Abre una terminal en cada equipo: `docker exec -it ca bash`, `docker exec -it www bash` y `docker exec -it cliente bash`. Cada consola empieza en `/trabajo`.

**Contraseñas.** Usa `abc123.` cuando OpenSSL pida una *pass phrase* o una contraseña de exportación, para `scp` y para el usuario `ana` de la intranet.

Al terminar la sesión: `sudo containerlab destroy -t p2-certificados.clab.yml --cleanup`. Las claves y certificados de `/trabajo` se conservan; la configuración de nginx y el almacén de confianza del cliente, no.

## Paso 1: la autoridad de certificación

Todo esto se hace en **ca**. Primero, la clave privada de la CA:

```bash
# en ca
openssl genrsa -aes256 -out CA.key 4096
```

Es la clave más valiosa de la organización: quien la tenga puede emitir certificados que todos tus equipos aceptarán. Por eso tiene 4096 bits y va cifrada con una *pass phrase* (`-aes256`). En una CA real vive en un equipo aislado o en un módulo de hardware (HSM), y la CA raíz se guarda apagada: firma solo a CA intermedias, que son las que emiten los certificados del día a día.

Con la clave, la CA crea su **certificado raíz**, firmado por sí misma:

```bash
# en ca
openssl req -x509 -new -key CA.key -sha256 -days 1825 \
  -subj "/C=ES/ST=Galicia/L=Santiago de Compostela/O=Bastionado ISC/CN=CA Bastionado ISC" \
  -addext "keyUsage=critical,keyCertSign,cRLSign" \
  -out CA.pem
```

| Opción | Qué hace |
| --- | --- |
| `req -x509 -new` | Crea un certificado autofirmado en vez de una petición |
| `-key CA.key` | Con esta clave: su parte pública va en el certificado y la privada lo firma |
| `-sha256` | Resumen usado en la firma |
| `-days 1825` | Cinco años de validez. Las raíces duran mucho porque cambiarlas obliga a reinstalarlas en todos los clientes |
| `-subj` | Los datos del titular. Sin esta opción, OpenSSL los pregunta uno a uno |
| `-addext "keyUsage=..."` | Para qué sirve la clave: firmar certificados (`keyCertSign`) y listas de revocación (`cRLSign`) |

Inspecciónalo:

```bash
openssl x509 -in CA.pem -noout -text
```

```
Certificate:
    Data:
        Version: 3 (0x2)
        Serial Number:
            24:36:47:5b:5a:2a:78:56:14:4c:4c:57:a8:f5:fb:6c:5b:b9:f5:8e
        Signature Algorithm: sha256WithRSAEncryption
        Issuer: C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=CA Bastionado ISC
        Validity
            Not Before: Dec  4 19:03:50 2026 GMT
            Not After : Dec  3 19:03:50 2031 GMT
        Subject: C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=CA Bastionado ISC
        Subject Public Key Info:
            Public Key Algorithm: rsaEncryption
                Public-Key: (4096 bit)
                ...
        X509v3 extensions:
            X509v3 Subject Key Identifier:
                F2:BF:CC:73:55:D9:E0:39:12:52:AF:BC:DF:D3:6C:5E:A7:75:03:63
            X509v3 Authority Key Identifier:
                F2:BF:CC:73:55:D9:E0:39:12:52:AF:BC:DF:D3:6C:5E:A7:75:03:63
            X509v3 Basic Constraints: critical
                CA:TRUE
            X509v3 Key Usage: critical
                Certificate Sign, CRL Sign
    Signature Algorithm: sha256WithRSAEncryption
    Signature Value:
        b9:62:96:58:e0:f0:48:83:7c:18:99:08:fb:8b:f4:a2:f8:ba:
        ...
```

Fíjate en tres cosas:

- **Issuer y Subject son iguales**: es un certificado raíz, se firma a sí mismo. Nadie garantiza a la CA; se confía en ella porque se instala a mano o viene de serie.
- **`CA:TRUE`** en `Basic Constraints`: este certificado puede firmar otros. Un certificado de servidor llevará `CA:FALSE`, para que su dueño no pueda emitir certificados.
- **Subject Key Identifier y Authority Key Identifier** son el mismo identificador. En los certificados que emita, el *Authority Key Identifier* será este: así el cliente encuentra qué CA lo firmó.

## Paso 2: la clave y la petición del servidor

Ahora en **www**. El servidor crea su propia clave privada:

```bash
# en www
openssl genrsa -out www.bastionado.isc.key 2048
```

**Sin *pass phrase*, a propósito.** nginx tiene que leerla cada vez que arranca, sin nadie delante para escribir una contraseña. Su protección son los permisos: `ls -l www.bastionado.isc.key` muestra `-rw-------`, solo la lee `root`.

Con ella crea la **petición de firma** (CSR):

```bash
# en www
openssl req -new -key www.bastionado.isc.key \
  -subj "/C=ES/ST=Galicia/L=Santiago de Compostela/O=Bastionado ISC/CN=www.bastionado.isc" \
  -out www.bastionado.isc.csr
openssl req -in www.bastionado.isc.csr -noout -text -verify
```

```
Certificate request self-signature verify OK
Certificate Request:
    Data:
        Version: 1 (0x0)
        Subject: C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=www.bastionado.isc
        Subject Public Key Info:
            Public Key Algorithm: rsaEncryption
                Public-Key: (2048 bit)
        ...
```

La CSR lleva el *Subject* y la clave pública, y va firmada con la clave privada del servidor: `self-signature verify OK` demuestra que quien la pide tiene esa clave. No lleva emisor, fechas ni número de serie: eso lo pone la CA.

Envía la CSR a la CA. Responde `yes` a la huella del servidor la primera vez y escribe la contraseña `abc123.`:

```bash
# en www
scp www.bastionado.isc.csr root@ca:/trabajo/
```

La CSR no es secreta: no contiene la clave privada. Por eso se puede mandar por cualquier medio. Con una CA pública se pega en un formulario web.

## Paso 3: la CA firma el certificado

De vuelta en **ca**. Antes de firmar, una CA real comprueba que el solicitante es quien dice y que controla el nombre que pide. Las CA públicas lo hacen por DNS, por una web o por documentación. Aquí lo das por bueno.

La CA decide qué **extensiones** lleva el certificado. Escríbelas en un fichero:

```bash
# en ca
cat << EOF > www.ext
basicConstraints = CA:FALSE
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:www.bastionado.isc, DNS:www.bastionado.localhost
EOF
```

| Extensión | Por qué |
| --- | --- |
| `basicConstraints = CA:FALSE` | El servidor no puede usar su certificado para emitir otros |
| `keyUsage` | Su clave sirve para firmar durante el intercambio de claves de TLS y para cifrar claves |
| `extendedKeyUsage = serverAuth` | Solo vale para identificar servidores TLS, no para firmar código ni correo |
| `subjectAltName` | Los nombres para los que vale: el del laboratorio y el que usará tu navegador (paso 5) |

Y firma:

```bash
# en ca
openssl x509 -req -in www.bastionado.isc.csr -CA CA.pem -CAkey CA.key -CAcreateserial \
  -days 365 -sha256 -extfile www.ext -out www.bastionado.isc.crt
```

```
Certificate request self-signature ok
subject=C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=www.bastionado.isc
```

| Opción | Qué hace |
| --- | --- |
| `-req -in ...csr` | La entrada es una petición |
| `-CA CA.pem -CAkey CA.key` | El certificado de la CA, del que copia el *Issuer*, y su clave privada, con la que firma (por eso pide la *pass phrase*) |
| `-CAcreateserial` | Crea `CA.srl` con un número de serie aleatorio la primera vez. En las siguientes firmas lo lee y lo incrementa: no se repite ningún número |
| `-days 365` | Un año. Para una CA propia vale; los certificados de CA públicas no pueden durar más de 200 días desde marzo de 2026, y el límite bajará a 47 días en 2029 |
| `-extfile www.ext` | Las extensiones decididas por la CA. Las que pudiera traer la CSR no se copian: si se copiaran sin mirar, un solicitante podría pedir `CA:TRUE` |

Comprueba el resultado:

```bash
# en ca
openssl verify -CAfile CA.pem www.bastionado.isc.crt
openssl x509 -in www.bastionado.isc.crt -noout -subject -issuer -dates -ext subjectAltName,basicConstraints,extendedKeyUsage
```

```
www.bastionado.isc.crt: OK
subject=C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=www.bastionado.isc
issuer=C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=CA Bastionado ISC
notBefore=Dec  4 19:04:09 2026 GMT
notAfter=Dec  4 19:04:09 2027 GMT
X509v3 Basic Constraints:
    CA:FALSE
X509v3 Extended Key Usage:
    TLS Web Server Authentication
X509v3 Subject Alternative Name:
    DNS:www.bastionado.isc, DNS:www.bastionado.localhost
```

Devuelve a www su certificado junto con el de la CA. Este último hace falta en el paso 6:

```bash
# en ca
scp www.bastionado.isc.crt CA.pem root@www:/trabajo/
```

## Paso 4: HTTPS con nginx

En **www**, crea el sitio:

```bash
# en www
cat << 'EOF' > /etc/nginx/sites-available/www.bastionado.isc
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
mkdir -p /var/www/bastionado
echo "<h1>Bastionado ISC: conexión segura</h1>" > /var/www/bastionado/index.html
ln -s /etc/nginx/sites-available/www.bastionado.isc /etc/nginx/sites-enabled/
nginx -t && nginx
```

- `'EOF'` va entre comillas para que la consola no sustituya `$host` y `$request_uri`: son variables de nginx.
- `listen 443 ssl` activa TLS en ese puerto con el certificado y la clave indicados.
- `ssl_protocols TLSv1.2 TLSv1.3`: TLS 1.0 y 1.1 tienen debilidades conocidas y los navegadores ya no los aceptan.
- `nginx -t` comprueba la configuración antes de arrancar. Si cambias algo después, aplícalo con `nginx -s reload`.

Prueba desde **cliente**:

```bash
# en cliente
curl https://www.bastionado.isc
```

```
curl: (60) SSL certificate problem: unable to get local issuer certificate
```

El cliente recibe el certificado, ve que lo firma «CA Bastionado ISC» y no la encuentra en su almacén de confianza: rechaza la conexión. **Es lo correcto.** Si la aceptara, cualquiera con un certificado hecho a mano podría hacerse pasar por el servidor. Dale el certificado de la CA para esta petición:

```bash
# en cliente
scp root@ca:/trabajo/CA.pem .
curl --cacert CA.pem https://www.bastionado.isc
```

```
<h1>Bastionado ISC: conexión segura</h1>
```

Ahora entra por la IP en lugar del nombre:

```bash
curl --cacert CA.pem https://10.32.0.80
```

```
curl: (60) SSL: no alternative certificate subject name matches target ipv4 address '10.32.0.80'
```

El certificado es válido y de confianza, pero **no es para ese nombre**. curl compara lo que hay en la URL con el `subjectAltName`. Sin esta comprobación, un atacante con un certificado legítimo de *su* dominio podría usarlo para hacerse pasar por cualquier otro.

Para no indicar la CA en cada orden, instálala en el **almacén de confianza del sistema**, como hacen las empresas en sus equipos:

```bash
# en cliente
cp CA.pem /usr/local/share/ca-certificates/ca-bastionado.crt
update-ca-certificates
curl https://www.bastionado.isc
```

```
Updating certificates in /etc/ssl/certs...
1 added, 0 removed; done.
<h1>Bastionado ISC: conexión segura</h1>
```

`update-ca-certificates` solo recoge los ficheros terminados en `.crt`, por eso se copia con ese nombre. Mira también lo que negocia la conexión:

```bash
openssl s_client -connect www.bastionado.isc:443 </dev/null
```

```
depth=1 C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=CA Bastionado ISC
verify return:1
depth=0 C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=www.bastionado.isc
verify return:1
---
Certificate chain
 0 s:C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=www.bastionado.isc
   i:C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=CA Bastionado ISC
...
New, TLSv1.3, Cipher is TLS_AES_256_GCM_SHA384
...
    Verify return code: 0 (ok)
```

La cadena tiene dos niveles: el certificado del servidor (`depth=0`) y la CA (`depth=1`). La conexión usa TLS 1.3 con AES-256-GCM: cifrado simétrico para los datos, con una clave de sesión acordada al principio. Es el cifrado híbrido de la práctica 1, con el certificado para saber con quién se acuerda.

Por HTTP, nginx redirige: `curl -I http://www.bastionado.isc` responde `301 Moved Permanently` con `Location: https://www.bastionado.isc/`.

## Paso 5: el navegador de tu equipo

www publica su HTTPS en el puerto 8443 de tu equipo. Abre en tu navegador:

```
https://www.bastionado.localhost:8443
```

Los navegadores envían a tu propio equipo cualquier nombre que termine en `.localhost`. Por eso el certificado incluye `www.bastionado.localhost` en su `subjectAltName`. El navegador muestra una advertencia, *La conexión no es privada* en Chrome o *Advertencia: riesgo potencial de seguridad* en Firefox, por el mismo motivo que curl: no conoce la CA. **No aceptes la excepción**: sería confiar en un certificado sin comprobarlo.

Importa la CA en el navegador. El fichero está en tu equipo, en `trabajo/ca/CA.pem` de esta práctica. Cómo hacerlo en Firefox y en Chrome se explica en [Trabajar en el laboratorio](../../docs/laboratorio.md#5-el-navegador-de-vuestro-equipo). En Firefox marca "Confiar en esta CA para identificar sitios web". Recarga la página: aparece el candado.

Pulsa en el candado y abre los datos del certificado. Encontrarás lo mismo que viste con `openssl x509`: titular, emisor, validez, nombres alternativos y la cadena hasta «CA Bastionado ISC».

Prueba `https://localhost:8443`: el servidor es el mismo, pero el navegador rechaza el certificado porque `localhost` no está en el `subjectAltName` (`NET::ERR_CERT_COMMON_NAME_INVALID` en Chrome).

No elimines todavía la CA del navegador: la necesitas en el paso 11. Al terminar la práctica, sí (ver el aviso del paso 11).

## Paso 6: formatos e inspección de certificados

### Conversión de formatos

En **www**, junta el certificado, su clave y la CA en un fichero PKCS#12, el formato para mover una identidad completa a otro sistema:

```bash
# en www
openssl pkcs12 -export -name "www.bastionado.isc" -inkey www.bastionado.isc.key \
  -in www.bastionado.isc.crt -certfile CA.pem -out www.bastionado.isc.p12
openssl pkcs12 -in www.bastionado.isc.p12 -info -noout
```

```
MAC: sha256, Iteration 2048
MAC length: 32, salt length: 8
PKCS7 Encrypted data: PBES2, PBKDF2, AES-256-CBC, Iteration 2048, PRF hmacWithSHA256
Certificate bag
Certificate bag
PKCS7 Data
Shrouded Keybag: PBES2, PBKDF2, AES-256-CBC, Iteration 2048, PRF hmacWithSHA256
```

La contraseña de exportación protege la clave privada que va dentro (*Shrouded Keybag*, cifrada con AES-256 y una clave derivada con PBKDF2, como en la práctica 1). Contiene dos certificados (*Certificate bag*): el del servidor y el de la CA. Es el tipo de fichero con el que firmaste el contrato en la práctica 1 y el que importarás en el navegador en el paso 11.

Convierte el certificado a DER, binario:

```bash
# en www
openssl x509 -in www.bastionado.isc.crt -outform DER -out www.bastionado.isc.der
head -c 16 www.bastionado.isc.der | od -An -tx1
openssl x509 -inform DER -in www.bastionado.isc.der -noout -subject
```

```
 30 82 05 26 30 82 03 0e a0 03 02 01 02 02 14 3e
subject=C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=www.bastionado.isc
```

PEM es exactamente esto codificado en Base64. `30 82` es el comienzo de una estructura ASN.1, el lenguaje en que se define X.509. Para volver de DER a PEM se intercambian `-inform` y `-outform`. Para sacar el certificado de un PKCS#12: `openssl pkcs12 -in www.bastionado.isc.p12 -nokeys -clcerts -out cert.pem`.

### Inspección de un certificado público

www sale a Internet por la red de gestión. Inspecciona el certificado de una web real:

```bash
# en www
openssl s_client -connect www.iessanclemente.net:443 </dev/null 2>/dev/null | \
  openssl x509 -noout -subject -issuer -dates -ext subjectAltName
```

```
subject=CN=*.iessanclemente.net
issuer=C=GB, O=Sectigo Limited, CN=Sectigo Public Server Authentication CA DV R36
notBefore=Oct  3 00:00:00 2026 GMT
notAfter=Apr 18 23:59:59 2027 GMT
X509v3 Subject Alternative Name:
    DNS:*.iessanclemente.net, DNS:iessanclemente.net
```

- `s_client` abre una conexión TLS como haría un navegador y muestra lo que envía el servidor. El `</dev/null` la cierra en cuanto termina el saludo.
- `x509` lee el primer certificado de esa salida: el del servidor.
- Es un **certificado comodín** (`*.iessanclemente.net`): vale para cualquier nombre de un nivel bajo ese dominio. La validez es de unos seis meses: es el máximo de 200 días que admiten hoy los navegadores para las CA públicas.

Mira ahora la cadena completa:

```bash
openssl s_client -connect www.iessanclemente.net:443 -showcerts </dev/null 2>/dev/null | grep -E "^ *[0-9] s:|^ *i:|Verify return"
```

```
 0 s:CN=*.iessanclemente.net
   i:C=GB, O=Sectigo Limited, CN=Sectigo Public Server Authentication CA DV R36
 1 s:C=GB, O=Sectigo Limited, CN=Sectigo Public Server Authentication CA DV R36
   i:C=GB, O=Sectigo Limited, CN=Sectigo Public Server Authentication Root R46
 2 s:C=GB, O=Sectigo Limited, CN=Sectigo Public Server Authentication Root R46
   i:C=US, ST=New Jersey, L=Jersey City, O=The USERTRUST Network, CN=USERTrust RSA Certification Authority
Verify return code: 0 (ok)
```

Cada certificado está firmado por el siguiente (`i:` de uno es el `s:` del siguiente) hasta una raíz que www tiene en su almacén: `Verify return code: 0 (ok)`. Es la estructura que no tenía tu CA: raíz, intermedia y servidor. Con `openssl x509 -noout -purpose` verás para qué usos sirve un certificado, y con `openssl x509 -help`, el resto de opciones.

## Paso 7: una intranet detrás de un proxy inverso

La organización tiene una intranet con su propio usuario y contraseña. Está en otra red, a la que solo llega www. Compruébalo desde **cliente**:

```bash
# en cliente
ping -c1 10.32.1.80
```

```
ping: connect: Network is unreachable
```

www hará de **proxy inverso**: recibirá las peticiones para `intranet.bastionado.isc` y las reenviará a la intranet. En ca y en cliente, ese nombre ya resuelve a 10.32.0.80, la IP de www. En **www**, crea un segundo sitio:

```bash
# en www
cat << 'EOF' > /etc/nginx/sites-available/intranet.bastionado.isc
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
EOF
ln -s /etc/nginx/sites-available/intranet.bastionado.isc /etc/nginx/sites-enabled/
nginx -t && nginx -s reload
```

| Directiva | Qué hace |
| --- | --- |
| `server_name intranet.bastionado.isc ...` | nginx elige el sitio por el nombre que pide el cliente: `www.bastionado.isc` va a la web del paso 4 e `intranet.bastionado.isc`, a este |
| `upstream intranet` | Los servidores de la aplicación. Podría haber varios y nginx repartiría las peticiones |
| `proxy_pass http://intranet` | Reenvía la petición a la aplicación y devuelve su respuesta al cliente |
| `proxy_set_header Host $host` | Mantiene el nombre que pidió el cliente |
| `proxy_set_header X-Forwarded-For $remote_addr` | Le dice a la aplicación quién es el cliente de verdad: ella solo ve al proxy |

En **cliente**, entra en la intranet:

```bash
# en cliente
curl -s -o /dev/null -w "%{http_code}\n" http://intranet.bastionado.isc
curl -s -u ana:abc123. http://intranet.bastionado.isc
```

```
401
Intranet Bastionado ISC
Usuario: ana
Certificado de cliente: 
Conexión desde: 10.32.1.1
```

Sin usuario, la intranet responde `401 Unauthorized`; con él, te deja entrar. Fíjate en `Conexión desde`: la intranet ve la IP de www, no la tuya.

Ahora mira lo que viaja. En **www**, captura en la interfaz de los usuarios:

```bash
# en www
tcpdump -l -nni eth1 -A 'tcp port 80' | grep Authorization
```

Repite el `curl -u` en cliente:

```
Authorization: Basic YW5hOmFiYzEyMy4=
```

Para la captura con Ctrl+C y decodifica la cabecera:

```bash
echo YW5hOmFiYzEyMy4= | base64 -d
```

```
ana:abc123.
```

Cualquiera que pueda capturar en la red de los usuarios (una wifi pública, un equipo comprometido) tiene la contraseña. Y con ella entra desde cualquier sitio, porque es el único factor.

## Paso 8: el certificado de la intranet, con la misma CA

La intranet necesita su propio certificado, porque su nombre no está en el de www. Lo emite **la misma CA**, y por eso cliente, que confía en ella desde el paso 4, lo aceptará sin instalar nada. En **www**, la clave y la petición:

```bash
# en www
openssl genrsa -out intranet.bastionado.isc.key 2048
openssl req -new -key intranet.bastionado.isc.key \
  -subj "/C=ES/ST=Galicia/L=Santiago de Compostela/O=Bastionado ISC/CN=intranet.bastionado.isc" \
  -out intranet.bastionado.isc.csr
scp intranet.bastionado.isc.csr root@ca:/trabajo/
```

En **ca**, las extensiones y la firma:

```bash
# en ca
cat << EOF > intranet.ext
basicConstraints = CA:FALSE
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:intranet.bastionado.isc, DNS:intranet.bastionado.localhost
EOF
openssl x509 -req -in intranet.bastionado.isc.csr -CA CA.pem -CAkey CA.key -CAserial CA.srl \
  -days 365 -sha256 -extfile intranet.ext -out intranet.bastionado.isc.crt
openssl x509 -in www.bastionado.isc.crt -noout -serial
openssl x509 -in intranet.bastionado.isc.crt -noout -serial
scp intranet.bastionado.isc.crt root@www:/trabajo/
```

```
Certificate request self-signature ok
subject=C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=intranet.bastionado.isc
serial=1F77A4D094CD5B00F47BEDD8D1B3FFF17F9CA413
serial=1F77A4D094CD5B00F47BEDD8D1B3FFF17F9CA414
```

`-CAserial CA.srl` usa el fichero de números de serie que creó `-CAcreateserial` en el paso 3: el nuevo certificado lleva el número siguiente al de www. Así la CA nunca repite un número.

En **www**, sustituye el sitio de la intranet por esta versión, que redirige HTTP a HTTPS:

```bash
# en www
cat << 'EOF' > /etc/nginx/sites-available/intranet.bastionado.isc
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
EOF
nginx -t && nginx -s reload
```

Ahora www tiene dos sitios en el mismo puerto 443, cada uno con su certificado. El cliente indica en el saludo TLS el nombre al que se conecta (la extensión **SNI**, *Server Name Indication*) y nginx responde con el certificado de ese sitio. En **cliente**:

```bash
# en cliente
curl -s -u ana:abc123. https://intranet.bastionado.isc
curl -sI http://intranet.bastionado.isc | head -1
```

```
Intranet Bastionado ISC
Usuario: ana
Certificado de cliente: 
Conexión desde: 10.32.1.1
HTTP/1.1 301 Moved Permanently
```

Repite la captura del paso 7 en www, ahora con `'tcp port 443'`: no aparece ninguna cabecera `Authorization`, todo va cifrado. La contraseña ya no se puede capturar, pero sigue siendo el único factor: si alguien la averigua de otra forma (reutilizada, adivinada, robada con una web falsa), entra.

Entre www y la intranet el tráfico sigue en HTTP. Es aceptable porque esa red solo la usan ellos dos; si no fuera así, el proxy también hablaría HTTPS con la aplicación.

## Paso 9: el certificado de cliente de Ana

El certificado es de Ana, así que se pide **desde el equipo de Ana** y su clave privada no sale de él. En **cliente**:

```bash
# en cliente
openssl genrsa -aes256 -out ana.key 2048
openssl req -new -key ana.key \
  -subj "/C=ES/O=Bastionado ISC/CN=Ana Garcia/emailAddress=ana@bastionado.isc" -out ana.csr
scp ana.csr root@ca:/trabajo/
```

A diferencia de la de un servidor, esta clave lleva *pass phrase*: es la identidad de una persona y puede acabar en un portátil o en un móvil. En **ca**, las extensiones de un certificado de cliente y la firma:

```bash
# en ca
cat << EOF > cliente.ext
basicConstraints = CA:FALSE
keyUsage = critical, digitalSignature
extendedKeyUsage = clientAuth
EOF
openssl x509 -req -in ana.csr -CA CA.pem -CAkey CA.key -CAserial CA.srl \
  -days 365 -sha256 -extfile cliente.ext -out ana.crt
openssl x509 -in ana.crt -noout -subject -issuer -serial -ext extendedKeyUsage
scp ana.crt root@cliente:/trabajo/
```

```
subject=C=ES, O=Bastionado ISC, CN=Ana Garcia, emailAddress=ana@bastionado.isc
issuer=C=ES, ST=Galicia, L=Santiago de Compostela, O=Bastionado ISC, CN=CA Bastionado ISC
serial=1F77A4D094CD5B00F47BEDD8D1B3FFF17F9CA415
X509v3 Extended Key Usage: 
    TLS Web Client Authentication
```

| Diferencia con el certificado de un servidor | Por qué |
| --- | --- |
| `extendedKeyUsage = clientAuth` | Solo sirve para que un cliente se identifique: no se puede usar como certificado de un servidor |
| `keyUsage = digitalSignature` | En el saludo TLS el cliente solo firma; no necesita `keyEncipherment` |
| Sin `subjectAltName` | No es un servidor: no hay nombre de dominio que comprobar. Se identifica a Ana por el *Subject* |
| El número de serie | El siguiente al de la intranet: la misma CA emite certificados de servidor y de cliente |

En **cliente**, junta certificado, clave y CA en un PKCS#12 para el navegador:

```bash
# en cliente
openssl pkcs12 -export -inkey ana.key -in ana.crt -certfile CA.pem -name "Ana Garcia" -out ana.p12
```

Pide la *pass phrase* de la clave y la contraseña de exportación. El `.p12` es lo que una organización entrega a cada usuario, como el que hiciste para www en el paso 6, y por eso va protegido: si se envía por correo o se deja en una carpeta compartida, sin la contraseña no sirve.

## Paso 10: exigir el certificado de cliente

En **www**, la versión final del sitio de la intranet. Lo nuevo son las dos líneas `ssl_client_certificate` y `ssl_verify_client`, el `if` y la última cabecera:

```bash
# en www
cat << 'EOF' > /etc/nginx/sites-available/intranet.bastionado.isc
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
EOF
nginx -t && nginx -s reload
```

| Directiva | Qué hace |
| --- | --- |
| `ssl_client_certificate /trabajo/CA.pem` | Las CA cuyos certificados de cliente se aceptan. nginx se las anuncia al cliente en el saludo TLS, y el navegador ofrece solo los certificados emitidos por ellas |
| `ssl_verify_client optional` | Pide el certificado, pero no corta la conexión si no llega: así podemos responder con un mensaje claro |
| `$ssl_client_verify` | El resultado: `SUCCESS`, `NONE` (no envió certificado) o `FAILED:motivo` |
| `X-SSL-Client-S-DN $ssl_client_s_dn` | Pasa a la aplicación el *Subject* del certificado: así sabe quién es, además del usuario con el que inicia sesión |

Solo cambia el sitio de la intranet: `https://www.bastionado.isc` sigue sin pedir certificado. En **cliente**, prueba las combinaciones:

```bash
# en cliente
curl -s https://intranet.bastionado.isc
curl -s -o /dev/null -w "%{http_code}\n" --cert ana.crt --key ana.key --pass abc123. https://intranet.bastionado.isc
curl -s --cert ana.crt --key ana.key --pass abc123. -u ana:abc123. https://intranet.bastionado.isc
```

```
Hace falta un certificado de cliente válido (NONE)
401
Intranet Bastionado ISC
Usuario: ana
Certificado de cliente: emailAddress=ana@bastionado.isc,CN=Ana Garcia,O=Bastionado ISC,C=ES
Conexión desde: 10.32.1.1
```

- **Sin certificado**: www corta con 403 y la petición ni siquiera llega a la intranet. La contraseña, aunque fuera correcta, no sirve.
- **Con certificado y sin contraseña**: pasa el proxy y la intranet pide la contraseña (401).
- **Con los dos**: dentro, y la intranet sabe con qué certificado has entrado.

Con el PKCS#12 funciona igual: `curl -s --cert-type P12 --cert ana.p12:abc123. -u ana:abc123. https://intranet.bastionado.isc`.

¿Y si alguien se fabrica un certificado con el nombre de Ana?

```bash
# en cliente
openssl req -x509 -newkey rsa:2048 -noenc -keyout falso.key \
  -subj "/C=ES/O=Bastionado ISC/CN=Ana Garcia" -out falso.crt
curl -s --cert falso.crt --key falso.key -u ana:abc123. https://intranet.bastionado.isc
```

```
<html>
<head><title>400 The SSL certificate error</title></head>
...
```

El nombre es el mismo, pero no lo firma la CA: nginx lo rechaza. Lo que cuenta no es lo que dice el certificado, sino quién lo firma.

## Paso 11: el certificado de cliente en el navegador

La intranet se publica en el mismo puerto que la web: `127.0.0.1:8443`. La CA ya está en tu navegador desde el paso 5 (si la eliminaste, impórtala otra vez). Importa ahora el certificado de Ana, `trabajo/cliente/ana.p12`, con la contraseña `abc123.`:

- **Firefox**: Ajustes → Privacidad & Seguridad → Certificados → *Ver certificados* → pestaña *Sus certificados* → *Importar*.
- **Chrome y Chromium**: `chrome://certificate-manager` → *Tus certificados* → *Importar*. En Linux, si no aparece esa opción, usa Firefox.

Entra en https://intranet.bastionado.localhost:8443. El navegador te pregunta qué certificado presentar: elige el de Ana Garcia. Después pide el usuario y la contraseña de la intranet (`ana` / `abc123.`). La página muestra los dos. En https://www.bastionado.localhost:8443 no te pregunta nada: ese sitio no pide certificado.

Elimina el certificado de Ana del navegador (desde *Sus certificados*) y vuelve a entrar en una ventana privada: verás el mensaje del 403.

Si `trabajo/cliente/ana.p12` es de `root` y el navegador no puede leerlo, cópialo antes a tu carpeta personal con `sudo cp` y cambia su propietario.

!!! warning "Elimina la CA y el certificado de Ana del navegador al terminar la práctica"
    Mientras la CA esté instalada, quien tenga `CA.key` puede fabricar un certificado para cualquier web, también la de tu banco, y tu navegador lo aceptará. La clave está en una carpeta de prácticas.

## Cuestiones de la práctica explicadas

**¿Qué garantiza exactamente un certificado?** Que la CA comprobó, al emitirlo, que la clave pública pertenece al titular. No dice que el titular sea honrado ni que la web sea segura: un sitio de *phishing* puede tener un certificado válido para su propio dominio. El candado garantiza que hablas con el dueño del nombre de la barra de direcciones y que nadie más lee la conversación.

**¿Por qué el servidor no envía su clave privada a la CA?** Porque no le hace falta: la CA firma la clave pública, que va en la CSR. Si la privada saliera del servidor, cualquiera que la viera en el camino, o la propia CA, podría hacerse pasar por él. La firma de la CSR demuestra que el solicitante la tiene sin enseñarla.

**¿Por qué falla por IP si el certificado es correcto?** Porque la validación tiene dos partes: que la cadena llegue a una CA de confianza y que el nombre de la URL esté en el `subjectAltName`. Un certificado puede incluir IPs (`IP:10.32.0.80`), pero lo habitual es usar nombres.

**¿Por qué subjectAltName y no basta el CN?** El CN admite un solo nombre y su formato es ambiguo: es texto libre. `subjectAltName` admite varios nombres, comodines e IPs con un formato definido. Los navegadores dejaron de mirar el CN en 2017. Si firmas la CSR sin `-extfile`, el certificado no tendrá SAN y Chrome lo rechazará aunque el CN coincida.

**¿Qué pasa si roban la clave privada del servidor?** El ladrón puede hacerse pasar por el servidor hasta que el certificado caduque. Por eso la CA mantiene una **lista de revocación** (CRL) o un servicio OCSP donde publica los certificados anulados antes de tiempo. Y por eso los certificados son cada vez más cortos: la validez máxima de los públicos ha bajado a 200 días y bajará a 47 en 2029, lo que obliga a renovarlos de forma automática, como hace Let's Encrypt.

**¿Y si roban la de la CA?** Todo lo que haya firmado deja de ser fiable, y el atacante puede emitir certificados para cualquier nombre que acepten los equipos que confían en ella. Hay que retirar la raíz de todos los clientes y volver a emitir todos los certificados. Es lo que ocurrió con la CA holandesa DigiNotar en 2011, que desapareció tras emitir un atacante certificados falsos de Google.

**¿Para qué sirve `-CAcreateserial`?** Cada certificado de una CA debe tener un número de serie distinto: es lo que identifica a un certificado en las listas de revocación. `CA.srl` guarda el último usado. Si lo borras, se generará otro aleatorio y no habrá repeticiones, pero en una CA real los números se llevan en una base de datos (`openssl ca` lo hace con `index.txt`).

**¿Por qué importar la CA en el navegador es delicado?** Porque confiar en una CA es confiar en **todo** lo que firme, para cualquier dominio. Las empresas instalan su CA en sus equipos y algunas la usan para inspeccionar el tráfico HTTPS de sus empleados: el proxy fabrica al vuelo un certificado para cada web visitada. Es el mismo mecanismo que usaría un atacante.

**¿Por qué dos factores si ya hay HTTPS?** HTTPS impide que la contraseña se capture en la red, pero no que se robe de otra forma: un usuario que la reutiliza en otro sitio filtrado, una web falsa que la pide, un vistazo por encima del hombro. Con el certificado, la contraseña sola no basta: hace falta también el fichero y su contraseña, o el equipo donde está instalado.

**¿Por qué la comprobación la hace el proxy y no la aplicación?** Porque así se protege cualquier aplicación sin modificarla, y una petición sin certificado no llega a ella: si la aplicación tiene una vulnerabilidad en su pantalla de inicio de sesión, un atacante sin certificado no puede alcanzarla. Para que esto funcione, la aplicación no debe ser accesible por otro camino: por eso está en su propia red.

**¿Qué diferencia hay entre `ssl_verify_client optional` y `on`?** Con `on`, nginx rechaza la petición sin certificado con un `400 No required SSL certificate was sent`, que no explica gran cosa. Con `optional`, la conexión sigue y decides tú qué responder. Hay además `optional_no_ca`, que acepta certificados de cualquier CA sin comprobarlos y deja la comprobación a la aplicación: peligroso si se olvida.

**¿Por qué el certificado falso da 400 y no 403?** Porque con `optional` nginx solo deja seguir las conexiones sin certificado. Si el cliente presenta uno que no verifica, nginx corta la petición él mismo con `400 The SSL certificate error`, antes de llegar al `if`.

**¿Qué pasa si Ana deja la empresa o pierde el portátil?** Su certificado sigue siendo válido hasta que caduque. Hay que **revocarlo**: la CA lo añade a su lista de revocación (CRL) y nginx la consulta con `ssl_crl`. Para eso la CA tiene que llevar un registro de lo que emite, como hace `openssl ca` con su `index.txt`; `openssl x509 -req`, que es lo que has usado, firma sin llevar registro. Mientras tanto, se puede quitar a Ana el usuario de la intranet: por eso conviene que los dos factores los gestionen sistemas distintos.

**¿Qué aporta la cabecera `X-SSL-Client-S-DN`?** La aplicación sabe qué certificado se usó y puede comprobar que corresponde al usuario que inicia sesión, para que Ana no pueda entrar con su certificado y la contraseña de otro. Solo es fiable porque la pone el proxy y nadie más puede hablar con la aplicación: si un cliente pudiera llegar a la intranet directamente, enviaría esa cabecera con el nombre que quisiera.

**¿Por qué el navegador solo me ofrece el certificado de Ana?** Porque el servidor, en el saludo TLS, envía la lista de CA que acepta (las de `ssl_client_certificate`), y el navegador solo ofrece los certificados emitidos por ellas. Si tienes el certificado de la FNMT instalado, no te lo ofrecerá aquí.

**¿Por qué una sola CA para todo?** Porque los clientes solo tienen que confiar en una raíz: en el paso 8, cliente aceptó el certificado de la intranet sin instalar nada nuevo, y la misma CA sirve a nginx para comprobar los certificados de cliente. Las organizaciones grandes separan los usos con CA intermedias (una para servidores, otra para personas) bajo la misma raíz: así, si una se ve comprometida, se revoca solo esa.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `unable to get local issuer certificate` | El cliente no tiene la CA en su almacén | `--cacert CA.pem`, o instálala con `update-ca-certificates` (paso 4) |
| `no alternative certificate subject name matches` | Entras por un nombre o IP que no está en el `subjectAltName` | Entra por `www.bastionado.isc` (laboratorio) o `www.bastionado.localhost` (tu equipo) |
| En la CA, `Could not find CA private key from CA.key` | *Pass phrase* incorrecta | Es `abc123.` |
| `[emerg] ... cannot load certificate "/trabajo/www.bastionado.isc.crt" ... No such file or directory` | El certificado no ha llegado a www | Repite el `scp` del final del paso 3 |
| `nginx: [emerg] bind() to 0.0.0.0:443 failed (98: Address already in use)` | nginx ya estaba arrancado | Aplica los cambios con `nginx -s reload` |
| `[emerg] ... SSL_CTX_use_PrivateKey(...) failed ... key values mismatch` | La clave no corresponde al certificado (has generado otra clave después de la CSR) | Repite la CSR y la firma con la clave actual |
| El navegador no conecta con `www.bastionado.localhost:8443` | nginx no está arrancado o el laboratorio no está desplegado | `ss -ltn` en www debe mostrar el 443; `docker ps` debe mostrar www |
| El navegador sigue avisando tras importar la CA | No marcaste la confianza para sitios web, o importaste otro fichero | Importa `trabajo/ca/CA.pem` en *Autoridades*, con la confianza para identificar sitios web, y recarga |
| `update-ca-certificates` dice `0 added` | El fichero no termina en `.crt` | Cópialo como `/usr/local/share/ca-certificates/ca-bastionado.crt` |
| `scp: ... Permission denied` | Contraseña mal escrita | Es `abc123.`, usuario `root` |
| `502 Bad Gateway` en la intranet | www no llega a la intranet | Comprueba la IP del `upstream` (10.32.1.80) y `ping 10.32.1.80` desde www |
| `ln: failed to create symbolic link ... File exists` | Ya habías activado el sitio | No pasa nada: el enlace ya existe |
| Por `https://intranet.bastionado.isc` aparece la web de www, o `no alternative certificate subject name matches` | El sitio de la intranet no está activo con HTTPS y nginx usa el primero que tiene en el 443 | Comprueba el enlace en `sites-enabled` y `nginx -t && nginx -s reload` |
| `Hace falta un certificado de cliente válido (NONE)` aunque pasas `--cert` | Falta `--key`, o la *pass phrase* de la clave es incorrecta | Pasa `--cert ana.crt --key ana.key --pass abc123.` |
| `400 The SSL certificate error` | El certificado de cliente no está firmado por la CA de `ssl_client_certificate` o ha caducado | Usa `ana.crt` firmado en el paso 9; comprueba con `openssl verify -CAfile CA.pem ana.crt` |
| `401` con certificado | Falta el usuario o la contraseña de la intranet | `-u ana:abc123.` |
| El navegador no pregunta por ningún certificado en la intranet | No has importado `ana.p12`, o lo importaste como autoridad | Impórtalo en *Sus certificados* (*Tus certificados* en Chrome) |
| El navegador sigue mostrando el 403 tras importar el certificado | Recuerda la decisión anterior de no enviar certificado | Cierra el navegador o usa una ventana privada |

## Configurar la práctica de una vez (último recurso)

Si has perdido la configuración (por ejemplo, destruiste el laboratorio y nginx ya no tiene los sitios), el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez los pasos 1 a 4 y 7 a 10.

Úsalo solo si no hay otra forma: no explica nada, y el porqué de cada orden está en los pasos.

```bash
cd practicas/p2-certificados
./configurar-todo.sh        # todos los pasos
./configurar-todo.sh 4      # solo hasta el paso 4: HTTPS en www, sin la intranet
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Crea la clave y el certificado de la CA. Si ya existían, los guarda como `.copia` |
| 2 | Crea la clave y la CSR del servidor (guardando las anteriores como `.copia`) y lleva la CSR a la CA |
| 3 | Firma el certificado con `www.ext` y lo lleva, junto con `CA.pem`, a www |
| 4 | Configura y arranca (o recarga) nginx e instala la CA en el almacén del cliente |
| 5 | Nada: el navegador es cosa tuya |
| 6 | Crea `www.bastionado.isc.p12` y `www.bastionado.isc.der` |
| 7 | Crea en www el sitio de la intranet por HTTP |
| 8 | Crea el certificado de la intranet con la misma CA y pone el sitio con HTTPS |
| 9 | Crea la clave, el certificado y el PKCS#12 de Ana |
| 10 | Pone el sitio que exige certificado de cliente |
| 11 | Nada: el navegador es cosa tuya |

- Usa los mismos comandos de los pasos, con la contraseña `abc123.` en la orden (`-passin`, `-passout`) y `-subj` para los datos.
- Copia los ficheros entre equipos directamente, sin `scp`.
- Se puede repetir. Al rehacer la CA, los certificados anteriores dejan de servir: si tenías importados en el navegador la CA o el certificado de Ana, importa los nuevos.
- Lánzalo desde tu equipo, no dentro de un contenedor, con el laboratorio desplegado.
