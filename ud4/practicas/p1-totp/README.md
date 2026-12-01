# Práctica 1 · TOTP (RFC 6238)

Vas a enrolar tu móvil como segundo factor en una aplicación web, a calcular a mano el código de 6 dígitos que genera y a comprobar qué la protege y qué no: la ventana de tolerancia, el bloqueo por intentos y el sitio donde se guarda la semilla.

## Qué vas a aprender

| Objetivo | Paso |
| --- | --- |
| Enrolar una app de autenticación con un código QR `otpauth://` | 1 |
| Relacionar la hora con el contador $C$ y ver por qué el código cambia cada 30 segundos | 2 |
| Calcular un TOTP paso a paso: Base32, HMAC-SHA1, truncado dinámico y módulo | 3 |
| Entender la ventana de tolerancia y su coste en seguridad | 4 |
| Medir la fuerza bruta sobre 6 dígitos y el efecto de un bloqueo por intentos | 5 |
| Localizar la semilla en la sesión y valorar qué pasa si alguien la roba | 6 |
| Usar la versión de consola del mismo algoritmo | 7 |

## Conceptos clave

**Factores de autenticación.** Algo que **sabes** (contraseña), algo que **tienes** (un móvil, una llave) y algo que **eres** (biometría, práctica 2). La autenticación multifactor (MFA) combina factores de tipos distintos: robar la contraseña no basta si además hace falta el móvil.

**Semilla (secreto compartido).** Una clave aleatoria, normalmente de 160 bits, codificada en **Base32** (letras A-Z y dígitos 2-7, sin confusiones entre 0/O ni 1/I). La tienen el servidor y tu app desde el enrolamiento. Quien tenga la semilla genera los mismos códigos que tu móvil.

**HOTP (RFC 4226).** Código de un solo uso a partir de la semilla $K$ y un **contador** $C$ que avanza con cada código:

$$\text{HOTP}(K, C) = \text{Truncar}(\text{HMAC-SHA1}(K, C)) \bmod 10^6$$

Problema: si pides varios códigos en el móvil sin usarlos, su contador se adelanta al del servidor y hay que resincronizar.

**TOTP (RFC 6238).** Es HOTP con un contador que sale del reloj. $T$ es la hora Unix (segundos desde el 1 de enero de 1970, UTC) y 30 segundos es el **paso**:

$$C = \left\lfloor \frac{T}{30} \right\rfloor$$

El móvil y el servidor no necesitan comunicarse: les basta con la misma semilla y la misma hora. Por eso el código se genera sin cobertura.

**Truncado dinámico.** El HMAC-SHA1 produce 20 bytes. Para sacar un número de 6 cifras:

1. El *offset* son los 4 bits bajos del último byte: $\text{offset} = \text{HMAC}[19] \mathbin{\&} \text{0x0F}$ (entre 0 y 15).
2. Se leen 4 bytes desde ese *offset* y se quita el bit de signo (máscara `0x7FFFFFFF`): un entero de 31 bits.
3. $\text{TOTP} = \text{entero} \bmod 10^6$, con ceros a la izquierda si hace falta.

**Ventana de tolerancia ($W$).** El servidor acepta el código actual y los de las $W$ ventanas anteriores y posteriores, por si los relojes no coinciden exactamente. Con $W = 1$ se aceptan 3 códigos a la vez; en general, $2W + 1$.

**URI `otpauth://`.** Lo que contiene el QR del enrolamiento: tipo, cuenta, emisor y semilla.

```
otpauth://totp/Ciberseguridad-TOTP:usuario%40laboratorio.local?secret=S5HR6VERVJMGOF7DTLGETEB2H5FWANYF&issuer=Ciberseguridad-TOTP
```

## El escenario

Una aplicación web (Flask) en un contenedor. Cada navegador que la abre recibe su propia semilla, y la aplicación muestra en tiempo real todos los valores intermedios del cálculo.

