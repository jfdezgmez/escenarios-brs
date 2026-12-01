# Trabajar con Docker

Todo lo necesario para levantar las prácticas de la UD4, ver qué ocurre dentro de ellas y resolver los problemas habituales.

Cada práctica es una aplicación web (Python y Flask) empaquetada en un contenedor. El `Dockerfile` describe cómo se construye la imagen y el `docker-compose.yml` cómo se arranca: puerto, variables de entorno y carpetas compartidas con vuestro equipo. No hace falta instalar Python ni ninguna librería: todo vive dentro del contenedor.

## 1. Requisitos e instalación

- **Linux**: Docker Engine con el complemento Compose. En Debian y Ubuntu:
  ```bash
  curl -fsSL https://get.docker.com | sudo sh
  sudo usermod -aG docker $USER
  newgrp docker          # o cerrad sesión y volved a entrar
  ```
- **Windows y macOS**: [Docker Desktop](https://www.docker.com/products/docker-desktop/). En Windows, con el motor WSL2.
- Si ya habéis instalado Containerlab para la UD2, Docker ya está instalado.

Comprobación:

```bash
docker compose version     # Docker Compose version v2.x o posterior
docker run --rm hello-world
```

Usad siempre `docker compose` (con espacio). El antiguo `docker-compose` (con guion) es la versión 1, ya sin soporte.

## 2. Levantar y parar una práctica

Todo se hace desde la carpeta de la práctica, donde está su `docker-compose.yml`:

| Para | Comando |
| --- | --- |
| Construir la imagen y arrancar en segundo plano | `docker compose up -d --build` |
| Ver si está en marcha y sana | `docker compose ps` |
| Ver los mensajes de la aplicación | `docker compose logs -f` (`Ctrl+C` para salir) |
| Parar y borrar el contenedor | `docker compose down` |
| Aplicar un cambio en `docker-compose.yml` | `docker compose up -d` (recrea el contenedor) |
| Aplicar un cambio en el código | `docker compose up -d --build` (reconstruye la imagen) |

`--build` solo tarda la primera vez o cuando cambia algo: Docker reutiliza las capas de la imagen que no han cambiado. La imagen de la práctica 2 compila la librería dlib y la primera construcción tarda varios minutos.

| Práctica | Contenedor | Dirección |
| --- | --- | --- |
| 1 · TOTP | `totp_lab_container` | http://localhost:5000 |
| 2 · Biometría | `biometria_container` | http://localhost:5001 |
| Web de la documentación | — | http://localhost:8004 (`docker compose up` en `ud4/`) |

## 3. Estado de salud

Los dos `Dockerfile` tienen un `HEALTHCHECK`: cada 30 segundos Docker pide `/health` a la aplicación. El estado aparece en `docker compose ps`:

```
NAME                 IMAGE              COMMAND           SERVICE    CREATED          STATUS                    PORTS
totp_lab_container   p1-totp-totp-lab   "python app.py"   totp-lab   2 minutes ago   Up 2 minutes (healthy)   0.0.0.0:5000->5000/tcp, [::]:5000->5000/tcp
```

- `(health: starting)`: acaba de arrancar; esperad unos segundos.
- `(healthy)`: responde.
- `(unhealthy)`: el proceso sigue vivo pero no responde. Mirad `docker compose logs`.

También podéis preguntar vosotros: `curl http://localhost:5000/health` devuelve `{"status":"ok"}`.

## 4. Entrar en el contenedor

```bash
docker exec -it totp_lab_container bash
```

Dentro estáis como el usuario sin privilegios `appuser`, no como root: si alguien comprometiera la aplicación, tampoco tendría root en el contenedor. Para salir, `exit`.

Para un solo comando no hace falta entrar: `docker exec totp_lab_container python cli.py` (con `-it` si el programa os pide datos).

## 5. Variables de entorno

Los umbrales y parámetros de cada práctica están en la sección `environment` de su `docker-compose.yml`. Para probar otro valor:

1. Editad el valor en `docker-compose.yml`.
2. `docker compose up -d`: Docker recrea el contenedor con el valor nuevo.
3. Comprobad que se ha aplicado: `docker exec <contenedor> env | grep <VARIABLE>`.

Cada README de práctica tiene la tabla de sus variables.

## 6. Datos que se guardan en vuestro equipo

La práctica 2 monta la carpeta `data/` de la práctica en `/app/data` del contenedor (sección `volumes`). Las plantillas biométricas que registréis quedan en `practicas/p2-biometria/data/usuarios/` y sobreviven a un `docker compose down`.

Son datos biométricos, es decir, datos personales especialmente protegidos: no los compartáis. El `.gitignore` impide que lleguen a Git y el `.dockerignore`, que acaben dentro de la imagen.

La práctica 1 no guarda nada en disco: la semilla de cada navegador viaja en una cookie (la práctica explica qué implica).

## 7. Limpieza

```bash
docker compose down            # en la carpeta de cada práctica
docker image ls                # imágenes y su tamaño
docker image prune             # borra las imágenes sin etiqueta que dejan las reconstrucciones
```

## Problemas frecuentes

| Síntoma | Causa | Solución |
| --- | --- | --- |
| `permission denied while trying to connect to the Docker daemon socket` | Vuestro usuario no está en el grupo `docker` | `sudo usermod -aG docker $USER` y cerrad sesión, o usad `sudo docker ...` |
| `Bind for 0.0.0.0:5000 failed: port is already allocated` | Otro programa usa ese puerto (en macOS, a menudo AirPlay en el 5000) | Paradlo, o cambiad el puerto de vuestro lado en `ports`: `"5005:5000"` y abrid http://localhost:5005 |
| `docker: 'compose' is not a docker command` | Docker sin el complemento Compose | Instaladlo (`sudo apt install docker-compose-plugin`) o usad Docker Desktop |
| La página no carga justo después de arrancar | La aplicación aún arranca | `docker compose ps` hasta ver `(healthy)` |
| Los cambios en el código no se ven | El contenedor usa la imagen anterior | `docker compose up -d --build` |
| Los cambios en `docker-compose.yml` no se ven | El contenedor no se ha recreado | `docker compose up -d` (no basta con `restart`) |
| La construcción de la práctica 2 falla con `Killed` o se queda sin memoria | Compilar dlib necesita 2-3 GB de RAM | Cerrad otras aplicaciones; en Docker Desktop, subid la memoria en *Settings → Resources* |
