# Trabajar con Containerlab

Todo lo necesario para instalar el entorno, desplegar las prácticas, entrar en los equipos, capturar tráfico y modificar los escenarios.

[Containerlab](https://containerlab.dev) crea redes de laboratorio a partir de un fichero de texto (`.clab.yml`) que describe los equipos y los cables entre ellos. Cada equipo es un contenedor (o una máquina virtual empaquetada en un contenedor, como los Mikrotik). El escenario se despliega con un comando, se destruye con otro, y como es texto se puede modificar, comparar y guardar en Git.

## 1. Requisitos del equipo

- **Linux**: Debian 12/13 o Ubuntu 22.04/24.04. En **Windows**, WSL2 con Ubuntu (ver [Containerlab en Windows](https://containerlab.dev/windows/)). En **macOS** con procesador Apple no funcionan los Mikrotik: usad una máquina virtual Linux x86 o un equipo del aula.
- **RAM**: 4 GB libres como mínimo (cada Mikrotik usa unos 256 MB, cada nodo Linux muy poco).
- **Virtualización** para los Mikrotik: debe existir `/dev/kvm` (`ls -l /dev/kvm`). Si trabajáis dentro de una máquina virtual (VirtualBox, VMware, Proxmox), activad la *virtualización anidada* (*Nested VT-x/AMD-V*).
- Las prácticas 1 (Subnetting) y 4 (IPsec) no usan Mikrotik y funcionan sin KVM.

## 2. Instalación (una sola vez)

### 2.1 Docker y Containerlab

```bash
curl -sL https://containerlab.dev/setup | sudo -E bash -s "all"
newgrp docker          # o cerrad sesión y volved a entrar
containerlab version   # comprobación
```

El script instala Docker (si no está) y Containerlab, y añade vuestro usuario al grupo `docker`.

#### Docker rootless (equipos del instituto)

En los equipos del instituto Docker funciona en modo *rootless*: cada usuario tiene su propio Docker, sin privilegios de root, y su socket no está en `/var/run/docker.sock` sino en `/run/user/<uid>/docker.sock` (`id -u` muestra vuestro uid). El comando `docker` lo encuentra solo, pero Containerlab no, y falla con `Cannot connect to the Docker daemon at unix:///var/run/docker.sock`. Hay que indicárselo con la variable `DOCKER_HOST`.

Una sola vez por usuario, con el repositorio ya clonado (apartado 2.2):

```bash
cd escenarios-brs/ud2
./preparar-equipo.sh
```

El script calcula la ruta con vuestro uid y la deja configurada en `~/.profile` (para las terminales y para VS Code). Al terminar, **cerrad la sesión y volved a entrar**. En un equipo con Docker normal no cambia nada: se puede ejecutar igualmente.

Diferencias que vais a notar en esos equipos:

- **Sin `sudo`.** Los comandos de este documento y de las prácticas aparecen como `sudo containerlab ...`. En el instituto no tenéis `sudo` ni os hace falta: escribid `containerlab ...` (Containerlab funciona sin `sudo` para los usuarios del grupo `clab_admins`). Además, `sudo` borra `DOCKER_HOST` y vuelve el error del socket; si en vuestro equipo necesitáis `sudo`, usad `sudo -E`, que la conserva.
- **El `ping` a Internet no vuelve** desde el laboratorio, aunque la navegación sí funcione: Docker rootless saca el tráfico con un mecanismo que no admite ICMP salvo que el administrador del equipo lo permita (`sysctl net.ipv4.ping_group_range`). Para comprobar la salida a Internet usad `curl -sI http://example.com`.
- **Capturas en un Mikrotik**: sin `sudo` no se puede usar `ip netns exec`; ved el apartado 4.

### 2.2 El repositorio

```bash
git clone https://github.com/jfdezgmez/escenarios-brs.git
cd escenarios-brs/ud2
```

Para recibir cambios más adelante: `git pull` desde la carpeta. Si habéis modificado ficheros del repositorio, guardad antes vuestros cambios en otra rama (`git switch -c mis-cambios` y `git commit -am "..."`).

### 2.3 Imagen Linux de las prácticas

No hay que hacer nada: la primera vez que despleguéis una práctica, Containerlab descarga la imagen `ghcr.io/jfdezgmez/bastionado-debian:latest`, una Debian 13 con todo lo que usan las prácticas: iptables, nftables, tcpdump, nmap, strongSwan, WireGuard, dsniff, nginx, ssh...

Todos los equipos Linux del laboratorio (hosts, routers, firewalls y switches) usan esta misma imagen. La contraseña de root es `abc123.`.

- Para descargarla antes (por ejemplo, en casa antes de ir al aula): `docker pull ghcr.io/jfdezgmez/bastionado-debian:latest`.
- Para actualizarla cuando cambie: el mismo `docker pull`.
- Para construirla vosotros (sin Internet, o si la habéis modificado): `./images/build.sh`.

### 2.4 Imagen de Mikrotik (prácticas 2, 3, 5.1 y 5.2)

La licencia de Mikrotik no permite distribuir la imagen ya hecha, así que cada uno la construye:

1. En [mikrotik.com/download](https://mikrotik.com/download), sección **Cloud Hosted Router**, descargad la **VMDK image** de la versión 7 *stable*.
2. Construid la imagen con el fichero descargado:
   ```bash
   ./images/routeros/build-routeros.sh ~/Descargas/chr-7.XX.vmdk.zip
   ```
   El script descarga [vrnetlab](https://github.com/srl-labs/vrnetlab) (las herramientas que empaquetan la VM en un contenedor) y genera la imagen `bastionado/routeros:7`.

Comprobación: `docker images | grep bastionado` debe mostrar la imagen de Mikrotik (y la Linux, si ya habéis desplegado alguna práctica).

La versión gratuita de CHR limita cada interfaz a 1 Mbit/s. Para estas prácticas es más que suficiente.

### 2.5 Visual Studio Code (recomendado)

Instalad [VS Code](https://code.visualstudio.com/) y la extensión **Containerlab** (`srl-labs.vscode-containerlab`). Abrid la carpeta del repositorio (*File → Open Folder*). La extensión añade un panel lateral con:

- Los ficheros `.clab.yml` del repositorio. Clic derecho → **Deploy**, **Destroy**, **Redeploy**.
- Los laboratorios en marcha, con sus equipos e interfaces. Clic derecho sobre un equipo → **Attach shell** (terminal dentro del equipo) o **SSH**. Sobre una interfaz → **Capture** (Wireshark).
- **TopoViewer**: la topología en gráfico. Sirve para ver el escenario de un vistazo y también para editarlo arrastrando equipos y cables (ver [Diseña tu escenario](disena-tu-escenario.md)).

En WSL2, instalad VS Code en Windows y abrid la carpeta con la extensión *WSL*; la extensión de Containerlab se instala en el lado de WSL.

### 2.6 Wireshark

- Linux: `sudo apt install wireshark` (aceptad que usuarios no root puedan capturar).
- Con la extensión de VS Code no es imprescindible: puede abrir la captura en un Wireshark que se ejecuta en un contenedor y se ve dentro de una pestaña de VS Code. La configuración de la extensión permite elegir entre ese modo y el Wireshark instalado en el equipo (vía Edgeshark).

## 3. Uso de un laboratorio

```bash
cd practicas/p2-firewall
sudo containerlab deploy  -t p2-firewall.clab.yml            # arrancar
sudo containerlab inspect -t p2-firewall.clab.yml            # equipos, estado e IPs de gestión
sudo containerlab graph   -t p2-firewall.clab.yml            # topología en el navegador (http://localhost:50080)
sudo containerlab destroy -t p2-firewall.clab.yml --cleanup  # parar y borrar
```

`sudo containerlab inspect -a` muestra todo lo que haya desplegado, sea del laboratorio que sea. `sudo containerlab destroy -a --cleanup` lo destruye todo.

En los equipos del instituto, los mismos comandos **sin `sudo`** (ver [Docker rootless](#docker-rootless-equipos-del-instituto)).

### Entrar en los equipos

| Equipo | Cómo | Credenciales |
| --- | --- | --- |
| Linux (hosts, routers, switches) | `docker exec -it adm1 bash` | Ya entra como root |
| Mikrotik, CLI | `ssh -p <puerto SSH> admin@localhost` (por ejemplo, `ssh -p 2203 admin@localhost` para RDE) | admin / admin |
| Mikrotik, WebFig | `http://localhost:<puerto WebFig>` (por ejemplo, `http://localhost:8203`) | admin / admin |
| Mikrotik, consola serie (si SSH aún no responde) | `docker exec -it rde telnet 127.0.0.1 5000` | admin / admin |

Los puertos de cada Mikrotik están al principio de su `.clab.yml` y en el README de la práctica. Siguen una regla: WebFig en el 8000 y SSH en el 2000 más el último número de la IP de gestión (RDE, `172.20.22.203`: 8203 y 2203).

Para lanzar un solo comando sin entrar: `docker exec adm1 ping -c2 192.168.110.201`.

### Reglas que conviene conocer

- Los contenedores se llaman como los equipos de la topología (`adm1`, `rl`, `rde`...). Por eso **solo puede haber un laboratorio desplegado a la vez**: destruid el anterior antes de desplegar otro.
- Un Mikrotik tarda **1-2 minutos** en arrancar. Mientras tanto no responde a SSH ni a WebFig. `docker logs -f rde` muestra el arranque.
- Los nodos Linux de las prácticas no tienen red de gestión: sus interfaces se llaman `eth0`, `eth1`..., igual que en GNS3, y **solo** tienen la conectividad que configuréis vosotros.
- Lo que se configura a mano **se pierde al destruir el laboratorio**. Se conserva:
  - Práctica 2: las reglas guardadas con `iptables-save > /etc/iptables/rules.v4` (carpeta `persist/`).
  - Práctica 4: los ficheros de strongSwan (carpeta `swanctl/`).
  - Práctica 5.2: las claves y la configuración de WireGuard (carpeta `wireguard/`).
  - Mikrotik: exportad vuestra configuración antes de destruir con `ssh -p 2203 admin@localhost /export > rde-mio.rsc` (con el puerto SSH de cada uno).
- Si aun así lo perdéis todo, cada práctica termina con el apartado **Configurar la práctica de una vez (último recurso)**: un script `configurar-todo.sh` que aplica de una vez los comandos de sus pasos, todos o hasta el paso que le indiquéis.

### Los Mikrotik en Containerlab

| | GNS3 | Containerlab |
| --- | --- | --- |
| Acceso web | Nodo "Config" + `http://192.168.122.x` | `http://localhost:<puerto>` |
| Usuario | admin / abc123. | **admin / admin** |
| Interfaz de gestión | Variable según escenario | **ether1**, reservada: no la uséis en la práctica |
| Interfaces de datos | ether1, ether3, ether5... | Empiezan en **ether2** (cada README indica el reparto) |

Cada Mikrotik tiene una IP en la red de gestión de Containerlab (ether1), pero no se entra por ella: con Docker rootless esa red no es accesible desde vuestro equipo. Por eso cada `.clab.yml` publica el WebFig (puerto 80) y el SSH (puerto 22) de cada Mikrotik en `127.0.0.1` de vuestro equipo, con `ports:` (ver el apartado 5). Solo se publican en `127.0.0.1`: nadie más en la red del aula llega a ellos.

Cada Mikrotik arranca con su configuración inicial (`configs/*.rsc`): las IPs, rutas y NAT del escenario. Incluye una regla con el comentario `GESTION Containerlab - no borrar` que acepta el tráfico de gestión por ether1. Mantenedla la **primera** de la cadena `input`: si añadís un `drop` por encima, perderéis WebFig y SSH.

## 4. Capturar tráfico

| Dónde | Cómo |
| --- | --- |
| VS Code | Panel de Containerlab → equipo → interfaz → clic derecho → **Capture** |
| Terminal, en un equipo Linux | `docker exec rl tcpdump -nni eth2` |
| Terminal, abriendo Wireshark | `docker exec rl tcpdump -U -nni eth2 -w - \| wireshark -k -i -` |
| En un Mikrotik | `sudo ip netns exec ra203 tcpdump -nni eth2` (la `ethN` del contenedor es la `ether(N+1)` de RouterOS), o capturad en el equipo Linux del otro extremo del cable |
| En un Mikrotik, sin `sudo` | `docker run --rm -it --network container:ra203 --entrypoint tcpdump ghcr.io/jfdezgmez/bastionado-debian:latest -nni eth2`: un contenedor que comparte la red del Mikrotik. Se para con Ctrl+C y se borra solo |
| Todo lo que pasa por un switch | `docker exec sw-adm tcpdump -nni br0` |

Si queréis guardar la captura para la memoria: `docker exec rl tcpdump -nni eth2 -w /tmp/c.pcap` y después `docker cp rl:/tmp/c.pcap .`.

En los puertos troncales (VLANs), no uséis filtros de captura como `icmp`: no coinciden con tramas etiquetadas. Capturad sin filtro y filtrad en Wireshark (`icmp`, `vlan.id == 10`).

## 5. Leer y modificar un `.clab.yml`

```yaml
name: p2-firewall            # nombre del laboratorio
prefix: ""                   # los contenedores se llaman igual que los nodos (sin prefijo)

mgmt:                        # red de gestión (solo la usan los Mikrotik)
  network: clab-p2
  ipv4-subnet: 172.20.22.0/24

topology:
  groups:
    lab:                     # plantilla común de los nodos Linux
      kind: linux
      image: ghcr.io/jfdezgmez/bastionado-debian:latest
      network-mode: none     # sin red de gestión: solo las interfaces de la topología

  nodes:
    sw-adm: {group: lab, exec: [lab-switch e0 e1 e2]}   # un switch
    adm1:                                               # un host
      group: lab
      exec:                                             # comandos que se ejecutan al arrancar
        - ip addr add 192.168.110.111/24 dev eth0
        - ip route add default via 192.168.110.201
    rde:                                                # un Mikrotik
      kind: mikrotik_ros
      image: bastionado/routeros:7
      mgmt-ipv4: 172.20.22.203
      ports:                                            # WebFig y SSH en vuestro equipo
        - 127.0.0.1:8203:80                             #   http://localhost:8203
        - 127.0.0.1:2203:22                             #   ssh -p 2203 admin@localhost
      startup-config: configs/rde.rsc

  links:                                                # los cables
    - endpoints: ["adm1:eth0", "sw-adm:e0"]
```

Para añadir un equipo, añadid el nodo, su cable hasta un puerto libre del switch, y ese puerto a la lista del `lab-switch`:

```yaml
  nodes:
    sw-adm: {group: lab, exec: [lab-switch e0 e1 e2 e3]}   # puerto e3 nuevo
    adm3:
      group: lab
      exec:
        - ip addr add 192.168.110.113/24 dev eth0
        - ip route add default via 192.168.110.201
  links:
    - endpoints: ["adm3:eth0", "sw-adm:e3"]
```

Tras cambiar el fichero: `destroy` y `deploy` (o **Redeploy** en VS Code).

### Utilidades de la imagen Linux

| Comando | Para qué |
| --- | --- |
| `lab-switch e0 e1 e2` | Convierte el nodo en un switch sin VLANs |
| `lab-switch trunk:e0:10,20 access:e1:10 access:e2:20` | Switch con VLANs: puertos troncales y de acceso |
| `lab-router` | Activa el reenvío IP: el nodo pasa a ser un router |
| `lab-internet 192.168.200.1/24` | Nodo "Internet": une sus puertos, toma esa IP y da salida real a Internet con NAT |
| `lab-www ["texto"]` | Servidor web de pruebas en los puertos 80 y 443 |
| `lab-ipsec start\|reload\|status\|stop\|log` | Control de strongSwan (no hay systemd en los contenedores) |

Dentro de un switch: `bridge link show` (puertos), `bridge vlan show` (VLANs de cada puerto) y `bridge fdb show br br0` (tabla MAC).

## 6. Equivalencias con GNS3

| En GNS3 | En Containerlab |
| --- | --- |
| Contenedor Docker Debian | Nodo `kind: linux` con la imagen `ghcr.io/jfdezgmez/bastionado-debian` |
| VPCS | El mismo nodo Linux |
| Ethernet switch | Nodo Linux con `lab-switch` |
| Router Mikrotik (QEMU) | Nodo `kind: mikrotik_ros`: la misma VM CHR, empaquetada en un contenedor |
| Nube NAT / Internet | Nodo `internet` con `lab-internet` |
| Nube "Config" (virbr0) | Red de gestión de Containerlab (ether1 de cada Mikrotik) |
| Start/Stop capture | Captura desde VS Code o con `tcpdump` |
| Proyecto `.gns3` | Fichero `.clab.yml` |

## 7. Problemas frecuentes

| Síntoma | Causa y solución |
| --- | --- |
| `permission denied ... docker.sock` | Vuestro usuario no está en el grupo `docker`: `newgrp docker` o cerrad sesión |
| `Cannot connect to the Docker daemon at unix:///var/run/docker.sock` | Docker rootless y Containerlab sin `DOCKER_HOST`: `./preparar-equipo.sh` y cerrad sesión ([Docker rootless](#docker-rootless-equipos-del-instituto)). Si ya lo habéis hecho, no uséis `sudo` |
| `User '...' has insufficient permissions` | No estáis en el grupo `clab_admins`, o os han añadido después de iniciar sesión: cerrad sesión y volved a entrar |
| `ping 8.8.8.8` no vuelve desde el laboratorio, pero `curl` sí funciona | Docker rootless sin ICMP hacia Internet: comprobad la salida con `curl -sI http://example.com` |
| `Cpu virtualization support is required` / no existe `/dev/kvm` | Activad la virtualización en la BIOS, o la virtualización anidada en la VM |
| `container name "adm1" is already in use` | Hay otro laboratorio desplegado: `sudo containerlab destroy -a --cleanup` |
| `pull access denied for bastionado/routeros` | Falta construir la imagen de Mikrotik: `build-routeros.sh` (apartado 2.4) |
| Error al descargar `ghcr.io/jfdezgmez/bastionado-debian` | Sin Internet o detrás de un proxy: construidla en local con `./images/build.sh` |
| El WebFig no abre | El Mikrotik aún arranca (`docker logs -f rde`), habéis puesto un `drop` en `input` por encima de la regla de gestión, o usáis la IP de gestión en vez de `http://localhost:<puerto>` |
| `lab-switch ... Operation not supported` | El núcleo no admite VLANs en bridges (raro en Debian/Ubuntu; ocurre en algunos núcleos a medida y en WSL antiguos: `wsl --update`) |
| Un `ping` no vuelve | Revisad la ruta de **ida y de vuelta**: el destino también tiene que saber volver |
| `ping` intermitente entre redes | Un router está enviando ICMP redirects: añadid `lab-router` a su `exec` |
| Cambios del `.clab.yml` que no se aplican | Hay que destruir y volver a desplegar |

## 8. Documentación oficial

- [Inicio rápido](https://containerlab.dev/quickstart/)
- [Formato del fichero de topología](https://containerlab.dev/manual/topo-def-file/)
- [Nodos Mikrotik RouterOS](https://containerlab.dev/manual/kinds/vr-ros/)
- [Extensión de VS Code](https://containerlab.dev/manual/vsc-extension/)
- [Capturas de tráfico](https://containerlab.dev/manual/wireshark/)
