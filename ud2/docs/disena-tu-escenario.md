# Diseña tu propio escenario

Cómo construir en Containerlab la simulación de vuestra propia red, como la que pide la Fase 2 del proyecto, partiendo de vuestro plan de direccionamiento y de las piezas que ya habéis usado en las prácticas.

Antes de empezar conviene haber hecho las prácticas: cada pieza de este documento sale de una de ellas, y en su README está explicada en detalle.

## 1. De qué se compone una simulación

Una simulación no tiene que reproducir toda la empresa equipo a equipo. Tiene que tener **cada tipo de zona** y **cada elemento de seguridad**, con uno o dos equipos por zona para poder probar:

- Las redes del plan VLSM, con sus puertas de enlace.
- Las VLAN de cada sede, y los switches con puertos de acceso y troncales.
- La DMZ con al menos un servidor expuesto.
- El firewall (o los firewalls) entre zonas, con su política.
- La conexión entre sedes por un túnel IPsec.
- Una "Internet" que una las sedes y dé salida al exterior.

Un escenario con 10-15 nodos suele bastar. Más equipos solo añaden tiempo de arranque y cosas que configurar sin aportar pruebas nuevas.

## 2. Las piezas disponibles

Todas las piezas son nodos de la imagen `ghcr.io/jfdezgmez/bastionado-debian` (salvo los Mikrotik). Lo que hace cada nodo lo deciden sus comandos `exec`.

| Pieza | Cómo se declara | Práctica donde se usa |
| --- | --- | --- |
| Host | `ip addr add ... dev eth0` + `ip route add default via ...` | Todas |
| Switch sin VLANs | `lab-switch e0 e1 e2` | 1, 2 |
| Switch con VLANs | `lab-switch trunk:e0:10,20 access:e1:10 access:e2:20` | 3 |
| Router / firewall Linux | `lab-router` + IPs en cada interfaz + reglas iptables o nftables | 1, 2 |
| Router Linux con VLANs (router-on-a-stick) | `ip link add link eth0 name eth0.10 type vlan id 10` por cada VLAN | Equivale a MT-LAN de la 3 |
| Router / firewall Mikrotik | `kind: mikrotik_ros` + `startup-config` | 2, 3, 5.1, 5.2 |
| Pasarela IPsec | Router Linux + `lab-ipsec start` + carpeta `swanctl/` montada | 4 |
| Servidor web | `lab-www "texto"` (puertos 80 y 443) | 2, 4, 5.2 |
| Internet | Nodo aparte con `lab-internet <ip/prefijo>` | 2, 3, 5.1, 5.2 |
| Persistencia | `binds:` de una carpeta del proyecto a `/etc/iptables`, `/etc/swanctl/conf.d`... | 2, 4, 5.2 |

### Notas sobre cada pieza

**Switches.** Cada puerto del switch es una interfaz `eN`. Solo se añaden al switch los puertos que aparecen en la lista de `lab-switch`; si añadís un cable a un puerto nuevo, añadid también el puerto a la lista. En los switches con VLANs, las listas de VLAN llevan comas, así que el `exec` tiene que escribirse en forma de lista con guiones (no entre corchetes), como en `p3-vlans.clab.yml`.

**Routers Linux con VLANs.** El router se conecta a un puerto troncal del switch y crea una subinterfaz por VLAN, cada una con la IP de puerta de enlace de esa VLAN:

```yaml
      exec:
        - lab-router
        - ip link add link eth0 name eth0.10 type vlan id 10
        - ip link set eth0.10 up
        - ip addr add <puerta de enlace VLAN 10>/<prefijo> dev eth0.10
```

En las reglas de firewall, las interfaces de cada VLAN son `eth0.10`, `eth0.20`... Así podéis filtrar el tráfico entre VLAN igual que entre redes físicas.

**Mikrotik.** Las interfaces de datos empiezan en `ether2` (ether1 es de gestión). En el `startup-config` poned solo lo básico (nombre, IPs, rutas) y la regla de gestión como **primera** regla de `input`:

```
/ip firewall filter add chain=input in-interface=ether1 action=accept comment="GESTION Containerlab - no borrar"
```

Publicad su WebFig y su SSH en vuestro equipo con `ports:`, como en las prácticas. Así llegáis a ellos aunque no se pueda llegar a la red de gestión (con Docker rootless, como en los equipos del instituto). Cada Mikrotik con sus propios puertos:

```yaml
    r1:
      kind: mikrotik_ros
      image: bastionado/routeros:7
      mgmt-ipv4: 172.20.30.201
      ports:                    # WebFig en http://localhost:8201, SSH con ssh -p 2201 admin@localhost
        - 127.0.0.1:8201:80
        - 127.0.0.1:2201:22
      startup-config: configs/r1.rsc
```

