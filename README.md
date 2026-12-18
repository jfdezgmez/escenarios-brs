# Escenarios de prácticas · Bastionado de Redes y Sistemas (BRS)

Prácticas del módulo, organizadas por unidad didáctica. Cada unidad tiene su carpeta, su índice y una web de documentación que se levanta con Docker.

| UD | Prácticas | Qué se trabaja | Carpeta | Web |
| --- | --- | --- | --- | --- |
| 2 | Redes en Containerlab | Subnetting y VLSM, firewall (iptables, nftables, RouterOS), VLANs y DMZ, IPsec, túneles L2TP y WireGuard, y el diseño de un escenario propio para el proyecto | [`ud2`](ud2/README.md) | http://localhost:8000 |
| 3 | Criptografía, certificados y autenticación (Containerlab) | Cifrado y firma con OpenSSL, firma de documentos, CA propia y HTTPS, certificados de cliente, Kerberos, RADIUS, TACACS+ y seguridad wifi (802.1X/EAP y WPA2-PSK, opcional) | [`ud3`](ud3/README.md) | http://localhost:8003 |

## Requisitos

- **Docker** con Docker Compose, para todas las unidades.
- **UD2**: además, Containerlab y, para los Mikrotik, virtualización activada. Ver [Trabajar con Containerlab](ud2/docs/containerlab.md).
- **UD3**: Containerlab, como la UD2 (sin Mikrotik), y un navegador. Ver [Trabajar en el laboratorio](ud3/docs/laboratorio.md).

## Inicio rápido

```bash
git clone https://github.com/jfdezgmez/escenarios-brs.git
cd escenarios-brs
```

Todo lo demás se lanza desde la carpeta de cada unidad o práctica:

| Para | Carpeta | Comando |
| --- | --- | --- |
| Ver la documentación de la UD2 | `ud2/` | `docker compose up` → http://localhost:8000 |
| Ver la documentación de la UD3 | `ud3/` | `docker compose up` → http://localhost:8003 |
| Preparar Containerlab con Docker rootless (equipos del instituto; una vez, sirve para la UD2 y la UD3) | `ud2/` | `./preparar-equipo.sh` y cerrar sesión |
| Desplegar una práctica de la UD2 | `ud2/practicas/p1-subnetting/` | `sudo containerlab deploy -t p1-subnetting.clab.yml` |
| Desplegar una práctica de la UD3 | `ud3/practicas/p1-criptografia-firma/` | `sudo containerlab deploy -t p1-criptografia-firma.clab.yml` |

Cada práctica tiene su README con los conceptos, los pasos, la explicación de cada cuestión y los problemas frecuentes. La web de cada unidad muestra esos mismos README.

## Estructura

```
.
├── README.md            este fichero
├── ud2/                 UD2 · Redes en Containerlab
│   ├── README.md        índice de las prácticas (y portada de su web)
│   ├── mkdocs.yml, docker-compose.yml   web de la documentación
│   ├── docs/            uso de Containerlab y diseño de un escenario propio
│   ├── images/          imágenes de los nodos (Linux y Mikrotik)
│   ├── practicas/       una carpeta por práctica: README, escenario y esquema
│   └── tests/           pruebas automáticas
└── ud3/                 UD3 · Criptografía, certificados y autenticación
    ├── README.md        índice de las prácticas (y portada de su web)
    ├── mkdocs.yml, docker-compose.yml   web de la documentación
    ├── docs/            uso del laboratorio en esta unidad
    ├── images/          imagen de los nodos (parte de la de la UD2)
    ├── practicas/       una carpeta por práctica: README, escenario, esquema y trabajo/
    └── tests/           pruebas automáticas
```

## Puertos

| Puerto | Qué |
| --- | --- |
| 8000 | Web de la documentación de la UD2 |
| 8003 | Web de la documentación de la UD3 |
| 8443 | UD3 · Práctica 2: HTTPS de `www` y de la intranet (`https://www.bastionado.localhost:8443`, `https://intranet.bastionado.localhost:8443`, solo en 127.0.0.1) |
| 3128 | UD3 · Práctica 4: proxy Squid (proxy HTTP `127.0.0.1:3128` en el navegador) |

Todo se puede tener arrancado a la vez.