```mermaid
sequenceDiagram
    participant M as App del móvil
    participant N as Navegador
    participant S as Servidor (contenedor)
    N->>S: GET / (primera visita)
    S->>S: genera una semilla y la guarda en la sesión
    S-->>N: página con el QR otpauth:// y la semilla
    M->>N: escanea el QR (enrolamiento)
    Note over M,S: A partir de aquí, móvil y servidor calculan<br/>TOTP(semilla, hora) cada uno por su cuenta
    N->>S: POST /api/verificar {token, window}
    S->>S: TOTP de las ventanas C-W ... C+W
    S-->>N: válido o inválido (y bloqueo tras 5 fallos)
```

| Fichero | Qué hace |
| --- | --- |
| [`app.py`](app.py) | La aplicación web. `desglosar_rfc6238()` calcula el TOTP a mano, paso a paso, sin la librería; `obtener_secreto()` guarda la semilla en la sesión |
| [`cli.py`](cli.py) | Versión de consola: genera una semilla, dibuja el QR con caracteres y verifica los códigos que escribas |
| `templates/index.html` | La página: tarjeta 1 (enrolamiento), 2 (validación) y 3 (cálculo en tiempo real) |
| [`Dockerfile`](Dockerfile) | Imagen `python:3.10-slim`, usuario sin privilegios `appuser` y `HEALTHCHECK` contra `/health` |
| [`docker-compose.yml`](docker-compose.yml) | Puerto 5000 y variables de entorno |
| [`requirements.txt`](requirements.txt) | Flask, pyotp (la librería TOTP de referencia), qrcode y Pillow |

| Petición | Qué devuelve |
| --- | --- |
| `GET /` | La página, con el QR y la semilla de tu sesión |
| `GET /api/estado` | Los valores del cálculo en este instante: `unix_time`, `counter`, `hmac_hex`, `offset`, `binary_code`, `otp` y `pyotp_check` (el mismo código calculado por pyotp) |
| `POST /api/verificar` | Comprueba `{"token": "...", "window": N}`. La ventana se limita a `TOTP_MAX_VENTANA` |
| `POST /api/reiniciar` | Semilla nueva para tu sesión (y borra el bloqueo) |
| `GET /health` | `{"status":"ok"}`, para el `HEALTHCHECK` |

| Variable de entorno | Valor | Significado |
| --- | --- | --- |
| `FLASK_SECRET_KEY` | aleatoria al arrancar | Clave con la que se firma la cookie de sesión. Si no la fijas, cambia en cada arranque y todas las sesiones (y sus semillas) se pierden |
| `TOTP_MAX_VENTANA` | `2` | Ventana máxima que acepta el servidor, pida lo que pida el navegador |
| `TOTP_MAX_INTENTOS` | `5` | Fallos seguidos antes del bloqueo |
| `TOTP_BLOQUEO_SEGUNDOS` | `30` | Duración del bloqueo |

## Puesta en marcha

Necesitas Docker (ver [Trabajar con Docker](../../docs/docker.md)) y una app de autenticación en el móvil: Aegis, FreeOTP, Google Authenticator o Microsoft Authenticator.

1. Levanta la práctica:
   ```bash
   cd practicas/p1-totp
   docker compose up -d --build
   ```
2. Comprueba que está sana: `docker compose ps` debe mostrar `Up ... (healthy)` en `totp_lab_container`.
3. Abre http://localhost:5000. Verás las tres tarjetas: **1. Enrolamiento MFA**, **2. Validación de Token** y **3. Cálculo Interno RFC 6238**.

Al terminar: `docker compose down`.

## Paso 1: enrolamiento

1. En la app del móvil, añade una cuenta escaneando el QR de la tarjeta 1. Aparecerá **Ciberseguridad-TOTP** con un código de 6 dígitos que cambia cada 30 segundos.
2. Compara ese código con **OTP Calculado** de la tarjeta 3: deben coincidir.
3. Anota la semilla (el texto de 32 caracteres bajo el QR). La usarás en los pasos siguientes.

**Sin móvil.** Puedes hacer de "app" con la librería pyotp del contenedor. Cambia `TU_SEMILLA` por la tuya:

```bash
docker exec totp_lab_container python -c "import pyotp; print(pyotp.TOTP('TU_SEMILLA').now())"
```

