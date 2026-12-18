# Práctica 1 · Criptografía y firma digital

En esta práctica cifrarás, descifrarás y firmarás mensajes con OpenSSL entre dos equipos, Alice y Bob, mientras un tercero, Eva, captura todo lo que pasa por la red. Terminarás firmando un contrato en PDF, como se hace con Autofirma. Así verás en cada paso qué protege la criptografía y qué no.

## Qué vas a aprender

Al terminar sabrás cifrar con clave secreta y con clave pública, distinguir cifrar de codificar, explicar por qué en la práctica se combinan los dos tipos de cifrado y comprobar con una firma digital quién escribió un mensaje y que nadie lo ha cambiado, para qué sirve un certificado de firma y cómo se firma y se valida un PDF.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Ver que una red compartida no protege nada | Paso 1 |
| Cifrar y descifrar con una clave secreta (AES) derivada de una contraseña | Paso 2 |
| Distinguir codificación (Base64) de cifrado | Paso 3 |
| Crear un par de claves RSA y repartir la clave pública | Paso 4 |
| Cifrar con la clave pública del destinatario y conocer su límite | Paso 5 |
| Combinar los dos cifrados como hace TLS (cifrado híbrido) | Paso 6 |
| Firmar un mensaje y verificar autoría e integridad | Paso 7 |
| Crear un certificado de firma y el fichero PKCS#12 que usan los programas de firma | Paso 8 |
| Firmar un PDF con una firma visible incrustada (pyHanko) | Paso 9 |
| Validar la firma de un PDF, detectar una manipulación y añadir una segunda firma | Paso 10 |
| (Opcional) Firmar y comprobar la firma con Autofirma en tu equipo | Paso 11 |

## Conceptos clave

**Para qué sirve la criptografía.** Un sistema de información seguro debe garantizar cuatro cosas: **confidencialidad** (solo lo lee quien debe), **integridad** (nadie lo ha cambiado), **autenticación** (sabemos quién lo envía) y **disponibilidad** (está accesible cuando se necesita). La criptografía resuelve las tres primeras. La disponibilidad depende de otras medidas: redundancia, copias de seguridad, protección frente a denegaciones de servicio.

**Cifrado simétrico.** La misma clave secreta cifra y descifra. Es muy rápido y sirve para cualquier volumen de datos. Su problema es el **reparto de la clave**: emisor y receptor deben conocerla sin que nadie más la vea. Algoritmo de referencia: AES, con claves de 128 o 256 bits.

**Cifrado asimétrico o de clave pública.** Cada persona tiene un **par de claves** relacionadas matemáticamente. La **clave pública** se reparte a todo el mundo; la **privada** no sale nunca de su dueño. Lo que se cifra con la pública solo se descifra con la privada. Resuelve el reparto de claves, pero es mucho más lento y solo cifra bloques pequeños. Algoritmos: RSA y los de curva elíptica.

**Resumen (hash).** Una función como SHA-256 convierte cualquier fichero en una huella de tamaño fijo, 256 bits en este caso. Un cambio mínimo en el fichero cambia la huella por completo, y a partir de la huella no se puede reconstruir el fichero.

**Firma digital.** El emisor calcula el resumen del mensaje y lo firma con **su clave privada**. Cualquiera puede verificar la firma con **su clave pública**. Si la verificación es correcta, el mensaje lo firmó el dueño de la clave privada (**autenticación**) y no ha cambiado desde que lo firmó (**integridad**). Firmar no cifra: el mensaje sigue siendo legible.

**Lo que garantiza una firma.** Si la verificación es correcta: **integridad** (el documento no ha cambiado), **autenticidad** (lo firmó quien tiene la clave privada) y **no repudio** (el firmante no puede negar después que lo firmó, siempre que su clave privada sea solo suya). No da confidencialidad: firmar y cifrar son operaciones distintas, y se pueden hacer las dos.

**Firma separada e incrustada.** Una firma separada (*detached*) es un fichero aparte, como la del paso 7 o los `.sig` de las descargas de software. Una firma incrustada va dentro del documento, con el certificado del firmante y, si se quiere, un sello visible: es la de Autofirma o Adobe Acrobat en los PDF (formato PAdES).

**Certificado de firma y PKCS#12.** Una clave pública suelta no dice de quién es. El **certificado** la une a una identidad (nombre, correo, DNI). Los programas de firma usan un fichero **PKCS#12** (`.p12` o `.pfx`) con el certificado y la clave privada juntos, protegido con contraseña. Es lo que descargas cuando obtienes el certificado de la FNMT, y lo que contiene el chip del DNI electrónico (que no deja sacar la clave privada).

**Firma electrónica en la ley.** El reglamento europeo eIDAS distingue la firma electrónica simple, la **avanzada** (vinculada al firmante de forma única y que detecta cualquier cambio posterior, como las de esta práctica) y la **cualificada**, hecha con un certificado cualificado emitido por un prestador de confianza (la FNMT, por ejemplo) y un dispositivo seguro. Solo la cualificada equivale legalmente a la firma manuscrita en toda la UE.

**Codificar no es cifrar.** Una codificación como Base64 transforma datos binarios en texto para poder enviarlos por medios que solo admiten texto, por ejemplo el correo o un campo de una base de datos. No usa ninguna clave: cualquiera la deshace.

## El escenario

Tres equipos en una misma red. La red se comporta como un medio compartido, igual que un hub antiguo o una wifi abierta: todo lo que Alice envía a Bob llega también a Eva. Fichero: `p1-criptografia-firma.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud3/</code> y entra en http://localhost:8003).</div>

```
     alice (10.30.0.10)        bob (10.30.0.20)
            \                    /
             +------- red ------+
                       |
                 eva (10.30.0.66)
