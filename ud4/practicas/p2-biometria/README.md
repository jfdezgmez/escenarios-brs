# Práctica 2 · Biometría facial

Vas a registrar tu cara en una aplicación de reconocimiento facial con prueba de vida, a comprobar cuándo te reconoce y cuándo no, y a atacarla: con una foto, cambiando los umbrales y saltándote la prueba de vida desde el navegador.

## Qué vas a aprender

| Objetivo | Paso |
| --- | --- |
| Registrar un rostro y ver qué se guarda realmente: un vector de 128 números | 1 |
| Verificar (1:1) con prueba de vida por parpadeo | 2 |
| Identificar (1:N) entre varios usuarios y distinguir los dos modos | 3 |
| Comprobar qué detiene la prueba de vida y qué no (foto y vídeo) | 4 |
| Relacionar el umbral con los falsos aceptados y los falsos rechazados | 5 |
| Ver que la decisión final la toma el navegador y saltársela | 6 |

## Conceptos clave

**Biometría.** Autenticar por algo que **eres**: la cara, la huella, el iris, la voz. No se olvida ni se presta, pero tampoco se puede cambiar si se filtra, y nunca da un sí o un no exacto: dos fotos tuyas nunca son idénticas.

**Embedding facial.** Una red neuronal (la de la librería dlib, a través de `face_recognition`) convierte una cara en un vector de **128 números**. Está entrenada para que las fotos de la misma persona den vectores cercanos y las de personas distintas, lejanos. El sistema no compara imágenes píxel a píxel: compara vectores.

**Distancia y umbral.** La cercanía se mide con la distancia euclídea entre los dos vectores $p$ y $q$:

$$d(p, q) = \sqrt{\sum_{i=1}^{128} (p_i - q_i)^2}$$

Si $d \le 0{,}50$ (el **umbral**), se considera la misma persona. Valores reales de esta aplicación:

| Comparación | Distancia |
| --- | --- |
| La misma foto con la que se registró | 0,00 |
| Otra foto de la misma persona | 0,35 |
| Dos personas distintas | 0,82 - 0,84 |

**Falsos aceptados y falsos rechazados.** Con un umbral alto, el sistema acepta a personas que se parecen a ti (**FAR**, *False Acceptance Rate*). Con uno bajo, te rechaza a ti en una foto con otra luz (**FRR**, *False Rejection Rate*). Bajar uno sube el otro: el umbral es una decisión de seguridad, no un detalle técnico.

**Verificación (1:1) e identificación (1:N).** En la **verificación** dices quién eres ("soy ana") y el sistema te compara solo con la plantilla de ana: es el desbloqueo del móvil. En la **identificación** no dices nada y el sistema te compara con todas las plantillas y devuelve la más cercana: es la videovigilancia. Con más usuarios registrados, la identificación tiene más ocasiones de equivocarse.

**Prueba de vida (*liveness*) y ataque de presentación.** Un **ataque de presentación** (*spoofing*) consiste en mostrar a la cámara una foto, un vídeo o una máscara de la víctima. La prueba de vida intenta detectar que delante hay una persona real. Aquí se pide **parpadear**, y el parpadeo se mide con el **EAR** (*Eye Aspect Ratio*), calculado con 6 puntos de cada ojo:

$$\text{EAR} = \frac{\lVert p_2 - p_6 \rVert + \lVert p_3 - p_5 \rVert}{2 \, \lVert p_1 - p_4 \rVert}$$

Es la altura del ojo entre su anchura: unos 0,30 con el ojo abierto y por debajo de 0,21 al cerrarlo. Un parpadeo es pasar de abierto a cerrado y volver a abierto. Una foto mantiene el EAR constante.

## El escenario

Una aplicación web (Flask, OpenCV y dlib) en un contenedor. El navegador captura la cámara y envía fotogramas; el servidor calcula embeddings, distancias y EAR.