**Por qué el QR y no la semilla a mano.** Es lo mismo: el QR solo evita errores al teclear 32 caracteres. Las apps permiten también introducir la semilla manualmente. Fíjate en que en este momento la semilla viaja por pantalla: el enrolamiento es el momento más delicado, porque quien vea o fotografíe el QR tendrá tu segundo factor para siempre.

## Paso 2: el cálculo en tiempo real

Observa la tarjeta 3 durante un minuto:

| Campo | Qué ves | Por qué |
| --- | --- | --- |
| Marca de Tiempo Unix ($T$) | Sube de 1 en 1 cada segundo | Es la hora Unix del servidor |
| Contador de Ventana ($C$) | Fijo durante 30 segundos, luego sube 1 | $C = \lfloor T / 30 \rfloor$: la división entera no cambia hasta que $T$ cruza un múltiplo de 30 |
| HMAC-SHA1 | 40 cifras hexadecimales (20 bytes) que cambian por completo al cambiar $C$ | Un HMAC cambia de forma impredecible aunque la entrada solo cambie en 1 |
| Offset Dinámico | Un número entre 0 y 15 | La última cifra hexadecimal del HMAC, en decimal |
| Binario Truncado | Un entero de hasta 10 cifras | Los 4 bytes leídos desde el offset, sin el bit de signo |
| OTP Calculado y Verificación PyOTP | El mismo código | La implementación a mano y la librería dan lo mismo |

Comprueba la fórmula del contador con un valor real. Si la tarjeta muestra $T = 1796145617$:

$$C = \left\lfloor \frac{1796145617}{30} \right\rfloor = 59871520$$

y el código cambiará cuando $T$ llegue a $59871521 \times 30 = 1796145630$, es decir, dentro de 13 segundos. Eso es lo que marca **Tiempo restante ventana**.

## Paso 3: calcula tú el código

Ahora harás el mismo cálculo que `desglosar_rfc6238()`, con Python dentro del contenedor y sin pyotp. Cambia la semilla por la tuya:

```bash
docker exec totp_lab_container python -c "
import base64, hmac, hashlib, struct, time
semilla = 'S5HR6VERVJMGOF7DTLGETEB2H5FWANYF'
clave = base64.b32decode(semilla)                        # 1. Base32 -> 20 bytes
c = int(time.time()) // 30                               # 2. contador
h = hmac.new(clave, struct.pack('>Q', c), hashlib.sha1).digest()   # 3. HMAC-SHA1
offset = h[-1] & 0x0F                                    # 4. truncado dinámico
binario = struct.unpack('>I', h[offset:offset+4])[0] & 0x7FFFFFFF
print('C =', c, '| HMAC =', h.hex(), '| offset =', offset, '| binario =', binario, '| TOTP =', f'{binario % 10**6:06d}')
"
```

Salida (con otra semilla u otra hora, los números serán otros):

```
C = 59871521 | HMAC = 9a6d48f2956e1e3d6c9cd1f3b05c68842bd2585b | offset = 11 | binario = 1940937832 | TOTP = 937832
```

Compara cada valor con la tarjeta 3 y con tu móvil. Después, sigue el truncado a mano con esa salida:

1. Último byte del HMAC: `5b`. Sus 4 bits bajos: `0xb` = **11**. Ese es el offset.
2. Bytes 11 a 14 del HMAC (cuenta desde 0, dos cifras hexadecimales por byte): `f3 b0 5c 68` → `0xf3b05c68`.
3. Sin el bit de signo: `0xf3b05c68 & 0x7FFFFFFF` = `0x73b05c68` = **1940937832**.
4. $1940937832 \bmod 10^6$ = **937832**.

**Detalles de cada línea.**

- `struct.pack('>Q', c)`: el contador va como entero de 8 bytes en orden *big-endian* (el byte más significativo primero), como exige el RFC. Con otro orden el HMAC sería otro y el código no coincidiría con el del móvil.
- `& 0x7FFFFFFF`: quita el bit más alto para que el número sea siempre positivo, interpreten como interpreten los 4 bytes los distintos lenguajes.
- El offset variable hace que los 4 bytes usados cambien de un código a otro.