Cada Mikrotik necesita `/dev/kvm` y unos 256 MB de RAM, y tarda en arrancar. Usadlos donde aporten algo (por ejemplo, una sede con un router comercial) y Linux en el resto.

**Internet.** El nodo `internet` no usa el grupo `lab`: necesita su interfaz de gestión (`eth0`) para salir de verdad a Internet. Une todos sus puertos de datos (`eth1`, `eth2`...) en una misma red. Las interfaces WAN de las sedes se conectan a él y tienen IPs de esa red, que hace de "Internet pública" del laboratorio.

**Persistencia.** Lo que se configura a mano se pierde al destruir. Para no perder el trabajo:

| Qué | Carpeta del proyecto | Montada en | Cómo se guarda |
| --- | --- | --- | --- |
| Reglas iptables | `persist/<nodo>/` | `/etc/iptables` | `iptables-save > /etc/iptables/rules.v4` (se restaura sola al arrancar) |
| Reglas nftables | `persist/<nodo>/` | `/etc/iptables` | `nft list ruleset > /etc/iptables/nftables.nft` (se restaura sola al arrancar) |
| strongSwan | `swanctl/<nodo>/` | `/etc/swanctl/conf.d` | Los ficheros `.conf` que escribáis |
| Mikrotik | `configs/<nodo>.rsc` | `startup-config` | `ssh -p <puerto SSH> admin@localhost /export > configs/<nodo>.rsc` (quitad las líneas de ether1 que añade Containerlab si dan error) |

Así, toda la configuración queda en ficheros del proyecto: es lo que entregaréis.

## 3. Método paso a paso

### Paso 1: el plan en papel

Antes de escribir YAML, tened cerrados:

1. **Plan VLSM**: cada red con su dirección, máscara, rango útil y puerta de enlace (práctica 1).
2. **VLAN**: número y nombre de cada VLAN, y qué red le corresponde (práctica 3).
3. **Diagrama de zonas**: qué zonas hay (usuarios, servidores, DMZ, gestión, invitados...), qué equipo las separa y qué tráfico debe pasar entre ellas.
4. **Matriz de flujos**: origen, destino, servicio y decisión (permitir o denegar). Es la base de las reglas del firewall y de las pruebas.

### Paso 2: elegir qué equipos simular

Por cada zona, un host (dos si queréis probar algo entre equipos de la misma zona). Por cada servicio que aparezca en la matriz de flujos, un servidor que lo ofrezca (con `lab-www` tenéis web; SSH ya está en todos los nodos). Un firewall o router por cada punto de separación del diagrama. Un nodo `internet`.

### Paso 3: dibujar la topología con nombres de puerto

Sobre el diagrama, numerad los puertos: `eth0`, `eth1`... en routers y hosts; `e0`, `e1`... en switches; `ether2`, `ether3`... en Mikrotik. Esa numeración es la que vais a escribir en `links:`. Anotad también qué puertos de switch son troncales y cuáles de acceso, y de qué VLAN.

### Paso 4: escribir el `.clab.yml`

Empezad copiando la cabecera de cualquier práctica y cambiad:

- `name:` por el de vuestro proyecto.
- `mgmt.network` y `mgmt.ipv4-subnet` por unos que no usen las prácticas (por ejemplo `clab-proyecto` y `172.20.30.0/24`).

Después, nodo a nodo, con las piezas de la sección 2, y los cables en `links:`.

Si preferís hacerlo en gráfico: en VS Code, el **TopoViewer** de la extensión de Containerlab permite crear una topología nueva, añadir nodos y dibujar los cables. Genera el `.clab.yml`, al que después añadís a mano los `exec`, `binds` y `startup-config`. También es útil al revés: abrid vuestro fichero en el TopoViewer para comprobar que los cables están donde creéis.

### Paso 5: desplegar por capas

No lo configuréis todo de golpe. Id comprobando en este orden y no paséis a la siguiente capa hasta que la anterior funcione:

1. **Capa 2.** Despliegue sin errores. En cada switch, `bridge vlan show` muestra las VLAN esperadas. Los equipos de una misma VLAN se ven (`ping` en la misma red).
2. **Capa 3.** Cada host llega a su puerta de enlace. Las redes de una misma sede se alcanzan entre sí (todavía sin firewall). Las sedes llegan a Internet (con NAT) y se ven entre ellas por sus IPs públicas; sus LAN, todavía no.
3. **Túnel.** IPsec establecido (`swanctl --list-sas` o `/ip ipsec active-peers print`) y tráfico entre las LAN de las sedes por el túnel.
4. **Firewall.** Política por defecto restrictiva y reglas según la matriz de flujos. Guardadlas en `persist/`.
5. **Destruir y desplegar otra vez.** Todo debe volver a funcionar solo. Si algo falla, es que alguna configuración no está en los ficheros del proyecto.

