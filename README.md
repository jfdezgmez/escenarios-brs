# Escenarios de Prácticas — Bastionado de Redes y Sistemas (BRS)

Repositorio con **escenarios de laboratorio** del módulo, pensados para practicarse de forma autocontenida:

- **Escenarios dockerizados** de autenticación (UD4) y control de acceso: cada uno es un contenedor independiente con interfaz web, sin más dependencia que Docker.
- **Prácticas de redes en Containerlab** (UD2): escenarios de red completos (routers, switches, firewalls, VPN) que se despliegan con un comando a partir de un fichero de texto.

Incluye estos escenarios:

| UD | Escenario | Qué practica | Carpeta |
|---|---|---|---|
| 2 | 🌐 **Redes en Containerlab** | Subnetting y VLSM, firewall (iptables, nftables, RouterOS), VLANs y DMZ, IPsec, túneles L2TP y WireGuard; diseño de un escenario propio para el proyecto | [`ud2`](ud2) |
| 4 | 🧑‍💻 **Biometría + Liveness** | Reconocimiento facial por embeddings, prueba de vida (parpadeo), verificación 1:1 e identificación 1:N | [`ud4/biometria`](ud4/biometria) |
| 4 | 🔐 **TOTP (RFC 6238)** | Algoritmo de doble factor basado en tiempo (HOTP → TOTP), enrolamiento con QR, tolerancia de ventana, bloqueo anti-fuerza-bruta | [`ud4/totp-rfc6238`](ud4/totp-rfc6238) |

---

## 📋 Tabla de Contenidos