La implementación de `app.py` reproduce los vectores de prueba oficiales del apéndice B del RFC 6238 (por ejemplo, con la semilla de prueba y $T = 59$ da `94287082` en 8 dígitos).

## Paso 4: verificación y ventana de tolerancia

1. Introduce en la tarjeta 2 el código de tu móvil, con **Tolerancia 1**, y pulsa **Verificar OTP**: `✓ ¡AUTENTICACIÓN CORRECTA! Token válido.`
2. Saca los códigos de la ventana anterior, la actual y la siguiente (con tu semilla):
   ```bash
   docker exec totp_lab_container python -c "
   import pyotp, time
   t = pyotp.TOTP('TU_SEMILLA')
   print('anterior', t.at(time.time() - 30), '| actual', t.now(), '| siguiente', t.at(time.time() + 30))"
   ```
3. Prueba el código **anterior** con cada tolerancia:

| Tolerancia | Resultado con el código anterior | Por qué |
| --- | --- | --- |
| 0 | `✗ TOKEN INVÁLIDO o CADUCADO` | Solo se acepta $C$ |
| 1 | Válido | Se aceptan $C-1$, $C$ y $C+1$ |
| 2 | Válido | Se aceptan de $C-2$ a $C+2$ |

Repite con el código **siguiente**: también se acepta con tolerancia 1. Un móvil con el reloj adelantado unos segundos genera ya el código siguiente.

**La ventana la decide el servidor.** El desplegable envía `window` en la petición, pero el servidor la limita a `TOTP_MAX_VENTANA` (2). Compruébalo pidiendo una ventana de 9:

```bash
curl -s -H 'Content-Type: application/json' -d '{"token":"123456","window":9}' http://localhost:5000/api/verificar
```

```
{"intentos_restantes":4,"token_actual":"104640","token_ingresado":"123456","valido":false,"window_usada":2}
```

`window_usada` es 2: lo que llega del cliente nunca es de fiar. Si el servidor aceptara cualquier ventana, con `window: 1000000` cualquier código sería válido.

## Paso 5: fuerza bruta y bloqueo

Con 6 dígitos hay $10^6$ códigos posibles y, con ventana $W$, $2W + 1$ de ellos son válidos a la vez. La probabilidad de acertar en un intento al azar es:

$$P = \frac{2W + 1}{10^6} \qquad W = 1 \Rightarrow P = 3 \times 10^{-6}$$

Poca para un intento, pero un script prueba miles por segundo. Por eso hace falta un **bloqueo**: aquí, 5 fallos seguidos bloquean la verificación 30 segundos.

1. En la web, introduce 5 códigos incorrectos. El quinto ya activa el bloqueo, y el siguiente intento muestra `⏳ Bloqueado por demasiados intentos fallidos. Espera 29s.`
2. Hazlo desde la terminal, guardando la cookie de sesión en un fichero como haría un navegador:
   ```bash
   curl -s -c sesion.txt -o /dev/null http://localhost:5000/
   for i in 1 2 3 4 5 6; do
     curl -s -o /dev/null -w "%{http_code} " -b sesion.txt -c sesion.txt \
       -H 'Content-Type: application/json' -d '{"token":"000000","window":1}' \
       http://localhost:5000/api/verificar
   done; echo
   ```
   ```
   200 200 200 200 200 429
   ```
   Los cinco primeros fallos responden 200 (`"valido": false`); el sexto, **429 Too Many Requests**.
3. Repite el bucle **sin** `-b sesion.txt -c sesion.txt`:
   ```
   200 200 200 200 200 200
   ```
   Nunca se bloquea. El contador de fallos está guardado en la cookie de sesión: si el cliente no la devuelve, cada petición empieza de cero. Lo explica la cuestión sobre el bloqueo.

## Paso 6: dónde vive la semilla