Para que IPsec y el firewall convivan, recordad abrir UDP 500/4500 y ESP hacia el otro extremo, y excluir el tráfico del túnel del NAT (ampliación de la práctica 4).

### Paso 6: pruebas y evidencias

Convertid la matriz de flujos en una tabla de pruebas. Cada flujo permitido y cada flujo denegado importante es una fila:

| N.º | Origen | Destino | Servicio | Comando | Resultado esperado | Resultado obtenido | Evidencia |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Host de la VLAN de usuarios | Servidor web de la DMZ | HTTPS | `curl -k https://<IP>` | Permitido | | Captura de pantalla |
| 2 | Host de la VLAN de invitados | Red de servidores | Cualquiera | `ping`, `nmap -Pn <IP>` | Denegado | | Contadores de la regla (`iptables -L -v`) |
| 3 | Host de la sede B | Servidor de la sede A | HTTP | `curl http://<IP>` | Permitido, cifrado | | Captura en el enlace WAN (solo ESP) + captura en la LAN |

Evidencias útiles:

- **Diagrama**: `sudo containerlab graph -t <fichero>` o una captura del TopoViewer.
- **Contadores de reglas**: `iptables -L -v -n`, `nft list ruleset`, `/ip firewall filter print stats`.
- **Logs**: reglas con `LOG` o `log` antes del `DROP` (práctica 2).
- **Capturas**: `tcpdump -w` y Wireshark, sobre todo del túnel (práctica 4).
- **Estado del túnel**: `swanctl --list-sas`.

## 4. Esqueleto de ejemplo

Un ejemplo genérico de dos sedes, para ver cómo encajan las piezas. **Las direcciones son de ejemplo**: sustituidlas por las de vuestro plan VLSM. Las reglas de firewall y la configuración de IPsec no están incluidas: son vuestro trabajo.

```
          VLAN 10 ─ pc-a1                                           pc-b1
          VLAN 20 ─ srv-a1            "Internet" 203.0.113.0/24       │
 sw-a ─trunk─ fw-a (eth0.10, eth0.20) ─eth1─── internet ───eth0── fw-b ─eth1── sw-b
                  └─eth2─ sw-dmz-a ─ web-a
```

```yaml
name: proyecto
prefix: ""

mgmt:
  network: clab-proyecto
  ipv4-subnet: 172.20.30.0/24

topology:
  groups:
    lab:
      kind: linux
      image: ghcr.io/jfdezgmez/bastionado-debian:latest
      network-mode: none

  nodes:
    # ----- Sede A -----
    sw-a:
      group: lab
      exec:
        - lab-switch trunk:e0:10,20 access:e1:10 access:e2:20
    sw-dmz-a: {group: lab, exec: [lab-switch e0 e1]}

    fw-a:                      # router-on-a-stick + firewall + pasarela IPsec
      group: lab
      binds:
        - persist/fw-a:/etc/iptables
        - swanctl/fw-a:/etc/swanctl/conf.d
      exec:
        - lab-router
        - ip link add link eth0 name eth0.10 type vlan id 10
        - ip link add link eth0 name eth0.20 type vlan id 20
        - ip link set eth0.10 up
        - ip link set eth0.20 up
        - ip addr add 10.0.10.1/24 dev eth0.10     # EJEMPLO: puerta de enlace VLAN 10
        - ip addr add 10.0.20.1/24 dev eth0.20     # EJEMPLO: puerta de enlace VLAN 20
        - ip addr add 203.0.113.10/24 dev eth1     # EJEMPLO: IP "pública" de la sede A
        - ip addr add 10.0.99.1/24 dev eth2        # EJEMPLO: DMZ
        - ip route add default via 203.0.113.1
        - iptables -t nat -A POSTROUTING -o eth1 -j MASQUERADE   # salida a Internet
        - lab-ipsec start

    pc-a1:
      group: lab
      exec: [ip addr add 10.0.10.10/24 dev eth0, ip route add default via 10.0.10.1]
    srv-a1:
      group: lab
      exec: [ip addr add 10.0.20.10/24 dev eth0, ip route add default via 10.0.20.1, lab-www "Servidor sede A"]
    web-a:
      group: lab
      exec: [ip addr add 10.0.99.10/24 dev eth0, ip route add default via 10.0.99.1, lab-www "DMZ sede A"]

    # ----- Sede B -----
    sw-b: {group: lab, exec: [lab-switch e0 e1]}
    fw-b:
      group: lab
      binds:
        - persist/fw-b:/etc/iptables
        - swanctl/fw-b:/etc/swanctl/conf.d
      exec:
        - lab-router
        - ip addr add 203.0.113.20/24 dev eth0     # EJEMPLO: IP "pública" de la sede B
        - ip addr add 10.1.10.1/24 dev eth1        # EJEMPLO: LAN de la sede B
        - ip route add default via 203.0.113.1
        - iptables -t nat -A POSTROUTING -o eth0 -j MASQUERADE   # salida a Internet
        - lab-ipsec start
    pc-b1:
      group: lab
      exec: [ip addr add 10.1.10.10/24 dev eth0, ip route add default via 10.1.10.1]

    # ----- Internet -----
    internet:
      kind: linux
      image: ghcr.io/jfdezgmez/bastionado-debian:latest
      exec: [lab-internet 203.0.113.1/24]

  links:
    - endpoints: ["sw-a:e0", "fw-a:eth0"]          # troncal VLAN 10 y 20
    - endpoints: ["sw-a:e1", "pc-a1:eth0"]         # acceso VLAN 10
    - endpoints: ["sw-a:e2", "srv-a1:eth0"]        # acceso VLAN 20
    - endpoints: ["fw-a:eth2", "sw-dmz-a:e0"]
    - endpoints: ["sw-dmz-a:e1", "web-a:eth0"]
    - endpoints: ["fw-a:eth1", "internet:eth1"]
    - endpoints: ["fw-b:eth0", "internet:eth2"]
    - endpoints: ["fw-b:eth1", "sw-b:e0"]
    - endpoints: ["sw-b:e1", "pc-b1:eth0"]
```