```

| Equipo | Papel | IP | Carpeta de trabajo |
| --- | --- | --- | --- |
| alice | Envía los mensajes | 10.30.0.10/24 | `/trabajo` = `trabajo/alice/` |
| bob | Los recibe | 10.30.0.20/24 | `/trabajo` = `trabajo/bob/` |
| eva | Escucha la red | 10.30.0.66/24 | `/trabajo` = `trabajo/eva/` |
| red | Switch que no aprende MAC: reenvía cada trama por todos sus puertos | — | — |

Tres detalles importan:

- **Las direcciones ya están puestas** y cada equipo conoce a los otros por su nombre (`ping bob` funciona). Esta práctica no va de redes.
- **Los ficheros viajan con `nc` (netcat)**, que los envía tal cual, sin ninguna protección. Es el equivalente a mandarlos por correo electrónico sin cifrar: así la única protección es la que añadas tú.
- **Lo que guardas en `/trabajo` no se pierde** al destruir el laboratorio y lo ves desde tu equipo en la carpeta `trabajo/<equipo>/` de esta práctica: así abres los PDF con tu visor. Más detalles en [Trabajar en el laboratorio](../../docs/laboratorio.md).
- `lab-pdf` crea un PDF sencillo con el texto que le pases, porque en el laboratorio no hay LibreOffice.

**Cambios respecto a las prácticas de criptografía y de firma digital en un solo contenedor.** Las dos se han unido en esta. Antes, Alice y Bob eran el mismo contenedor y los ficheros "se enviaban" sin moverse de carpeta; aquí cada uno tiene su equipo, los ficheros pasan por la red y Eva los captura: puedes comprobar lo que antes solo se afirmaba. La firma del PDF, que antes se hacía con Autofirma abierta por X11, se hace con pyHanko, una herramienta de línea de órdenes que produce el mismo tipo de firma (PAdES); Autofirma queda como paso opcional en tu equipo. Los certificados de firma llevan `CA:FALSE` y el uso de clave `nonRepudiation`.

## Puesta en marcha

1. Despliega el laboratorio:
   ```bash
   cd practicas/p1-criptografia-firma
   sudo containerlab deploy -t p1-criptografia-firma.clab.yml
   ```
2. Comprueba que los 4 contenedores están `running` en la tabla final.
3. Abre **tres terminales**, una por equipo: `docker exec -it alice bash`, `docker exec -it bob bash` y `docker exec -it eva bash`. Cada consola empieza en `/trabajo`.
4. En la de **eva**, deja una captura en marcha durante toda la práctica. Muestra el contenido de cada paquete que va al puerto 5000, el que usaréis para enviar ficheros:
   ```bash
   tshark -l -i eth0 -f "tcp port 5000" -Y data -T fields -e data.text -o data.show_as_text:TRUE
   ```
   - `-f "tcp port 5000"` captura solo ese tráfico.
   - `-Y data -T fields -e data.text` muestra solo el contenido de los paquetes, sin cabeceras.
   - Los saltos de línea aparecen como `\n` y los bytes no imprimibles, como símbolos raros.

**Contraseña.** Cuando OpenSSL o pyHanko te pidan una contraseña o *pass phrase*, usa `abc123.` en toda la práctica. En un caso real sería larga y distinta para cada clave.

**Cómo se envía un fichero.** Siempre igual: primero el que recibe se pone a escuchar y después el que envía se conecta.

```bash
# en bob (recibe y guarda en carta.txt; termina solo al acabar la transferencia)
nc -l 5000 > carta.txt
# en alice (envía; -N cierra la conexión al terminar el fichero)
nc -N bob 5000 < carta.txt
```

Al terminar la sesión: `sudo containerlab destroy -t p1-criptografia-firma.clab.yml --cleanup`. Los ficheros de `/trabajo` se conservan.

## Paso 1: la red no protege nada

Alice escribe una carta y se la envía a Bob sin protección:

```bash
# en alice
cat << EOF > carta.txt
Querido Bob:
Nos vemos a las 6 en el puente romano.
Alice
EOF
```

Envíala con el procedimiento de la puesta en marcha (`nc -l 5000 > carta.txt` en bob, `nc -N bob 5000 < carta.txt` en alice). Bob la tiene: `cat carta.txt`. Mira ahora la terminal de **eva**:

```
Querido Bob:\nNos vemos a las 6 en el puente romano.\nAlice\n
```

Eva la ha leído entera sin que Alice ni Bob lo noten. No ha tenido que atacar a nadie: solo escuchar. En una red compartida (wifi abierta, un hub, un switch con el puerto espejo de otro) o en cualquier punto intermedio por el que pase el tráfico, cualquiera puede hacer lo mismo. **La confidencialidad tiene que darla el contenido, no la red.**

## Paso 2: cifrado simétrico

Alice cifra la carta con AES-256 usando una clave secreta que deriva de una contraseña. Bob conoce la contraseña porque la acordaron antes por otro medio, por ejemplo en persona.

```bash
# en alice
openssl enc -aes-256-cbc -pbkdf2 -in carta.txt -out carta.enc
```

```
enter AES-256-CBC encryption password:
Verifying - enter AES-256-CBC encryption password:
```

| Opción | Qué hace |
| --- | --- |
| `enc` | Subcomando de cifrado simétrico |
| `-aes-256-cbc` | Algoritmo AES con clave de 256 bits en modo CBC: cada bloque se mezcla con el anterior, así que dos bloques iguales del original no dan lo mismo cifrado |
| `-pbkdf2` | Deriva la clave de la contraseña con PBKDF2: miles de iteraciones de hash que hacen muy lento probar contraseñas por fuerza bruta. Sin esta opción, OpenSSL usa un método antiguo y avisa de que es inseguro |
| `-in` / `-out` | Fichero original y fichero cifrado |

Mira el principio del fichero cifrado:

```bash
head -c 16 carta.enc | od -c
```

```
0000000   S   a   l   t   e   d   _   _ 236 001 325   A   C 375 342   ,
```

Empieza por `Salted__` seguido de 8 bytes aleatorios: la **sal**. Se mezcla con la contraseña al derivar la clave, así que cifrar dos veces el mismo fichero con la misma contraseña da resultados distintos. La sal no es secreta: Bob la necesita para derivar la misma clave.

Envía `carta.enc` a Bob (`nc -l 5000 > carta.enc` en bob, `nc -N bob 5000 < carta.enc` en alice). Eva ve esto:

```
Salted__��AC��,႙<�P���]��Ҋ��BH��ӣ��[T&G��,Y~�>��v��(����mo\bVf��q
```

Solo distingue la cabecera `Salted__`, que le dice que es un fichero de `openssl enc`, y bytes sin sentido. Bob lo descifra con la misma contraseña:

```bash
# en bob
openssl enc -aes-256-cbc -pbkdf2 -d -in carta.enc -out carta_descifrada.txt
cat carta_descifrada.txt
```

`-d` indica descifrar. El algoritmo y `-pbkdf2` deben ser los mismos que al cifrar: el fichero cifrado no los guarda. Prueba con una contraseña equivocada:

```
bad decrypt
...:error:1C800064:Provider routines:ossl_cipher_unpadblock:bad decrypt:...
```

**Lo que no resuelve.** Alice y Bob han tenido que acordar la contraseña antes. Si la hubieran enviado por la red, Eva la tendría. Con muchos interlocutores, cada pareja necesita su propia clave: para 100 personas, 4950 claves.

## Paso 3: codificar no es cifrar

Base64 representa cualquier fichero con 64 caracteres imprimibles. Se usa, por ejemplo, para los adjuntos del correo electrónico:

```bash
# en alice
openssl enc -base64 -in carta.txt -out carta.b64
cat carta.b64
```

```
UXVlcmlkbyBCb2I6Ck5vcyB2ZW1vcyBhIGxhcyA2IGVuIGVsIHB1ZW50ZSByb21h
bm8uCkFsaWNlCg==
```

No ha pedido contraseña: no hay clave. Envíala a Bob. Eva no ve la carta directamente, pero reconoce Base64 por su aspecto (letras, números, `+`, `/` y el `=` del final) y la decodifica en un momento. En otra terminal de eva:

```bash
# en eva: pega lo que ha capturado (sin las comillas ni el \n)
echo "UXVlcmlkbyBCb2I6Ck5vcyB2ZW1vcyBhIGxhcyA2IGVuIGVsIHB1ZW50ZSByb21hbm8uCkFsaWNlCg==" | openssl enc -base64 -d -A
```

```
Querido Bob:
Nos vemos a las 6 en el puente romano.
Alice
```

`-A` le dice que todo va en una sola línea. Base64 no protege nada. Lo mismo vale para otras codificaciones: hexadecimal, URL encoding, ROT13. Si necesitas confidencialidad, cifra; si además el canal solo admite texto, cifra y después codifica.

Con `openssl help` ves todos los subcomandos de OpenSSL, y con `openssl list -cipher-algorithms` y `openssl list -digest-algorithms`, los algoritmos de cifrado y de resumen que admite.

## Paso 4: el par de claves de Bob

Ahora Bob se crea un par de claves RSA para que cualquiera le pueda escribir sin acordar antes una contraseña.

```bash
# en bob
openssl genrsa -aes256 -out bob_private.pem 2048
```

```
Enter PEM pass phrase:
Verifying - Enter PEM pass phrase:
```

- `2048` es el tamaño de la clave en bits. Hoy es el mínimo aceptable para RSA. 3072 bits se recomiendan para lo que deba seguir siendo seguro más allá de 2030.
- `-aes256` cifra la clave privada en el disco con la *pass phrase*. Si alguien copia el fichero, no le sirve sin ella. Comprueba que está protegida: `head -1 bob_private.pem` muestra `-----BEGIN ENCRYPTED PRIVATE KEY-----`.

**¿Y quitarle la contraseña?** Con `openssl pkey -in bob_private.pem -out bob_private_sin.pem` obtienes una copia sin proteger, más cómoda porque no la pide cada vez. Se hace en servidores que deben arrancar solos, como el nginx de la práctica 2, y entonces su protección son los permisos del fichero. Para una persona, mantenla protegida.

El fichero contiene el par completo. Extrae la parte pública:

```bash
# en bob
openssl rsa -in bob_private.pem -pubout -out bob_public.pem
cat bob_public.pem
```

```
-----BEGIN PUBLIC KEY-----
MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAmMVKwRRl6G5/c2upeNhk
...
SwIDAQAB
-----END PUBLIC KEY-----
```

Con `openssl pkey -pubin -in bob_public.pem -text -noout` ves lo que contiene: el módulo, un número de 2048 bits, y el exponente público, 65537.

Envía `bob_public.pem` a Alice, esta vez desde bob: `nc -l 5000 > bob_public.pem` en alice y `nc -N alice 5000 < bob_public.pem` en bob. Eva la captura entera, y no importa: **la clave pública está hecha para que la tenga todo el mundo.** La seguridad depende de que la privada no salga nunca de Bob.

## Paso 5: cifrar con la clave pública del destinatario

```bash
# en alice
cat << EOF > para_bob.txt
Querido Bob:
El documento que esperas está en la taquilla 23. La combinación es 4815.
Alice
EOF
openssl pkeyutl -encrypt -pubin -inkey bob_public.pem -in para_bob.txt -out para_bob.enc
ls -l para_bob.enc
```

```
-rw-r--r-- 1 root root 256 Dec  4 18:57 para_bob.enc
```

- `pkeyutl -encrypt` cifra con una clave asimétrica.
- `-pubin -inkey bob_public.pem` indica que la clave es una pública y cuál.
- El resultado mide siempre **256 bytes**, lo mismo que la clave (2048 bits), sea cual sea el tamaño del mensaje.

Envía `para_bob.enc` a Bob. Eva solo captura bytes sin sentido, y aunque tiene `bob_public.pem` no le sirve para descifrar: la pública solo cifra. Bob descifra con su privada, y por eso le pide la *pass phrase*:

```bash
# en bob
openssl pkeyutl -decrypt -inkey bob_private.pem -in para_bob.enc -out para_bob.txt
cat para_bob.txt
```

```
Enter pass phrase for bob_private.pem:
```

**El límite.** Prueba a cifrar algo más grande, por ejemplo un fichero de 300 bytes:

```bash
# en alice
head -c 300 /dev/zero > grande.bin
openssl pkeyutl -encrypt -pubin -inkey bob_public.pem -in grande.bin -out grande.enc
```

```
Public Key operation error
...:error:0200006E:rsa routines:ossl_rsa_padding_add_PKCS1_type_2_ex:data too large for key size:...
```

Con una clave de 2048 bits, RSA cifra como mucho **245 bytes** de una vez: los 256 de la clave menos 11 de relleno obligatorio. Además es cientos de veces más lento que AES. El cifrado asimétrico no sirve para cifrar ficheros: sirve para cifrar **claves**.

## Paso 6: cifrado híbrido

La solución es combinar los dos tipos de cifrado, como hacen TLS (HTTPS), el correo cifrado (S/MIME, PGP) o las VPN:

1. Alice genera una **clave de sesión** aleatoria.
2. Cifra el fichero grande con esa clave, con AES: rápido y sin límite de tamaño.
3. Cifra la clave de sesión con la **pública de Bob**, con RSA: solo 64 bytes.
4. Envía las dos cosas. Bob descifra la clave de sesión con su privada y con ella descifra el fichero.

```bash
# en alice: un "informe" de 35 KB (la licencia GPL que trae Debian)
cp /usr/share/common-licenses/GPL-3 informe.txt
openssl rand -hex 32 > clave_sesion.txt
openssl enc -aes-256-cbc -pbkdf2 -pass file:clave_sesion.txt -in informe.txt -out informe.enc
openssl pkeyutl -encrypt -pubin -inkey bob_public.pem -in clave_sesion.txt -out clave_sesion.enc
```

- `openssl rand -hex 32` genera 32 bytes aleatorios, 256 bits, escritos en hexadecimal.
- `-pass file:clave_sesion.txt` toma la contraseña de ese fichero en vez de pedirla.

Envía los dos ficheros a Bob, uno detrás de otro: primero `informe.enc` y después `clave_sesion.enc`, cada uno con su `nc -l` en bob. Eva captura los dos sin poder leer ninguno. En bob:

```bash
openssl pkeyutl -decrypt -inkey bob_private.pem -in clave_sesion.enc -out clave_sesion.txt
openssl enc -aes-256-cbc -pbkdf2 -d -pass file:clave_sesion.txt -in informe.enc -out informe.txt
head -2 informe.txt
```

```
                    GNU GENERAL PUBLIC LICENSE
                       Version 3, 29 June 2007
```

Comprueba que es idéntico al de Alice con su resumen. Ejecuta `sha256sum informe.txt` en los dos equipos: la huella debe coincidir.

```
3972dc9744f6499f0f9b2dbf76696f2ae7ad8af9b23dde66d6af86c9dfb36986  informe.txt
```

Ya no hace falta acordar ninguna contraseña por adelantado. La clave de sesión es nueva en cada envío, así que si algún día se descubre una, solo se pierde ese mensaje.

## Paso 7: firma digital

Bob sabe que solo él puede leer `para_bob.enc`, pero no sabe **quién** lo ha enviado: cualquiera con su clave pública, que es pública, pudo escribirlo. Para demostrar la autoría, Alice firma el mensaje con su propia clave privada.

Alice se crea su par de claves, igual que Bob en el paso 4, y envía su pública a Bob:

```bash
# en alice
openssl genrsa -aes256 -out alice_private.pem 2048
openssl rsa -in alice_private.pem -pubout -out alice_public.pem
```

Envía `alice_public.pem` a Bob. Después Alice firma la carta:

```bash
# en alice
openssl dgst -sha256 -sign alice_private.pem -out para_bob.sig para_bob.txt
```

`dgst -sha256` calcula el resumen SHA-256 de `para_bob.txt`, y `-sign` lo firma con la clave privada de Alice. La firma, `para_bob.sig`, mide 256 bytes. Envía `para_bob.sig` a Bob. Bob ya tiene la carta descifrada del paso 5 y verifica la firma con la clave pública de Alice:

```bash
# en bob
openssl dgst -sha256 -verify alice_public.pem -signature para_bob.sig para_bob.txt
```

```
Verified OK
```

Por dentro, OpenSSL calcula de nuevo el resumen de `para_bob.txt` y comprueba con la clave pública de Alice que la firma corresponde a ese resumen. Si coincide, quedan probadas dos cosas:

- **Autenticación**: la firmó quien tiene la privada de Alice.
- **Integridad**: el texto no ha cambiado ni un bit desde que se firmó.

Compruébalo cambiando un solo carácter:

```bash
# en bob
sed "s/4815/4816/" para_bob.txt > para_bob_cambiado.txt
openssl dgst -sha256 -verify alice_public.pem -signature para_bob.sig para_bob_cambiado.txt
sha256sum para_bob.txt para_bob_cambiado.txt
```

```
...:error:02000068:rsa routines:ossl_rsa_verify:bad signature:...
Verification failure
1710148e154fa8787673ffe8ab1c41b58ce18b7abc54476839fcccb6919a6b4c  para_bob.txt
4a6c61661bce812e3bebba85067661c0da0af1f7cb983dd504d97220db7af565  para_bob_cambiado.txt
```

Un dígito distinto da una huella completamente distinta, y la firma deja de valer.

**Eva intenta suplantar a Alice.** Eva puede escribir una carta y firmarla, pero solo con **su** clave privada:

```bash
# en eva (en otra terminal, sin parar la captura)
openssl genrsa -aes256 -out eva_private.pem 2048
echo "Querido Bob: cambio de planes, la combinación es 0000. Alice" > falsa.txt
openssl dgst -sha256 -sign eva_private.pem -out falsa.sig falsa.txt
```

Envía `falsa.txt` y `falsa.sig` a Bob: la carta con `nc -N bob 5000 < falsa.txt` y la firma con `nc -N bob 5000 < falsa.sig`, cada una con su `nc -l` en bob. Al verificarla con la clave pública de Alice, Bob obtiene `Verification failure`: la firma no es de Alice.

**Resumen de lo que viaja.** Alice envía a Bob el mensaje cifrado con la pública de Bob (confidencialidad) y la firma hecha con su privada (autenticación e integridad). Cada uno usa la **pública del otro** para cifrar o verificar y su **propia privada** para descifrar o firmar.

## Paso 8: el contrato y el certificado de firma

Alice tiene que firmar un contrato en PDF. Créalo en **alice**:

```bash
# en alice
lab-pdf contrato.pdf "Contrato de mantenimiento" \
  "Alice García contrata a Redes Norte S.L. el mantenimiento de los equipos del aula." \
  "Duración: un año desde la firma." "Importe: 1.250 euros"
```

```
[lab-pdf] contrato.pdf: 1 página, 4 línea(s)
```

Ábrelo en tu equipo (`trabajo/alice/contrato.pdf`). Como en el paso 7, el resumen identifica el documento bit a bit. Compruébalo con una copia en la que solo cambia el importe:

```bash
# en alice
sha256sum contrato.pdf
sed "s/1.250/9.250/" contrato.pdf > otro.pdf
sha256sum otro.pdf
cmp -l contrato.pdf otro.pdf
rm otro.pdf
```

```
96aac0668cf62c1b55027e6bf38c2c11b2dc491ccf220ac0e5a5513e26761820  contrato.pdf
6fed7555575f3bf1fa4550c83c63e4987228bf60da17b225d801fae098c1a858  otro.pdf
509  61  71
```

Un solo byte distinto (en la posición 509, un `1`, octal 61, frente a un `9`, octal 71) y los resúmenes no se parecen en nada.

En el paso 7, Bob verificó la firma con `alice_public.pem`, que le llegó por la misma red que el mensaje: si Eva pudiera cambiar el tráfico, le habría enviado su propia clave diciendo que era la de Alice. Hace falta algo que una la clave pública con su dueña: un **certificado**. Crea uno para la clave de Alice. En esta práctica es **autofirmado**: Alice lo firma con su propia clave. Un certificado real lo emitiría una autoridad de certificación como la FNMT, después de comprobar su identidad (en la práctica 2 crearás tu propia autoridad).

```bash
# en alice
openssl req -x509 -new -key alice_private.pem -sha256 -days 365 \
  -subj "/C=ES/O=Bastionado ISC/CN=Alice Garcia/emailAddress=alice@bastionado.isc" \
  -addext "basicConstraints=critical,CA:FALSE" \
  -addext "keyUsage=critical,digitalSignature,nonRepudiation" \
  -out alice.crt
openssl x509 -in alice.crt -noout -subject -issuer -dates -ext basicConstraints,keyUsage
```

```
subject=C=ES, O=Bastionado ISC, CN=Alice Garcia, emailAddress=alice@bastionado.isc
issuer=C=ES, O=Bastionado ISC, CN=Alice Garcia, emailAddress=alice@bastionado.isc
notBefore=Dec  5 10:57:49 2026 GMT
notAfter=Dec  5 10:57:49 2027 GMT
X509v3 Basic Constraints: critical
    CA:FALSE
X509v3 Key Usage: critical
    Digital Signature, Non Repudiation
```

| Parte | Por qué |
| --- | --- |
| `req -x509 -new -key alice_private.pem` | Un certificado para la clave que Alice ya tiene, firmado por ella misma (por eso pide la *pass phrase*) |
| `subject` e `issuer` iguales | Es autofirmado: la titular y la emisora son la misma |
| `basicConstraints=critical,CA:FALSE` | Es un certificado de persona: no puede firmar otros certificados. `req -x509` pone `CA:TRUE` si no se indica |
| `keyUsage=digitalSignature,nonRepudiation` | Sirve para firmar, también documentos que comprometen a la firmante (*nonRepudiation*, que el estándar llama hoy *contentCommitment*) |

El nombre va sin tilde: el sello visible de pyHanko del paso 9 no maneja bien los caracteres no ingleses. En un certificado real, `-utf8` permite escribirlos.

Ahora junta certificado y clave privada en un PKCS#12, el formato que importan Autofirma, los navegadores y los sistemas operativos:

```bash
# en alice
openssl pkcs12 -export -inkey alice_private.pem -in alice.crt -name "Alice Garcia" -out alice.p12
openssl pkcs12 -in alice.p12 -info -noout
```

```
MAC: sha256, Iteration 2048
MAC length: 32, salt length: 8
PKCS7 Encrypted data: PBES2, PBKDF2, AES-256-CBC, Iteration 2048, PRF hmacWithSHA256
Certificate bag
PKCS7 Data
Shrouded Keybag: PBES2, PBKDF2, AES-256-CBC, Iteration 2048, PRF hmacWithSHA256
```

Pide la *pass phrase* de la clave, para leerla, y la contraseña de exportación, que protegerá el `.p12` (y después la de importación, para mostrarlo). Dentro hay un certificado (`Certificate bag`) y la clave privada cifrada (`Shrouded Keybag`). Ese fichero **es la identidad de Alice**: quien lo tenga y sepa su contraseña firma como ella.

## Paso 9: firmar el PDF con pyHanko

En **alice**, firma el contrato dentro del propio PDF, con un sello visible en la primera página:

```bash
# en alice
pyhanko sign addsig --field 1/340,600,560,680/Firma_Alice \
  --reason "Conforme con el contrato" --location "Santiago de Compostela" \
  pkcs12 contrato.pdf contrato-firmado.pdf alice.p12
```

| Parte | Qué hace |
| --- | --- |
| `sign addsig` | Añade una firma |
| `--field 1/340,600,560,680/Firma_Alice` | Crea un campo de firma en la página 1, en el rectángulo de esas coordenadas (en puntos desde la esquina inferior izquierda), llamado `Firma_Alice`. Ahí se dibuja el sello |
| `--reason`, `--location` | Motivo y lugar: quedan dentro de la firma |
| `pkcs12 ... alice.p12` | Firma con el certificado y la clave del PKCS#12. Pide su contraseña |

Abre `trabajo/alice/contrato-firmado.pdf` en tu equipo: verás el sello con el nombre de Alice y la fecha. Si tu visor muestra firmas (Firefox, Okular, Adobe Reader), indicará que hay una firma, aunque de un certificado en el que no confía. Compruébala desde alice con `pdfsig`:

```bash
# en alice
ls -l contrato.pdf contrato-firmado.pdf
pdfsig contrato-firmado.pdf 2>/dev/null
```

```
-rw-r--r-- 1 root root 8916 Dec  5 10:57 contrato-firmado.pdf
-rw-r--r-- 1 root root  827 Dec  5 10:57 contrato.pdf
Digital Signature Info of: contrato-firmado.pdf
Signature #1:
  - Signature Field Name: Firma_Alice
  - Signer Certificate Common Name: Alice Garcia
  - Signer full Distinguished Name: E=alice@bastionado.isc,CN=Alice Garcia,O=Bastionado ISC,C=ES
  - Signing Time: Dec 05 2026 10:57:51
  - Signing Hash Algorithm: SHA-256
  - Signature Type: adbe.pkcs7.detached
  - Signed Ranges: [0 - 2814], [8158 - 8916]
  - Total document signed
  - Signature Validation: Signature is Valid.
  - Certificate Validation: Certificate issuer is unknown.
```

- **El PDF ha crecido 8 KB**: lleva la firma, el certificado de Alice y el dibujo del sello.
- **`Signed Ranges`**: la firma cubre todo el fichero salvo un hueco (bytes 2814 a 8158), que es donde está la propia firma. No puede firmarse a sí misma.
- **`Signature is Valid`**: el documento no ha cambiado desde la firma. **`Certificate issuer is unknown`**: pero nadie de confianza garantiza que el certificado es de Alice.

## Paso 10: Bob valida el contrato y lo firma

Envía a Bob el PDF firmado y el certificado de Alice, cada uno con su `nc -l` en bob (`nc -l 5000 > contrato-firmado.pdf` y `nc -N bob 5000 < contrato-firmado.pdf`; después lo mismo con `alice.crt`). El certificado ya va dentro del PDF, pero Bob necesita saber que debe confiar en él: en la vida real, porque lo emitió una CA en la que confía; aquí, porque Alice se lo entrega aparte (en persona, por ejemplo, comprobando su huella).

Mira la terminal de **eva**: entre los bytes del PDF aparecen `Contrato de mantenimiento`, `Alice García` e `Importe: 1.250 euros`. **La firma no oculta nada**: si el contrato fuera confidencial, habría que cifrarlo además de firmarlo.

En **bob**, valida la firma sin indicar en quién confías:

```bash
# en bob
pyhanko sign validate --pretty-print contrato-firmado.pdf
```

```
...
Trust anchor: "No path to trust anchor found."
The signer's certificate is untrusted.
...
The signature is cryptographically sound.
...
The signature covers the entire file.
...
The signature is judged INVALID.
```

La firma es matemáticamente correcta (`cryptographically sound`) y cubre todo el documento, pero el certificado no lleva a ninguna CA de confianza: un certificado autofirmado lo puede crear cualquiera con el nombre que quiera. Ahora indica que confías en el certificado de Alice:

```bash
# en bob
pyhanko sign validate --pretty-print --trust alice.crt --trust-replace contrato-firmado.pdf
```

```
Trust anchor: "Email Address: alice@bastionado.isc, Common Name: Alice Garcia, Organization: Bastionado ISC, Country: ES"
The signer's certificate is trusted.
The signature is cryptographically sound.
The signature covers the entire file.
The signature is judged VALID.
```

`--trust` añade un certificado de confianza y `--trust-replace` hace que sea el único, sin el almacén del sistema. Prueba a manipular el PDF firmado:

```bash
# en bob
sed "s/1.250/9.250/" contrato-firmado.pdf > contrato-manipulado.pdf
pyhanko sign validate --pretty-print --trust alice.crt --trust-replace contrato-manipulado.pdf
```

```
The signature is cryptographically unsound.
The signature is judged INVALID.
Error: Validation failed
```

El sello sigue dibujado en la página (ábrelo en tu equipo desde `trabajo/bob/`): el dibujo no demuestra nada, lo que cuenta es la validación.

**Una segunda firma.** Bob firma también, como conformidad. Ya tiene su par de claves del paso 4: crea su certificado y su PKCS#12 igual que Alice en el paso 8, y añade su firma:

```bash
# en bob
openssl req -x509 -new -key bob_private.pem -sha256 -days 365 \
  -subj "/C=ES/O=Bastionado ISC/CN=Bob Martinez/emailAddress=bob@bastionado.isc" \
  -addext "basicConstraints=critical,CA:FALSE" \
  -addext "keyUsage=critical,digitalSignature,nonRepudiation" \
  -out bob.crt
openssl pkcs12 -export -inkey bob_private.pem -in bob.crt -name "Bob Martinez" -out bob.p12
pyhanko sign addsig --field 1/340,500,560,580/Firma_Bob --reason "Recibido y conforme" \
  pkcs12 contrato-firmado.pdf contrato-firmado-bob.pdf bob.p12
pyhanko sign validate --pretty-print --trust alice.crt --trust bob.crt --trust-replace contrato-firmado-bob.pdf
```

```
Field 1: Firma_Alice
...
All modifications relate to signing and form filling operations, and they appear to be compatible with the current document modification policy.
...
The signature is judged VALID.
...
Field 2: Firma_Bob
...
The signature covers the entire file.
...
The signature is judged VALID.
```

La segunda firma se añade **al final del fichero** (actualización incremental), sin tocar los bytes que firmó Alice. Por eso la firma de Alice sigue siendo válida, aunque ya no cubre todo el fichero: pyHanko analiza lo añadido después y comprueba que solo es otra firma, no un cambio del contenido. `pdfsig contrato-firmado-bob.pdf 2>/dev/null` lo muestra con los rangos: la firma de Alice cubre hasta el byte 8916 y la de Bob, el fichero entero.

## Paso 11 (opcional): Autofirma en tu equipo

Autofirma es la aplicación de firma de la Administración española. Si la tienes instalada en tu equipo (se descarga de firmaelectronica.gob.es), haz lo mismo con ella:

1. Abre Autofirma y elige `trabajo/alice/contrato.pdf` (el original, sin firmar).
2. Marca "Hacer la firma visible dentro del PDF" y dibuja el rectángulo del sello.
3. Al elegir el certificado, cambia el almacén de claves a **almacén de claves en fichero** y selecciona `trabajo/alice/alice.p12`, con la contraseña `abc123.`.
4. Guarda el resultado y ábrelo en Autofirma (*Ver firma*) o en Adobe Reader: verás la firma y el aviso de que el certificado no es de una CA de confianza.

Con un certificado de la FNMT o el DNI electrónico, el mismo proceso produce una firma que las Administraciones aceptan, porque su CA está en la lista de confianza europea.

En Linux, los ficheros de `trabajo/` pueden ser de `root` (ver [Trabajar en el laboratorio](../../docs/laboratorio.md)). Si Autofirma no puede leer `alice.p12`, cópialo antes a tu carpeta personal con `sudo cp` y cambia su propietario.

## Cuestiones de la práctica explicadas

**¿Qué ha visto Eva en toda la práctica?** El contenido de lo que viajaba en claro (paso 1), lo codificado (paso 3) y las claves públicas (pasos 4 y 7), que no son secretas. De lo cifrado no ha sacado el contenido, pero sí **metadatos**: quién habla con quién, cuándo y cuántos bytes se envían. El cifrado protege el contenido, no el hecho de que haya comunicación.

**¿Por qué AES-256 y PBKDF2?** AES es el estándar de cifrado simétrico y 256 bits hacen inviable probar todas las claves. Pero si la clave sale de una contraseña, el punto débil es la contraseña: un atacante probará contraseñas, no claves. PBKDF2 aplica miles de iteraciones de hash para que cada intento cueste mucho más. Aun así, una contraseña corta como `abc123.` cae enseguida en un ataque de diccionario.

**¿El modo CBC protege la integridad?** No. Si alguien altera `carta.enc`, Bob descifrará un texto alterado o un error, pero nada le avisa de que el fichero fue manipulado. Los modos autenticados como AES-GCM, que usa TLS 1.3, añaden una etiqueta que detecta cualquier cambio. `openssl enc` no los admite, y por eso en el paso 7 la integridad viene de la firma.

**¿Por qué el cifrado asimétrico no sustituye al simétrico?** Por el límite de tamaño (245 bytes con RSA de 2048 bits) y por la velocidad. Cada uno cubre lo que el otro no puede: el asimétrico reparte la clave y el simétrico cifra los datos. Es el cifrado híbrido del paso 6, que usan TLS, SSH, PGP o IPsec.

**¿Qué diferencia hay entre un resumen y una firma?** Cualquiera puede calcular un resumen, así que solo sirve para comparar: si Eva cambia el fichero y también la huella publicada, nadie lo nota. La firma es un resumen que solo puede producir el dueño de una clave privada, y por eso además identifica al autor.

**¿Firmar con la privada es "cifrar con la privada"?** Es una explicación clásica y con RSA se parece mucho a lo que ocurre, pero no es exacta: la firma usa su propio relleno y otros algoritmos, como ECDSA o Ed25519, no cifran nada al firmar. Lo importante es la regla: se firma con la privada propia y se verifica con la pública del firmante.

**¿Y si Eva cambia la clave pública de Bob por la suya cuando viaja hacia Alice?** Es el punto débil de todo lo anterior. Si Eva puede alterar el tráfico, no solo escucharlo, envía a Alice su propia clave pública diciendo que es la de Bob. Alice cifraría para Eva, que lo leería y después lo cifraría con la clave buena para que Bob no sospeche: un ataque de intermediario (*man in the middle*). Nada en `bob_public.pem` dice de quién es. La solución es que alguien de confianza garantice la relación entre una clave pública y su dueño: un **certificado digital** firmado por una **autoridad de certificación**. Lo verás en el paso 8 con un certificado de firma, y en la práctica 2 con una autoridad de certificación.

**¿Qué diferencia hay entre la firma del paso 7 y la del paso 9?** Matemáticamente ninguna: las dos firman un resumen con la clave privada de Alice. La del paso 9 va dentro del PDF en formato estándar (CMS/PAdES) junto con el certificado, la fecha, el motivo y el sello visible, y cualquier lector de PDF sabe comprobarla. La del paso 7 obliga a enviar dos ficheros y a saber cómo verificarlos.

**¿Por qué se puede añadir una segunda firma sin invalidar la primera?** Porque PDF admite actualizaciones incrementales: lo nuevo se añade al final y los bytes firmados no cambian. El validador comprueba la primera firma con los bytes que cubre y después revisa qué se ha añadido: otra firma o rellenar un formulario es aceptable; cambiar el texto de la página no. Una firma de **certificación** (`--certify`) permite al primer firmante decidir qué cambios posteriores se admiten.

**¿Qué pasa con la firma cuando caduca el certificado?** Una firma hecha mientras el certificado era válido sigue siéndolo, pero hay que poder demostrar **cuándo** se firmó: la fecha que pone el firmante no vale como prueba, porque la elige él. Para eso se añade un **sello de tiempo** de una autoridad de sellado (`--timestamp-url` en pyHanko) y, para firmas de larga duración, la información de revocación de ese momento (PAdES-LTA).

**¿Qué pasa si Bob pierde su clave privada? ¿Y si se la roban?** Si la pierde, nadie podrá descifrar lo que se cifró para él: no hay forma de recuperarla. Si se la roban y la *pass phrase* es débil, el ladrón leerá todo lo que se le envió, también lo capturado en el pasado, y podrá firmar como Bob. Por eso las claves privadas se protegen con *pass phrase*, permisos restrictivos y, en entornos serios, en hardware dedicado: tarjetas inteligentes, el DNIe o módulos HSM.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `nc: getaddrinfo for host "bobb" port 5000: Temporary failure in name resolution` | Error al escribir el nombre | Los nombres válidos son `alice`, `bob` y `eva` |
| `nc -N` termina enseguida sin mostrar nada y el fichero no llega | El que recibe no estaba escuchando (con `-v` verías `Connection refused`) | Lanza primero `nc -l 5000 > fichero` en el que recibe |
| El que recibe se queda esperando y el fichero queda vacío | Se envió sin `-N` y la conexión no se cerró | Pulsa Ctrl+C en los dos y repite con `nc -N` |
| La captura de eva no muestra nada | Se lanzó después del envío o no está filtrando el puerto 5000 | Déjala en marcha antes de enviar; comprueba que el envío usa el puerto 5000 |
| `bad decrypt` | Contraseña distinta, o algoritmo u opción `-pbkdf2` distintos al cifrar y al descifrar | Usa exactamente las mismas opciones con `-d` |
| `data too large for key size` | El fichero supera los 245 bytes que cifra RSA de 2048 bits | Es lo esperado: usa cifrado híbrido (paso 6) |
| `Could not find private key from bob_private.pem` ... `maybe wrong password` | *Pass phrase* incorrecta | Escribe la que pusiste al crearla (`abc123.`) |
| `Could not find private key from bob_public.pem` | Falta `-pubin`: OpenSSL espera una clave privada | `-pubin` va siempre que `-inkey` es una clave pública |
| `Verification failure` con el mensaje correcto | Se verifica con otra clave pública, o la firma es de otra versión del fichero | Verifica con `alice_public.pem` y el `para_bob.txt` descifrado |
| pyHanko: `Error: Generic processing error.` al firmar | Contraseña del `.p12` incorrecta o fichero equivocado | Es `abc123.`. Comprueba el fichero con `openssl pkcs12 -in alice.p12 -info -noout` |
| pyHanko: `Signature field with name Firma_Alice appears to be filled already` | Ese campo ya está firmado en el PDF de entrada | Firma el PDF original o usa otro nombre de campo |
| pyHanko avisa de que usa la lista de confianza del sistema | No has puesto `--trust` | Es un aviso; con `--trust alice.crt --trust-replace` desaparece |
| `pdfsig` muestra `NSS_Init failed` | No hay almacén de certificados de NSS en el equipo | Es un aviso; por eso las órdenes llevan `2>/dev/null` |
| El sello aparece fuera de sitio o con letras separadas | Coordenadas fuera de la página o nombre con tildes | El rectángulo `340,600,560,680` cabe en un A4; usa nombres sin tildes en el certificado |
| En tu equipo no puedes borrar los ficheros de `trabajo/` | Los creó root dentro del contenedor | Bórralos desde el contenedor o con `sudo` |

## Configurar la práctica de una vez (último recurso)

Si has perdido tus ficheros y necesitas llegar rápido a un paso concreto, el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta genera de una vez los ficheros de cada paso en las carpetas de alice, bob y eva.

Úsalo solo si no hay otra forma: no explica nada y la práctica consiste precisamente en lo que hace. El porqué de cada orden está en los pasos.

```bash
cd practicas/p1-criptografia-firma
./configurar-todo.sh        # pasos 1 a 10
./configurar-todo.sh 5      # solo hasta el paso 5
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Crea `carta.txt` en alice y la copia a bob |
| 2 | Cifra la carta (`carta.enc`) y la descifra en bob |
| 3 | Codifica la carta en Base64 (`carta.b64`) |
| 4 | Crea el par de claves de Bob y copia la pública a alice |
| 5 | Cifra `para_bob.txt` con la pública de Bob y la descifra en bob |
| 6 | Cifrado híbrido del informe y descifrado en bob |
| 7 | Crea el par de claves de Alice, firma la carta y verifica la firma en bob |
| 8 | Crea `contrato.pdf`, `alice.crt` y `alice.p12` en alice |
| 9 | Firma el PDF con pyHanko (`contrato-firmado.pdf`) |
| 10 | Lleva el PDF firmado y `alice.crt` a bob, crea `bob.crt` y `bob.p12` y añade su firma (`contrato-firmado-bob.pdf`) |
| 11 | Nada: Autofirma es cosa tuya |

- Usa los mismos comandos de los pasos con la contraseña `abc123.` escrita en la orden (`-pass`, `-passin`, `-passout` y `--passfile`), en vez de pedirla. Es lo que no debes hacer con una contraseña de verdad: queda en el historial de órdenes.
- Copia los ficheros de un equipo a otro directamente, sin `nc`: Eva no ve nada.
- Se puede repetir. Si ya existe una clave privada, la renombra a `.copia` antes de crear la nueva.
- Lánzalo desde tu equipo, no dentro de un contenedor, con el laboratorio desplegado.