1. Abre http://localhost:5000 en otro navegador o en una ventana privada: la semilla y el QR son **distintos**. Cada sesión tiene su propia semilla; si todas compartieran una, cualquiera podría generar los códigos de los demás.
2. Busca la cookie: herramientas de desarrollador del navegador (`F12`) → *Aplicación* (*Almacenamiento* en Firefox) → *Cookies* → `http://localhost:5000` → `session`. Su valor tiene tres partes separadas por puntos:
   ```
   eyJ0b3RwX3NlY3JldCI6IlM1SFI2VkVSVkpNR09GN0RUTEdFVEVCMkg1RldBTllGIn0.aw8B8A._vS0uyKfXVdUSe6x70EttpcGipI
   ```
3. Decodifica la primera parte (es Base64, no está cifrada):
   ```bash
   docker exec totp_lab_container python -c "import base64,sys; print(base64.urlsafe_b64decode(sys.argv[1].split('.')[0] + '==').decode())" 'PEGA_AQUI_TU_COOKIE'
   ```
   ```
   {"totp_secret":"S5HR6VERVJMGOF7DTLGETEB2H5FWANYF"}
   ```

Ahí está la semilla, en claro. Las otras dos partes son la fecha y una **firma** hecha con `FLASK_SECRET_KEY`: la firma impide **modificar** la cookie sin que el servidor lo note, pero no impide **leerla**. Flask guarda la sesión en el navegador firmada, no cifrada.

Consecuencia: quien consiga esta cookie (un programa malicioso en el equipo, un fallo XSS en la web, un ordenador compartido) tiene la semilla y puede generar tus códigos indefinidamente. En un sistema real, la semilla se guarda en el servidor (cifrada en la base de datos) y nunca vuelve al navegador después del enrolamiento.

## Paso 7: versión de consola

`cli.py` hace lo mismo en la terminal: genera una semilla, dibuja el QR con caracteres y verifica los códigos con ventana 1.

```bash
docker exec -it totp_lab_container python cli.py
```

```
============================================================
  LABORATORIO TOTP (RFC 6238) - MODO CONSOLA
============================================================

[1] Clave Secreta en Base32 generada: X22DH3PSYWUKNKFITQYTNZBQ6YU7FU33

[2] Escanea este código QR con tu app MFA (Aegis, Google Auth, FreeOTP):
   (QR dibujado con caracteres)
URI de Aprovisionamiento: otpauth://totp/CursoCiberseguridad:usuario%40ejemplo.com?secret=X22DH3PSYWUKNKFITQYTNZBQ6YU7FU33&issuer=CursoCiberseguridad

[Tiempo rest. ventana actual: 3s]
Introduce el token de 6 dígitos (o 'q' para salir):
```

Escanea el QR (si la terminal es pequeña, amplíala o reduce la letra), escribe el código del móvil y luego uno incorrecto. Con uno incorrecto, el programa muestra el código que esperaba. Sal con `q` o `Ctrl+C`.

La semilla de la consola es otra cuenta distinta de la de la web: en el móvil tendrás dos entradas.

## Cuestiones de la práctica explicadas

**¿Por qué la app genera códigos válidos sin conexión?** Porque solo necesita la semilla, que recibió en el enrolamiento, y la hora de su reloj. El servidor hace el mismo cálculo por su cuenta. No hay ningún mensaje entre los dos al generar el código.

**¿Qué problema de HOTP resuelve TOTP?** La desincronización del contador. En HOTP, cada código pedido en el móvil y no usado adelanta su contador respecto al del servidor. En TOTP el contador es la hora, que los dos conocen sin coordinarse. A cambio, TOTP depende de que los relojes coincidan.

**¿Qué pasa si el reloj del móvil está mal?** Con unos segundos de diferencia, la ventana de tolerancia lo absorbe. Con más de $30 \cdot W$ segundos, todos los códigos fallan. Por eso los móviles y los servidores se sincronizan por NTP.

**¿Por qué no usar una ventana grande y olvidarse del reloj?** Cada unidad de ventana añade dos códigos válidos a la vez: la probabilidad de acertar al azar crece y un código capturado sigue sirviendo más tiempo. Además, cada ventana obliga al servidor a calcular dos HMAC más por intento. $W = 1$ es el compromiso habitual.

