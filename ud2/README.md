# UD2 · Redes en Containerlab

Prácticas del módulo de **Bastionado de Redes y Sistemas** sobre [Containerlab](https://containerlab.dev). Cada práctica incluye el escenario listo para desplegar (`.clab.yml`) y un README con los conceptos, los pasos y la explicación de cada cuestión.

## Prácticas

| Práctica | Qué se trabaja | Mikrotik | Para la Fase 2 del proyecto |
| --- | --- | --- | --- |
| [1 · Subnetting](practicas/p1-subnetting/README.md) | CIDR, máscaras, puertas de enlace, rutas, ARP, VLSM | No | Plan de direccionamiento |
| [2 · Firewall](practicas/p2-firewall/README.md) | iptables en hosts y routers, política DROP, estado, DMZ, firewall de RouterOS, logs, persistencia, nftables | Sí | Firewall perimetral e interno |
| [3 · VLANs](practicas/p3-vlans/README.md) | 802.1Q, puertos de acceso y troncales, router-on-a-stick, DMZ, MAC flooding, filtrado entre VLAN | Sí | Segmentación y DMZ |
| [4 · IPsec](practicas/p4-ipsec/README.md) | strongSwan, IKEv2, modo transporte y túnel, sitio a sitio, ESP en Wireshark | No | Túnel entre sedes |
| [5.1 · Túneles](practicas/p5.1-tuneles/README.md) | PPP sobre L2TP entre sedes, pool, perfiles, ruta de vuelta, L2TP/IPsec | Sí | Túnel entre sedes |
| [5.2 · WireGuard](practicas/p5.2-wireguard/README.md) | VPN de acceso remoto, claves, peers, NAT, túnel completo y parcial | Sí | Alternativa a IPsec |

Orden recomendado: 1 → 2 → 3 → 4 → 5.1 → 5.2.

## Documentación en el navegador

Cada práctica tiene un **esquema interactivo** del escenario que muestra, paso a paso, lo que tenéis que configurar. Se ve en la web de la documentación:

```bash
cd ud2            # esta carpeta
docker compose up
# -> http://localhost:8000
```

La web se genera con MkDocs a partir de estos mismos README y se actualiza sola al editar cualquier fichero. Para pararla: `Ctrl+C` (o `docker compose down`).

## Documentación común

- **[Trabajar con Containerlab](docs/containerlab.md)**: instalación, imágenes, despliegue, acceso a los equipos, capturas, Mikrotik y problemas frecuentes. **Empezad por aquí.**
- **[Diseña tu propio escenario](docs/disena-tu-escenario.md)**: cómo construir la simulación de la Fase 2 con las mismas piezas que las prácticas.

## Inicio rápido

```bash
# 1. Docker + Containerlab (una vez)
curl -sL https://containerlab.dev/setup | sudo -E bash -s "all"
newgrp docker

# 2. El repositorio
git clone https://github.com/jfdezgmez/escenarios-brs.git
cd escenarios-brs/ud2
./preparar-equipo.sh     # solo con Docker rootless (equipos del instituto); después, cerrad sesión

# 3. Imagen de Mikrotik (una vez; solo prácticas 2, 3, 5.1 y 5.2). Ver docs/containerlab.md
./images/routeros/build-routeros.sh ~/Descargas/chr-7.XX.vmdk.zip

# 4. Una práctica (la imagen Linux se descarga sola la primera vez)
cd practicas/p1-subnetting
sudo containerlab deploy  -t p1-subnetting.clab.yml
sudo containerlab destroy -t p1-subnetting.clab.yml --cleanup
```

En los equipos del instituto, `containerlab` **sin `sudo`**: ver [Docker rootless](docs/containerlab.md#docker-rootless-equipos-del-instituto).

Recomendado: Visual Studio Code con la extensión **Containerlab** (`srl-labs.vscode-containerlab`).

## Estructura

```
ud2/
├── README.md                    este fichero
├── mkdocs.yml                   web de la documentación (MkDocs)
├── docker-compose.yml           la levanta: docker compose up -> http://localhost:8000
├── preparar-equipo.sh           prepara la sesión para Docker rootless (equipos del instituto)
├── docs/
│   ├── containerlab.md          uso de Containerlab
│   ├── disena-tu-escenario.md   simulación propia para el proyecto
│   └── esquema/                 componente de los esquemas interactivos y su formato
├── images/
│   ├── build.sh                 construye en local la imagen Linux (opcional)
│   ├── debian/                  Dockerfile y utilidades lab-* de los nodos Linux
│   └── routeros/                construye bastionado/routeros (Mikrotik CHR)
├── practicas/
│   ├── p1-subnetting/ ... p5.2-wireguard/
│   │   ├── README.md            la práctica
│   │   ├── *.clab.yml           el escenario
│   │   ├── esquema.json         el esquema interactivo de la web
│   │   └── configs/, persist/, swanctl/, wireguard/
└── tests/                       pruebas automáticas (las ejecuta GitHub Actions)
```

## Requisitos en una línea

Linux (o Windows con WSL2), 4 GB de RAM libres y, para los Mikrotik, virtualización activada (`/dev/kvm`). Detalles en [docs/containerlab.md](docs/containerlab.md).