```mermaid
sequenceDiagram
    participant N as Navegador (cámara)
    participant S as Servidor (contenedor)
    participant D as data/usuarios/
    Note over N,D: Registro
    N->>S: POST /api/registrar {nombre, foto}
    S->>S: detecta 1 cara y calcula su embedding (128 números)
    S->>D: guarda ana.npy
    Note over N,D: Verificación: 5 fotogramas por segundo
    loop cada 200 ms
        N->>S: POST /api/verificar {nombre o vacío, fotograma}
        S->>D: carga la plantilla (1:1) o todas (1:N)
        S-->>N: {reconocido, usuario, distancia, ear, ojo_cerrado}
        N->>N: cuenta los parpadeos
    end
    N->>N: ¿parpadeos suficientes? -> ACCESO CONCEDIDO
```

Fíjate en la última línea: el contador de parpadeos y la decisión final están en el **navegador**. Lo aprovecharás en el paso 6.

| Fichero | Qué hace |
| --- | --- |
| [`app.py`](app.py) | La aplicación web: detección de caras, embeddings, distancia, EAR y gestión de usuarios. `ruta_usuario()` limpia el nombre antes de usarlo como fichero |
| `templates/index.html` | La página: vídeo de la cámara, registro, verificación y el contador de parpadeos |
| [`Dockerfile`](Dockerfile) | Imagen en dos etapas: la primera compila dlib (con `cmake` y `g++`); la final solo copia el resultado, sin compiladores. `HEALTHCHECK` contra `/health` |
| [`entrypoint.sh`](entrypoint.sh) | Arranca como root solo para dar permisos sobre `data/` y después ejecuta la aplicación como `appuser`, sin privilegios |
| [`docker-compose.yml`](docker-compose.yml) | Puerto 5001, la carpeta `data/` montada y los umbrales |
| [`requirements.txt`](requirements.txt) | Flask, OpenCV, face-recognition (dlib) y NumPy |
| `data/usuarios/` | Las plantillas registradas, un fichero `.npy` por usuario. Excluida de Git |

| Petición | Qué hace |
| --- | --- |
| `POST /api/registrar` | `{"nombre": "...", "image": "<foto en base64>"}`: guarda el embedding si hay exactamente una cara |
| `POST /api/verificar` | `{"nombre": "..." o vacío, "image": "..."}`: compara en 1:1 o en 1:N y devuelve `reconocido`, `usuario`, `distancia`, `ear` y `ojo_cerrado` |
| `GET /api/usuarios` | Lista de usuarios registrados |
| `DELETE /api/usuarios/<nombre>` | Borra un usuario |
| `GET /health` | `{"status":"ok"}`, para el `HEALTHCHECK` |

| Variable de entorno | Valor | Significado |
| --- | --- | --- |
| `UMBRAL_DISTANCIA` | `0.50` | Distancia máxima para considerar que es la misma persona |
| `EAR_UMBRAL` | `0.21` | Por debajo, el ojo se considera cerrado |
| `PARPADEOS_REQUERIDOS` | `2` | Parpadeos necesarios para conceder el acceso |

## Puesta en marcha

Necesitas Docker (ver [Trabajar con Docker](../../docs/docker.md)) y una cámara web.

1. Levanta la práctica. La primera vez compila dlib y tarda varios minutos:
   ```bash
   cd practicas/p2-biometria
   docker compose up -d --build
   ```
2. Comprueba que está sana: `docker compose ps` debe mostrar `Up ... (healthy)` en `biometria_container`.
3. Abre **http://localhost:5001** y permite el acceso a la cámara. El cuadro de estado pasa a `Cámara lista.` y debajo verás la configuración activa: `EAR < 0.21 (ojo cerrado) · distancia ≤ 0.5 (mismo rostro) · parpadeos requeridos: 2`.

Usa `localhost`: el navegador solo permite la cámara en páginas `https` o en `localhost`. Si abres la aplicación desde otro equipo con la IP del tuyo, la cámara no funcionará.

Al terminar: `docker compose down`. Las plantillas se quedan en `data/usuarios/`.

## Paso 1: registro

1. Escribe un nombre (por ejemplo `ana`), mira a la cámara con buena luz y pulsa **1. Registrar Rostro**.
2. Mensaje: `Rostro de "ana" registrado con éxito.` y `Usuarios registrados: ana`.
3. Prueba a registrar sin nadie delante, o con dos personas: `Se detectaron 0 rostros. Debe haber exactamente 1.` Con más de una cara no sabría cuál guardar.