**¿Sigue siendo seguro HMAC-SHA1?** Para esto, sí. Los ataques conocidos contra SHA-1 permiten fabricar dos mensajes con el mismo hash (colisiones), pero un HMAC depende de una clave secreta y esos ataques no permiten calcularlo sin ella. El RFC admite SHA-256 y SHA-512, pero muchas apps solo usan SHA-1.

**¿Cuánto tardaría un script en probar todos los códigos sin bloqueo?** Con 1000 intentos por segundo, recorrer el millón de códigos lleva unos 17 minutos, y como el código cambia cada 30 segundos, en la práctica basta con acertar en algún momento: en promedio, con $W = 1$, uno de cada 333 333 intentos. Con el bloqueo de esta práctica, 5 intentos cada 30 segundos, esos 333 333 intentos llevan unos 23 días: mucho mejor, pero no imposible. Por eso los sistemas reales alargan el bloqueo con cada serie de fallos y avisan al usuario.

**¿Por qué el bloqueo de esta aplicación no protege de verdad?** Porque guarda el contador de fallos en la cookie, que controla el cliente: basta con no devolverla (paso 5). Aquí no tiene consecuencias, porque una sesión nueva tiene también una semilla nueva y el atacante no estaría atacando a nadie. Pero en una aplicación con cuentas, el contador debe guardarse en el servidor y asociarse a la **cuenta**, no a la sesión. Y además conviene limitar por dirección IP.

**¿Qué ocurre si alguien roba la semilla?** Genera tus códigos para siempre, igual que tu móvil, y no te enterarás. Por eso la semilla se guarda cifrada en el servidor, el QR solo se muestra una vez y, si se sospecha un robo, hay que volver a enrolar con una semilla nueva. En esta práctica la semilla viaja en una cookie legible (paso 6), que es justo lo que no se debe hacer.

**¿TOTP impide el phishing?** No. Si una web falsa te pide el usuario, la contraseña y el código, el atacante puede usarlos en la web real durante esos 30 segundos. Los métodos que lo impiden (FIDO2, llaves de seguridad, *passkeys*) comprueban la dirección de la web antes de responder.

**¿Es mejor TOTP que un código por SMS?** Sí. El SMS se puede interceptar (duplicando la SIM o con fallos de la red telefónica) y depende de la cobertura. TOTP funciona sin red y la semilla no sale del móvil.

**Esta aplicación muestra el código válido en pantalla, ¿no anula el segundo factor?** En una aplicación real, sí: la tarjeta 3 no existiría. Aquí está para que puedas seguir el algoritmo. Por eso, la seguridad de esta aplicación no se mide por lo que ves en ella, sino por las preguntas anteriores.

## Problemas frecuentes

| Síntoma | Causa | Solución |
| --- | --- | --- |
| El código del móvil nunca es válido y no coincide con **OTP Calculado** | La hora del móvil o la de tu equipo está mal (el contenedor usa la de tu equipo) | Activa la hora automática en el móvil y comprueba la del equipo con `date -u` |
| El código del móvil no coincide pero la hora está bien | El móvil tiene la cuenta de otra semilla (enrolaste antes de pulsar **Reiniciar práctica**, o en otro navegador) | Borra la cuenta del móvil y escanea el QR actual |
| Tras reiniciar el contenedor, la web muestra otra semilla | `FLASK_SECRET_KEY` cambia en cada arranque y la cookie anterior deja de ser válida | Vuelve a enrolar, o fija `FLASK_SECRET_KEY` en `docker-compose.yml` |
| `⏳ Bloqueado por demasiados intentos fallidos` | 5 fallos seguidos | Espera 30 segundos o pulsa **Reiniciar práctica** |
| La app no lee el QR | Pantalla con poco contraste o QR demasiado pequeño | Aumenta el zoom del navegador, o introduce la semilla a mano en la app |
| `port is already allocated` al levantar | Otro programa usa el puerto 5000 | Ver [Trabajar con Docker](../../docs/docker.md#problemas-frecuentes) |
| `docker exec ... python cli.py` no deja escribir | Falta `-it` | `docker exec -it totp_lab_container python cli.py` |