Antes del primer despliegue, cread las carpetas que se montan (`mkdir -p persist/fw-a persist/fw-b swanctl/fw-a swanctl/fw-b`). `lab-ipsec start` arranca strongSwan aunque la carpeta esté vacía; cuando escribáis la configuración, cargadla con `lab-ipsec reload`. Cuando guardéis vuestras reglas con `iptables-save`, el NAT ya irá en `rules.v4`: quitad entonces la línea `iptables -t nat ...` del `exec` para que no se duplique.

Con este esqueleto desplegado, dentro de cada sede todo se comunica con todo, y las dos sedes salen a Internet y se ven por sus IPs públicas. Lo que **no** funciona todavía es el tráfico entre las LAN de las dos sedes: son redes privadas y no se enrutan por Internet. Ese tráfico solo pasará cuando montéis el túnel IPsec (y, como hay NAT en los dos firewalls, cuando lo excluyáis del NAT, como en la ampliación de la práctica 4). Ese es el punto de partida del paso 5. A partir de ahí, vuestro trabajo es aplicar el plan de direccionamiento, añadir las zonas que falten y configurar el firewall y el túnel.

## 5. Qué entregar

Una carpeta (o un repositorio propio en GitHub) con esta estructura:

```
proyecto/
├── proyecto.clab.yml        topología
├── configs/                 startup-config de los Mikrotik (si los hay)
├── persist/<nodo>/          reglas iptables / nftables guardadas
├── swanctl/<nodo>/          configuración de strongSwan
└── pruebas.md               tabla de pruebas con resultados y evidencias
```

Con esa carpeta, cualquiera puede ejecutar `sudo containerlab deploy -t proyecto.clab.yml` y reproducir vuestra simulación tal como la entregasteis.

## 6. Errores típicos al diseñar

| Error | Consecuencia | Cómo evitarlo |
| --- | --- | --- |
| Mismo `name` o `mgmt` que una práctica | No se puede desplegar a la vez, o choca con restos de la práctica | Nombre y subred de gestión propios |
| Dos nodos con el mismo nombre que los de una práctica desplegada | `container name ... already in use` | Destruid la práctica antes, o usad nombres propios |
| Cable a un puerto de switch que no está en `lab-switch` | El equipo no tiene conectividad | Añadid el puerto a la lista |
| VLAN que está en el puerto de acceso pero no en el troncal | Los equipos de esa VLAN no llegan a su puerta de enlace | Revisad `bridge vlan show` en cada switch del camino |
| Rutas solo de ida | Los `ping` no vuelven | Cada router necesita ruta hacia las redes de detrás del otro, o una ruta por defecto que lleve hasta ellas |
| Política DROP aplicada antes de tener conectividad | No se sabe si falla el firewall o el enrutamiento | Desplegad por capas (paso 5) |
| Reglas configuradas a mano y no guardadas | Se pierden al destruir | `iptables-save > /etc/iptables/rules.v4` en cada cambio que funcione |
| Usar ether1 de un Mikrotik en un cable | Error al desplegar | Los cables de Mikrotik empiezan en `ether2` |