Mira qué se ha guardado. Es un fichero de 1152 bytes en `data/usuarios/ana.npy`:

```bash
docker exec biometria_container python -c "import numpy as np; v = np.load('/app/data/usuarios/ana.npy'); print(v.shape, v.dtype); print(v[:6].round(3))"
```

```
(128,) float64
[-0.091  0.131  0.013 -0.058  0.016  0.   ]
```

128 números de 8 bytes (más 128 bytes de cabecera): **no se guarda la foto**. Aun así, es un dato biométrico, es decir, un dato personal especialmente protegido. Sirve para reconocerte en cualquier otra foto, y no puedes cambiar de cara como cambias una contraseña.

**El nombre se limpia antes de usarlo.** `ruta_usuario()` pasa el nombre a minúsculas y quita todo lo que no sea letra ASCII, número, `-` o `_`. Si alguien envía `../../etc/passwd` como nombre, queda `etcpasswd` y el fichero se crea dentro de `data/usuarios/`. Sin esa limpieza, el nombre podría escribir ficheros fuera de la carpeta (*path traversal*).

## Paso 2: verificación 1:1 con parpadeo

1. En **Verificar contra**, elige tu usuario.
2. Pulsa **2. Iniciar / Detener Verificación** y mira a la cámara sin parpadear. El estado será, por ejemplo, `Rostro OK: ana (Dist: 0.35) | Parpadea (0/2)`.
3. Parpadea dos veces despacio: `¡ACCESO CONCEDIDO! Usuario: ana (Dist: 0.36 | Parpadeos: 2/2)`.

Observa la distancia mientras te mueves, giras la cara o cambias la luz. Cambia en cada fotograma: por eso la biometría compara con un umbral y no busca una coincidencia exacta.

**Por qué el parpadeo se cuenta así.** El navegador envía 5 fotogramas por segundo. Un fotograma con `ojo_cerrado: true` marca el ojo como cerrado; el siguiente con el ojo abierto suma un parpadeo. Un parpadeo dura entre 100 y 400 ms, así que a 5 fotogramas por segundo a veces no se captura. Si no cuenta, parpadea más despacio.

## Paso 3: identificación 1:N

1. Registra a otra persona (por ejemplo `luis`). Si estás solo, usa la foto de un compañero en el móvil: para registrar no hace falta parpadear.
2. Deja **Verificar contra** en `-- Identificación 1:N (comparar con todos) --` e inicia la verificación: el sistema dice **quién** eres sin que lo indiques.
3. Ahora elige `luis` en el desplegable con tu cara delante: `Rostro no reconocido (Dist: 0.82)`. Estás registrado, pero no como `luis`.

Las mismas pruebas desde la terminal, con fotos en ficheros (`foto-ana.jpg` y `foto-luis.jpg` son fotos tuyas o de tu compañero):

```bash
printf '{"nombre":"","image":"%s"}' "$(base64 -w0 foto-ana.jpg)" > peticion.json
curl -s -H 'Content-Type: application/json' -d @peticion.json http://localhost:5001/api/verificar
```

| Petición | Respuesta |
| --- | --- |
| 1:N, otra foto de ana | `{"distancia":0.35,"ear":0.37,"ojo_cerrado":false,"reconocido":true,"status":"ok","usuario":"ana"}` |
| 1:1 contra `luis`, foto de ana | `{"distancia":0.82,"ear":0.0,"ojo_cerrado":true,"reconocido":false,"status":"ok","usuario":null}` |
| 1:N, la misma foto con la que se registró luis | `{"distancia":0.0,"ear":0.26,"ojo_cerrado":false,"reconocido":true,"status":"ok","usuario":"luis"}` |

En la segunda fila, `ear` vale 0 y `ojo_cerrado` es `true` porque, si la cara no se reconoce, el servidor no llega a calcular el EAR. El navegador solo cuenta parpadeos de caras reconocidas, así que no le afecta.

## Paso 4: ataque con foto y con vídeo

