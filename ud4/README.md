# UD4 · Autenticación

Prácticas del módulo de **Bastionado de Redes y Sistemas** sobre autenticación de usuarios. Cada práctica es una aplicación web en un contenedor Docker y un README con los conceptos, los pasos y la explicación de cada cuestión.

## Prácticas

| Práctica | Qué se trabaja | Factor de autenticación | Puerto |
| --- | --- | --- | --- |
| [1 · TOTP (RFC 6238)](practicas/p1-totp/README.md) | Doble factor con códigos temporales: HOTP y TOTP, enrolamiento con QR, cálculo del código paso a paso, ventana de tolerancia, fuerza bruta y bloqueo, dónde se guarda la semilla | Algo que **tienes** (el móvil con la semilla) | 5000 |
| [2 · Biometría facial](practicas/p2-biometria/README.md) | Embeddings faciales, distancia y umbral, verificación 1:1 e identificación 1:N, prueba de vida por parpadeo, ataque con foto, falsos positivos y negativos | Algo que **eres** (tu cara) | 5001 |

Orden recomendado: 1 → 2. Cada práctica usa un puerto distinto, así que podéis tener las dos arrancadas a la vez.

## Documentación en el navegador

```bash
cd ud4            # esta carpeta
docker compose up
# -> http://localhost:8004
```

La web se genera con MkDocs a partir de estos mismos README y se actualiza sola al editar cualquier fichero. Para pararla: `Ctrl+C` (o `docker compose down`). Es independiente de las prácticas: cada práctica se levanta con su propio `docker-compose.yml`.

## Documentación común

- **[Trabajar con Docker](docs/docker.md)**: instalación, cómo levantar y parar una práctica, ver los registros, entrar en el contenedor y problemas frecuentes. **Empezad por aquí.**

## Inicio rápido

```bash
# 1. El repositorio
git clone https://github.com/jfdezgmez/escenarios-brs.git
cd escenarios-brs/ud4

# 2. Una práctica (la primera vez construye la imagen)
cd practicas/p1-totp
docker compose up -d --build
# -> http://localhost:5000

# 3. Al terminar
docker compose down
```

## Estructura

```
ud4/
├── README.md                este fichero
├── mkdocs.yml               web de la documentación (MkDocs)
├── docker-compose.yml       la levanta: docker compose up -> http://localhost:8004
├── docs/
│   └── docker.md            uso de Docker en estas prácticas
├── practicas/
│   ├── p1-totp/
│   │   ├── README.md        la práctica
│   │   ├── docker-compose.yml, Dockerfile, requirements.txt
│   │   ├── app.py, cli.py   la aplicación web y la versión de consola
│   │   └── templates/       la página web
│   └── p2-biometria/
│       ├── README.md
│       ├── docker-compose.yml, Dockerfile, requirements.txt, entrypoint.sh
│       ├── app.py
│       ├── templates/
│       └── data/usuarios/   plantillas biométricas que registréis (no se suben a Git)
└── tests/                   pruebas automáticas (las ejecuta GitHub Actions)
```

## Requisitos en una línea

Docker con Docker Compose, un navegador y, según la práctica, una app de autenticación en el móvil (práctica 1) o una cámara web (práctica 2). Detalles en [docs/docker.md](docs/docker.md).