- [1. Requisitos Generales](#1-requisitos-generales)
- [2. Arranque Rápido](#2-arranque-rápido)
- [3. Estructura del Repositorio](#3-estructura-del-repositorio)
- [4. Qué tiene cada escenario](#4-qué-tiene-cada-escenario)
- [5. Buenas prácticas aplicadas en los escenarios dockerizados](#5-buenas-prácticas-aplicadas-en-los-escenarios-dockerizados)
- [6. Limitaciones y alcance](#6-limitaciones-y-alcance)

---

## 1. Requisitos Generales

- **Docker** y **Docker Compose** (todo lo demás —Python, Flask, OpenCV, etc.— vive dentro del contenedor).
- Para las prácticas de redes, además, **Containerlab** y (para los Mikrotik) virtualización activada: detalles en [`ud2/docs/containerlab.md`](ud2/docs/containerlab.md).
- Un navegador con acceso a cámara web (solo para el escenario de biometría) y/o una app de autenticación MFA como Aegis, Google Authenticator o FreeOTP (solo para el escenario TOTP).

No hace falta instalar nada más en el host: no se necesita Python, pip ni ninguna librería del sistema fuera del contenedor.

## 2. Arranque Rápido

Cada escenario se levanta de forma independiente desde su propia carpeta:

```bash
# Biometría + Liveness
cd ud4/biometria
docker compose up --build
# -> http://localhost:5000

# TOTP (RFC 6238)
cd ud4/totp-rfc6238
docker compose up --build
# -> http://localhost:5000
```

Las prácticas de redes tienen su propio arranque rápido y su documentación en [`ud2/README.md`](ud2/README.md):

```bash
cd ud2/practicas/p1-subnetting
sudo containerlab deploy -t p1-subnetting.clab.yml
```

La documentación de las prácticas de redes, con un esquema interactivo de cada escenario, también se ve en el navegador:

```bash
cd ud2
docker compose up
# -> http://localhost:8000
```

> ⚠️ **Los dos escenarios dockerizados usan el puerto 5000 por defecto.** Si quieres tenerlos arrancados a la vez, cambia el mapeo de puertos de uno de los dos en su `docker-compose.yml` (por ejemplo, `"5001:5000"`) antes de levantarlo.

Cada carpeta tiene su propio README con el fundamento teórico, la explicación fichero por fichero, las variables de entorno disponibles y los casos de prueba sugeridos — consúltalo antes de empezar la práctica correspondiente.

## 3. Estructura del Repositorio

```text
.
├── README.md                      --> este fichero
├── ud2/                           --> UD2: redes en Containerlab
│   ├── README.md                  --> índice de prácticas e inicio rápido
│   ├── mkdocs.yml                 --> web de la documentación (MkDocs)
│   ├── docker-compose.yml         --> la levanta en http://localhost:8000
│   ├── docs/                      --> uso de Containerlab, diseño de escenarios propios y esquemas
│   ├── images/                    --> imágenes de los nodos (Linux y Mikrotik)
│   ├── practicas/                 --> una carpeta por práctica (README, escenario y esquema)
│   └── tests/                     --> pruebas automáticas
└── ud4/                           --> UD4: autenticación
    ├── README.md
    ├── biometria/                 --> escenario de biometría facial + liveness
    │   ├── README.md
    │   ├── Dockerfile
    │   ├── docker-compose.yml
    │   ├── app.py
    │   └── templates/
    └── totp-rfc6238/              --> escenario de TOTP (RFC 6238)
        ├── README.md
        ├── Dockerfile
        ├── docker-compose.yml
        ├── app.py
        ├── cli.py
        └── templates/
```

## 4. Qué tiene cada escenario

### [Redes en Containerlab](ud2)
- Seis prácticas: Subnetting, Firewall, VLANs, IPsec, Túneles (L2TP) y WireGuard, cada una con su escenario (`.clab.yml`) y un README con conceptos, pasos y la explicación de cada cuestión.
- Nodos Linux con una imagen común publicada en GitHub (se descarga sola) y routers Mikrotik CHR.
- Guía para que cada grupo diseñe y entregue la simulación de su proyecto: [`ud2/docs/disena-tu-escenario.md`](ud2/docs/disena-tu-escenario.md).

### [Biometría + Liveness](ud4/biometria)
- Registro e identificación facial mediante embeddings de 128 dimensiones (`face_recognition`/dlib).
- Prueba de vida por parpadeo (Eye Aspect Ratio, EAR), para detectar un ataque con foto estática.
- Soporta **varios usuarios registrados** a la vez: verificación 1:1 contra un usuario concreto, o identificación 1:N contra toda la base.
- Imagen Docker **multi-stage**: la imagen final no incluye los compiladores necesarios para construir `dlib`, solo las librerías de ejecución.

### [TOTP (RFC 6238)](ud4/totp-rfc6238)
- Desglose matemático en tiempo real del algoritmo (HMAC-SHA1, truncado dinámico, contador temporal), verificado contra los vectores de prueba oficiales del RFC 4226.
- Enrolamiento con código QR (`otpauth://`) compatible con cualquier app TOTP estándar.
- Cada sesión de navegador recibe su **propia semilla independiente** (no se comparte entre quienes usan el mismo servidor).
- Bloqueo temporal tras varios intentos fallidos, y botón para reiniciar la práctica sin reiniciar el contenedor.
- Incluye también una versión de consola (`cli.py`) con QR en ASCII.

## 5. Buenas prácticas aplicadas en los escenarios dockerizados

- Contenedores ejecutados con un **usuario sin privilegios** (no root).
- `HEALTHCHECK` en el `Dockerfile` para que Docker pueda detectar si el servicio deja de responder.
- Umbrales y parámetros configurables por **variable de entorno** en lugar de estar fijos en el código.
- `.gitignore` / `.dockerignore` para que ningún dato generado en tiempo de ejecución (plantillas biométricas, cookies de sesión, cachés) acabe en el control de versiones ni en la imagen.
- Validación de errores explícita en las APIs (una entrada mal formada devuelve un error controlado, no un fallo del servidor).

## 6. Limitaciones y alcance

Son laboratorios didácticos: priorizan que el funcionamiento interno del algoritmo se pueda **ver y seguir paso a paso**, no un hardening de nivel producción. Cada README de escenario detalla sus propias limitaciones conocidas y posibles ampliaciones.