1. Hazte una foto con el móvil.
2. Inicia la verificación y pon la pantalla del móvil delante de la cámara.
3. El estado muestra `Rostro OK: ana (Dist: ...) | Parpadea (0/2)`: la cara se reconoce, pero el contador se queda en 0. El acceso no se concede.
4. Ahora grábate un vídeo corto parpadeando y repítelo con el vídeo. El contador sube y se concede el acceso.

La prueba de vida por parpadeo detiene la foto fija, pero no el vídeo. Los sistemas reales usan retos aleatorios ("gira la cabeza a la izquierda"), sensores de profundidad o de infrarrojos (como Face ID) o el análisis de la textura de la piel para distinguir una pantalla de una cara.

## Paso 5: el umbral

1. En `docker-compose.yml`, cambia `UMBRAL_DISTANCIA=0.50` por `UMBRAL_DISTANCIA=0.70` y aplica el cambio:
   ```bash
   docker compose up -d
   docker exec biometria_container env | grep UMBRAL
   ```
   La línea de configuración de la web muestra ya `distancia ≤ 0.7`.
2. Repite el paso 3 con varios compañeros en modo 1:N. Con 0,70, alguno que se te parezca puede entrar como tú: **falso aceptado**.
3. Prueba `UMBRAL_DISTANCIA=0.30`. Tú mismo empezarás a fallar con otra luz o de perfil: **falso rechazado**.
4. Prueba `EAR_UMBRAL=0.30`. Con un valor tan cercano al ojo abierto, cualquier entrecerrar de ojos cuenta como parpadeo, y la prueba de vida se vuelve más fácil de engañar.
5. Deja los valores originales y vuelve a aplicar con `docker compose up -d`.

| Umbral de distancia | Efecto |
| --- | --- |
| Alto (0,70) | Más cómodo: casi nunca te rechaza. Más falsos aceptados |
| 0,50 | El de esta práctica: algo más estricto que el 0,6 por defecto de la librería |
| Bajo (0,30) | Más estricto: casi nunca acepta a otro. Más falsos rechazados |

Un banco elige un umbral bajo y obliga a repetir; un desbloqueo de móvil, uno algo más alto y un PIN de respaldo.

## Paso 6: la decisión la toma el navegador

El servidor nunca dice "acceso concedido": solo devuelve la distancia y el EAR de cada fotograma (paso 3). Quien cuenta los parpadeos y muestra `¡ACCESO CONCEDIDO!` es el JavaScript de la página, que se ejecuta en el equipo del usuario y que el usuario controla.

1. Inicia la verificación con la foto del móvil delante (paso 4): `Parpadea (0/2)`.
2. Abre las herramientas de desarrollador (`F12`) → **Consola** y escribe:
   ```js
   parpadeos = PARPADEOS_REQUERIDOS
   ```
3. En el siguiente fotograma aparece `¡ACCESO CONCEDIDO!` con la foto, sin parpadear.

Has hecho lo mismo que cualquier atacante con un cliente propio: el servidor solo valida la cara, y la prueba de vida queda en manos del cliente. Para que sirva, el servidor debe llevar la cuenta de los parpadeos de cada intento (una sesión con un identificador), decidir él si se cumple y entregar algo que el cliente no pueda fabricar: una sesión autenticada o un token firmado.

## Cuestiones de la práctica explicadas

**¿Por qué no se comparan las fotos directamente?** Porque dos fotos de la misma persona son muy distintas píxel a píxel: otra luz, otro ángulo, otra expresión. El embedding resume los rasgos que distinguen a una persona de otra y descarta lo demás. Dos fotos tuyas dan vectores cercanos aunque las imágenes no se parezcan.

**¿Por qué 0,50 y no 0?** Porque nunca obtendrás distancia 0 con una foto nueva (paso 3: 0,35 con otra foto de la misma persona). El umbral marca dónde se pasa de "la misma persona con otra luz" a "otra persona". 0,6 es el valor por defecto de la librería y 0,5 es algo más estricto.

**¿Qué son el FAR, el FRR y el EER?** La tasa de falsos aceptados, la de falsos rechazados y el punto (*Equal Error Rate*) en el que las dos coinciden. Se mide con muchas pruebas y sirve para comparar sistemas biométricos: cuanto más bajo el EER, mejor separa el sistema a unas personas de otras. Cada aplicación elige después su umbral según lo que le cueste más: dejar entrar a otro o rechazar al usuario.

**¿Por qué la identificación 1:N es más difícil que la verificación 1:1?** Porque compara con todos: con N usuarios hay N oportunidades de que alguien quede por debajo del umbral por parecido. Con 2 usuarios no se nota; con miles, los falsos aceptados se multiplican. Por eso los sistemas de identificación necesitan umbrales más bajos y una revisión humana.

**¿Qué detiene la prueba de vida por parpadeo y qué no?** Detiene una foto fija, porque su EAR no cambia. No detiene un vídeo, una animación hecha a partir de una foto ni a quien manipule el cliente (pasos 4 y 6). Es una prueba de vida básica.

**¿Por qué no basta con que la prueba de vida esté en el navegador?** Porque el navegador es del usuario: puede cambiar el JavaScript, las variables o fabricar sus propias peticiones (paso 6). Todo control de seguridad tiene que comprobarse en el servidor. Lo que haga el cliente solo sirve para que la interfaz sea cómoda.

**¿Qué tiene de especial guardar datos biométricos?** El RGPD los considera una categoría especial de datos personales (artículo 9): solo se pueden tratar con consentimiento explícito o en supuestos concretos, y exigen medidas de protección reforzadas. Además, una cara no se puede revocar: si se filtra una plantilla, no se puede emitir otra como se cambia una contraseña. Por eso las plantillas de esta práctica se quedan en tu equipo y nunca se suben a Git.

**¿Por qué el contenedor arranca como root si la aplicación usa `appuser`?** Para poder dar permisos sobre la carpeta `data/`, que viene de tu equipo y puede pertenecer a cualquier usuario. `entrypoint.sh` hace el `chown` y después ejecuta la aplicación con `setpriv` como `appuser`. Así, el proceso que atiende las peticiones no tiene privilegios: si alguien lo comprometiera, no sería root.

**¿Por qué la imagen tiene dos etapas?** Para compilar dlib hacen falta `cmake` y `g++`, pero para ejecutarla no. La primera etapa compila y la segunda solo copia el resultado. La imagen final ocupa menos y no lleva compiladores, que serían útiles a un atacante dentro del contenedor.

**¿Por qué la aplicación limita el tamaño de las peticiones a 8 MB?** Un fotograma de cámara ocupa unos cientos de kilobytes. Sin límite, una petición enorme podría agotar la memoria o la CPU del contenedor (denegación de servicio).

## Problemas frecuentes

| Síntoma | Causa | Solución |
| --- | --- | --- |
| `Error accediendo a la cámara: NotAllowedError` | Has denegado el permiso de la cámara | Permítela en el icono de la barra de direcciones y recarga |
| `Error accediendo a la cámara: NotReadableError` | Otra aplicación (videollamada) usa la cámara | Cierra esa aplicación y recarga |
| El estado se queda en `Cargando cámara...` y los botones no hacen nada | Has abierto la web con una IP en lugar de `localhost`: fuera de `localhost` y `https` el navegador no ofrece la cámara y el script se detiene | Usa http://localhost:5001 |
| `Se detectaron 0 rostros` al registrar | Poca luz, cara de perfil o demasiado lejos | Mira de frente, con luz delante (no detrás) |
| `Rostro no reconocido` siendo tú | Luz muy distinta de la del registro, o umbral demasiado bajo | Vuelve a registrarte con la luz actual; revisa `UMBRAL_DISTANCIA` |
| El contador de parpadeos no sube | Parpadeas demasiado rápido para 5 fotogramas por segundo, o llevas gafas con reflejos | Parpadea más despacio; prueba sin gafas |
| La verificación va lenta | El servidor calcula embeddings con la CPU | Normal en equipos modestos; cierra otras aplicaciones |
| `rm data/usuarios/*.npy` da `Permission denied` | Los ficheros pertenecen al usuario del contenedor | Bórralos desde la web (**Eliminar seleccionado**) o con `docker exec biometria_container rm /app/data/usuarios/ana.npy` |
| La construcción falla con `Killed` | Compilar dlib necesita 2-3 GB de RAM | Ver [Trabajar con Docker](../../docs/docker.md#problemas-frecuentes) |
