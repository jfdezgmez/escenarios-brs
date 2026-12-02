# Práctica 5.2 · VPN WireGuard

En esta práctica montarás una VPN de acceso remoto con WireGuard: un empleado en su casa se conecta a la red de la empresa a través de un servidor Mikrotik.

## Qué vas a aprender

Al terminar sabrás montar un servidor WireGuard en Mikrotik, generar las claves de un cliente Linux, dar de alta el *peer*, conectar con `wg-quick` o a mano, y explicar qué ve alguien que capture el tráfico entre el cliente y el servidor.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Crear la interfaz WireGuard del servidor | Paso 1 |
| Generar claves y dar de alta un peer | Paso 2 |
| Abrir el puerto y hacer NAT | Paso 3 |
| Conectar el cliente (wg-quick y manual) | Paso 4 |
| Comprobar y capturar | Paso 5 |
| Comparar WireGuard con IPsec y L2TP | Ampliación |

**Relación con el proyecto.** La Fase 2 cita WireGuard como alternativa moderna a IPsec, opcional para comparar. También sirve para el caso de un empleado que trabaja desde casa, uno de los riesgos de acceso remoto que podéis haber detectado en la Fase 1.

## Conceptos clave

**WireGuard.** Protocolo de VPN moderno, integrado en el núcleo Linux y en RouterOS 7. Usa un conjunto fijo de algoritmos actuales (Curve25519 para el intercambio de claves, ChaCha20-Poly1305 para cifrar y autenticar, BLAKE2s como hash), así que no hay propuestas que negociar ni combinaciones débiles que elegir por error. Viaja sobre UDP (por defecto, el puerto 51820).

**Claves.** Cada equipo (servidor y cada cliente) tiene un par de claves: la **privada** no sale nunca del equipo; la **pública** se da al otro extremo. Un equipo acepta tráfico de otro solo si conoce su clave pública. No hay usuarios ni contraseñas.

**Peer.** Cada extremo remoto que un equipo conoce: su clave pública, sus direcciones permitidas y, si se sabe, su dirección en Internet (*endpoint*).

**AllowedIPs (en RouterOS, `allowed-address`).** Hace dos cosas a la vez:

- **Al recibir:** solo se acepta del peer tráfico cuyo origen esté en esa lista. Es un filtro antisuplantación.
- **Al enviar:** el tráfico hacia esas direcciones se cifra y se envía a ese peer. Es una tabla de rutas.

A esto se le llama *cryptokey routing*. En el servidor, el peer del cliente tiene `allowed-address=10.10.10.111/32`: solo esa IP. En el cliente, el peer del servidor tiene `AllowedIPs = 0.0.0.0/0`: todo el tráfico va al túnel (**túnel completo**). Con `AllowedIPs = 10.10.10.0/24, 192.168.111.0/24` solo iría por el túnel lo de la empresa (**túnel parcial** o *split tunnel*).

**Endpoint y PersistentKeepalive.** El cliente sabe dónde está el servidor (`Endpoint = 192.168.122.204:51820`). El servidor aprende la dirección del cliente cuando le llega su primer paquete. Si el cliente está detrás de un NAT (aquí, el router de su casa), `PersistentKeepalive = 25` envía un paquete cada 25 segundos para que el NAT no olvide la conexión.

**Silencio por diseño.** WireGuard no responde a paquetes que no estén firmados por una clave conocida. Un escáner de puertos no puede saber que hay un servidor escuchando.

## El escenario

Fichero: `p5.2-wireguard.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud2/</code> y entra en http://localhost:8000).</div>

```
  Domicilio 192.168.110.0/24        "Internet" 192.168.122.0/24          Empresa 192.168.111.0/24
  adm1 .111 -- sw-casa -- gateway (.100) ---- internet (.1) ---- RD-204 (.204) -- sw-empresa -- dir1 .112
                         eth0 .100 / eth1 .100                ether2 .204 / ether3 .204
                         (NAT doméstico)                      (VPN Server)
```

| Equipo | Interfaces | Configuración inicial |
| --- | --- | --- |
| adm1 | eth0 192.168.110.111 | Puerta de enlace gateway .100. Su carpeta `/etc/wireguard` es `wireguard/adm1` de esta práctica |
| gateway | eth0 192.168.110.100, eth1 192.168.122.100 | Router de casa: hace NAT hacia "Internet" |
| internet | 192.168.122.1 | Une gateway y RD-204; salida real a Internet |
| RD-204 | ether2 192.168.122.204 (Internet), ether3 192.168.111.204 (LAN) | Ruta por defecto 192.168.122.1. Sin WireGuard ni NAT |
| dir1 | eth0 192.168.111.112 | Puerta de enlace RD-204; servidor web de prueba |

### Cambios respecto a la versión en GNS3

| GNS3 | Containerlab |
| --- | --- |
| RD-204: ether1 LAN, ether2 hacia virbr0, ether3 NAT | **ether2** Internet (igual que antes), **ether3** LAN, ether1 gestión |
| Las dos nubes virbr0 hacían de Internet | Nodo `internet` con IP 192.168.122.1 |
| WebFig en 192.168.122.204, admin/abc123. | **http://localhost:8204**, **admin/admin** (CLI: `ssh -p 2204 admin@localhost`) |
| `apt install wireguard` en adm1 | Ya instalado; el laboratorio no tiene Internet directo |

Como ether2 sigue siendo la interfaz hacia Internet, los comandos de NAT no cambian.

## Puesta en marcha

1. Despliega: `cd practicas/p5.2-wireguard && sudo containerlab deploy -t p5.2-wireguard.clab.yml`. Espera 1-2 minutos a RD-204.
2. Pruebas antes de la VPN:

| Desde | Comando | Esperado | Por qué |
| --- | --- | --- | --- |
| adm1 | `ping -c1 192.168.122.204` | Responde | La IP pública del servidor es alcanzable desde Internet |
| adm1 | `ping -c1 -W2 192.168.111.112` | Sin respuesta | 192.168.111.0/24 es una red privada de la empresa: no está enrutada en Internet |
| dir1 | `ping -c1 -W2 192.168.110.111` | Sin respuesta | Tampoco al revés: la casa está detrás del NAT de gateway |

Ese es el problema que resuelve la VPN: dar al empleado acceso a una red privada a través de Internet, de forma cifrada y solo si tiene una clave autorizada.

## Paso 1: servidor WireGuard en RD-204

Entra en la CLI (`ssh -p 2204 admin@localhost`, contraseña `admin`) o en WebFig (`http://localhost:8204`, menú *WireGuard*).

```
/interface wireguard add name=wg-empresa listen-port=51820
/interface wireguard print
```

La salida será parecida a:

```
Flags: X - disabled; R - running
 0  R name="wg-empresa" mtu=1420 listen-port=51820 private-key="kLKKXFXi2x..." public-key="0VZoXszcRE..."
```

**Qué ha pasado.** Se crea una interfaz virtual `wg-empresa` que escucha en UDP 51820. RouterOS genera solo el par de claves del servidor. Anota la `public-key`: la necesitará el cliente. La `private-key` no se comparte nunca.

**Por qué MTU 1420.** Cada paquete cifrado lleva cabeceras extra (IP exterior, UDP y WireGuard, unos 60-80 bytes). Con 1420, el paquete completo cabe en los 1500 bytes de Ethernet sin fragmentarse.

Da una dirección al lado del servidor del túnel. Será la red de los clientes VPN:

```
/ip address add address=10.10.10.204/24 interface=wg-empresa
```

## Paso 2: claves del cliente y alta del peer

### 2.1 Generar las claves en adm1

```bash
docker exec -it adm1 bash
cd /etc/wireguard
umask 077
wg genkey | tee privatekey | wg pubkey > publickey
cat publickey
```

- `wg genkey` crea una clave privada aleatoria; `tee` la guarda en `privatekey` y la pasa a `wg pubkey`, que calcula la pública correspondiente y la guarda en `publickey`.
- `umask 077` hace que los ficheros solo los pueda leer root: una clave privada legible por otros usuarios del equipo dejaría de ser privada.
- `/etc/wireguard` de adm1 es la carpeta `wireguard/adm1` de esta práctica: las claves sobreviven a un `destroy`.

No hace falta `apt install wireguard`: las herramientas están instaladas.

### 2.2 Dar de alta el peer en el servidor

En RD-204, con el contenido de `publickey` de adm1:

```
/interface wireguard peers add interface=wg-empresa public-key="PEGA_AQUI_LA_CLAVE_PUBLICA_DE_ADM1" allowed-address=10.10.10.111/32 comment="adm1"
```

**Qué significa.** El servidor aceptará tráfico cifrado con la clave de adm1 solo si su origen es 10.10.10.111, y enviará a adm1 lo que vaya a esa dirección. Se repite para cada cliente, cada uno con su clave y su IP. Retirar el acceso a una persona es tan sencillo como borrar su peer.

## Paso 3: firewall y NAT en el servidor

```
/ip firewall filter add chain=input action=accept protocol=udp dst-port=51820 comment="Allow WireGuard"
/ip firewall nat add chain=srcnat action=masquerade out-interface=ether2 comment="WG NAT"
```

**Regla de entrada.** Permite que los paquetes WireGuard lleguen al propio router (cadena `input`). En este laboratorio RD-204 no tiene ninguna regla de `drop`, así que funcionaría sin ella; en un router real con política restrictiva es imprescindible y debe ir por encima del `drop` final.

**NAT por ether2.** Cuando el cliente navega por Internet a través del túnel (túnel completo), sus paquetes salen de RD-204 con origen 10.10.10.111, una IP privada. El `masquerade` la sustituye por la IP de RD-204 en Internet. También da salida a Internet a la LAN de la empresa, que hasta ahora no la tenía.

No hace falta NAT para que adm1 llegue a dir1: dir1 responde a 10.10.10.111 a través de su puerta de enlace, RD-204, que tiene esa red conectada en `wg-empresa`.

## Paso 4: conexión del cliente

### 4.1 Con wg-quick (recomendado)

Crea `/etc/wireguard/wireguardclient.conf` en adm1 (o `wireguard/adm1/wireguardclient.conf` desde VS Code):

```
[Interface]
PrivateKey = CONTENIDO_DE_privatekey
Address = 10.10.10.111/32

[Peer]
PublicKey = CLAVE_PUBLICA_DE_RD-204
Endpoint = 192.168.122.204:51820
AllowedIPs = 0.0.0.0/0
PersistentKeepalive = 25
```

| Línea | Significado |
| --- | --- |
| `PrivateKey` | La clave privada de adm1 (fichero `privatekey`) |
| `Address` | IP de adm1 dentro del túnel; debe coincidir con el `allowed-address` del servidor |
| `PublicKey` | La clave pública del servidor (`/interface wireguard print`) |
| `Endpoint` | IP y puerto públicos del servidor |
| `AllowedIPs = 0.0.0.0/0` | Túnel completo: todo el tráfico de adm1 va por la VPN |
| `PersistentKeepalive = 25` | Mantiene abierto el NAT del router de casa |

```bash
chmod 600 /etc/wireguard/wireguardclient.conf
wg-quick up wireguardclient       # levantar
wg-quick down wireguardclient     # bajar
```

El nombre del fichero (sin `.conf`) es el nombre de la interfaz.

### 4.2 A mano (para entender qué hace wg-quick)

Hacerlo a mano enseña cómo funciona por dentro. Desde `/etc/wireguard`:

```bash
ip link add wireguardclient type wireguard
wg set wireguardclient private-key ./privatekey peer "CLAVE_PUBLICA_DE_RD-204" allowed-ips 0.0.0.0/0 endpoint 192.168.122.204:51820
ip addr add 10.10.10.111/32 dev wireguardclient
ip link set mtu 1420 up dev wireguardclient
wg set wireguardclient fwmark 51820
ip -4 route add 0.0.0.0/0 dev wireguardclient table 51820
ip -4 rule add not fwmark 51820 table 51820
ip -4 rule add table main suppress_prefixlength 0
```

| Comando | Para qué |
| --- | --- |
| `ip link add ... type wireguard` | Crea la interfaz virtual |
| `wg set ... peer ...` | Le pone la clave privada y el peer del servidor |
| `ip addr add` / `ip link set ... up` | IP del túnel, MTU y activación |
| `fwmark 51820` | Marca los paquetes cifrados que genera WireGuard |
| Ruta por defecto en la **tabla 51820** | Una tabla de rutas aparte en la que todo va al túnel |
| `rule not fwmark 51820 table 51820` | Todo lo que **no** esté marcado usa esa tabla: va al túnel. Los paquetes ya cifrados (marcados) usan la tabla normal y salen por eth0 hacia el servidor. Sin esto, los propios paquetes del túnel intentarían entrar en el túnel: un bucle |
| `rule table main suppress_prefixlength 0` | Consulta la tabla normal pero ignora su ruta por defecto: así se sigue llegando a la red local de casa directamente |

Para deshacerlo: `ip link del wireguardclient` y borra las dos reglas (`ip -4 rule del ...`).

## Paso 5: pruebas y captura

### Estado del túnel

- En adm1: `wg show`. Debe aparecer `latest handshake: X seconds ago` y contadores `transfer` que suben. Sin *handshake*, el túnel no está establecido (ver problemas frecuentes).
- En RD-204: `/interface wireguard peers print detail`. El peer de adm1 muestra `current-endpoint-address` y `last-handshake`.

Fíjate en `current-endpoint-address`: no es 192.168.110.111 sino **192.168.122.100**, la IP del router de casa. El servidor ve al cliente a través del NAT, y WireGuard lo atraviesa sin configuración especial.

### Pruebas

| Desde | Comando | Esperado |
| --- | --- | --- |
| adm1 | `ping -c2 10.10.10.204` | Responde: extremo del servidor en el túnel |
| adm1 | `ping -c2 192.168.111.112` | Responde dir1: la red de la empresa ya es alcanzable |
| adm1 | `curl -s http://192.168.111.112` | Página de prueba de dir1 |
| adm1 | `traceroute -n 192.168.111.112` | Saltos 10.10.10.204 y destino: el router de casa no aparece, va dentro del túnel |
| adm1 | `dig +short google.es` | Una IP: Internet también va por el túnel y sale por el NAT de RD-204 |
| dir1 | `ping -c1 10.10.10.111` | Responde: la empresa llega al cliente mientras esté conectado |

### Captura en el enlace del servidor con Internet

Captura en el nodo `internet`, en el puerto que va a RD-204 (`eth2`):

```bash
docker exec internet tcpdump -nni eth2
# con Wireshark:
docker exec internet tcpdump -U -nni eth2 -w - | wireshark -k -i -
```

Repite el `curl` desde adm1. Solo verás paquetes UDP entre 192.168.122.100 (puerto alto) y 192.168.122.204:51820. Wireshark los decodifica como `WireGuard` con tipos *Handshake Initiation*, *Handshake Response*, *Transport Data* y *Keepalive*. Las IPs 10.10.10.111 y 192.168.111.112, el HTTP y el contenido de la página no aparecen.

Para comparar, captura a la vez en la LAN de la empresa (`docker exec sw-empresa tcpdump -nni e0`): ahí el tráfico ya está descifrado y se lee entero, con origen 10.10.10.111.

Cada 25 segundos verás un *Keepalive* aunque no haya tráfico: es el `PersistentKeepalive`.

## Cuestiones de la práctica explicadas

**¿Cómo se autentica un cliente WireGuard?** Por su clave. El servidor solo acepta paquetes firmados con una clave pública que tiene dada de alta como peer. No hay usuarios ni contraseñas: quien tenga la clave privada del cliente es el cliente. Por eso hay que protegerla (`chmod 600`, `umask 077`).

**¿Para qué sirve `allowed-address` en el servidor?** Para asociar cada IP del túnel a un cliente. Un cliente no puede suplantar a otro usando su IP, porque sus paquetes llegan firmados con su propia clave y el servidor solo acepta de él su dirección.

**¿Por qué `AllowedIPs = 0.0.0.0/0` en el cliente?** Porque se quiere un túnel completo: todo el tráfico del empleado pasa por la empresa, donde se puede filtrar y registrar. El precio es más carga para el servidor y para la conexión de la empresa.

**¿Para qué sirve el NAT en el servidor?** Para que los clientes, con IPs privadas del túnel, puedan salir a Internet a través de la empresa. No hace falta para llegar a la LAN interna.

**¿Por qué se abre el UDP 51820 en el firewall?** Porque es el único puerto que el servidor necesita exponer. Al no responder WireGuard a paquetes no autenticados, el puerto ni siquiera parece abierto para un escáner.

**¿Qué ve alguien que captura en Internet?** Las IPs públicas de los extremos, el puerto UDP y el tamaño y frecuencia de los paquetes. Ni las IPs internas ni el contenido.

**¿Qué hacen las reglas `fwmark` y `suppress_prefixlength` del método manual?** Evitan el bucle de enrutamiento de un túnel completo: los paquetes ya cifrados (marcados) salen por la ruta normal hacia el servidor, y todo lo demás va al túnel, salvo la red local de casa.

## Ampliación para la Fase 2

### 1. Comparación para justificar la elección de VPN

| | IPsec (práctica 4) | WireGuard | L2TP/IPsec (práctica 5.1) |
| --- | --- | --- | --- |
| Algoritmos | Negociables (riesgo de elegir mal) | Fijos y actuales | Los de IPsec |
| Autenticación | PSK o certificados (por equipo); usuarios con EAP | Clave pública por equipo | Usuario y contraseña PPP + IPsec |
| Configuración | Compleja | Muy simple | Media |
| Atraviesa NAT | Sí (UDP 4500) | Sí | Sí (con NAT-T) |
| Integración con RADIUS (Fase 3) | Sí (EAP-RADIUS) | No de forma nativa | Sí (PPP) |
| Soporte en equipos de red | Universal | Creciente | Muy amplio |

Para TechFlow, la Fase 2 pide IPsec entre sedes. WireGuard es una alternativa válida para comparar o para el acceso remoto. Ten en cuenta que en la Fase 3 la VPN de Madrid se conectará a RADIUS para autenticar a cada persona, algo que IPsec o L2TP/IPsec resuelven y WireGuard no.

### 2. Ejercicio: túnel parcial

Cambia en el cliente `AllowedIPs = 0.0.0.0/0` por `AllowedIPs = 10.10.10.0/24, 192.168.111.0/24`, baja y sube la interfaz, y comprueba con `traceroute -n 8.8.8.8` que Internet ya sale por el router de casa mientras la empresa sigue llegando por el túnel.

### 3. Ejercicio: limitar lo que puede hacer un cliente VPN

Un portátil comprometido conectado por VPN es un equipo atacante dentro de la red. Limita sus permisos en RD-204, por ejemplo solo a la web de dir1:

```
/ip firewall filter add chain=forward in-interface=wg-empresa dst-address=192.168.111.112 protocol=tcp dst-port=80,443 action=accept comment="VPN -> web interna"
/ip firewall filter add chain=forward in-interface=wg-empresa out-interface=ether3 action=drop comment="VPN -> resto LAN DROP"
```

Comprueba que el `curl` a dir1 sigue funcionando y el `ping` ya no.

### 4. Ejercicio: segundo cliente

Añade otro equipo en `sw-casa` al `.clab.yml` (por ejemplo `adm2`, 192.168.110.112, en `sw-casa:e2`; recuerda añadir `e2` al `lab-switch` de sw-casa), genera sus claves y dale la IP 10.10.10.112. Comprueba con `wg show` en adm1 y adm2 y con `/interface wireguard peers print` en RD-204 que cada cliente tiene su propia sesión.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `wg show` no muestra `latest handshake` | Clave pública mal copiada (en el servidor o en el cliente), o `Endpoint` incorrecto | Compara las claves carácter a carácter; `ping 192.168.122.204` desde adm1 |
| Hay handshake pero no llega a dir1 | `Address` del cliente distinta del `allowed-address` del servidor | Deben coincidir (10.10.10.111) |
| Llega a dir1 pero no a Internet | Falta el NAT `masquerade` por ether2 en RD-204 | Paso 3 |
| `wg-quick: ... is world accessible` | Permisos del fichero de configuración | `chmod 600` |
| `RTNETLINK answers: Operation not supported` al crear la interfaz | El núcleo de tu equipo no tiene WireGuard | Viene en el núcleo desde Linux 5.6; actualiza el sistema |
| Tras `wg-quick up` se pierde la conexión con la red de casa | Error en las reglas de enrutamiento al hacerlo a mano | `wg-quick down`, o borra la interfaz y las reglas `ip rule` |
| Las claves han desaparecido | Se generaron fuera de `/etc/wireguard` | Guárdalas en `/etc/wireguard`, que es la carpeta persistente |

## Configurar la práctica de una vez (último recurso)

Si has perdido la configuración (por ejemplo, destruiste el laboratorio sin exportar la de RD-204) y necesitas volver rápido al punto en que estabas, el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez los pasos 1 a 4 en RD-204 y adm1.

Úsalo solo si no hay otra forma: repite los comandos de este README sin explicarlos, y el porqué de cada uno está en los pasos.

```bash
cd practicas/p5.2-wireguard
./configurar-todo.sh        # todos los pasos: termina con adm1 conectado a la VPN
./configurar-todo.sh 3      # solo hasta el paso 3: servidor listo, cliente sin conectar
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Interfaz `wg-empresa` y su dirección en RD-204. Si la interfaz ya existía, la conserva, y con ella la clave del servidor |
| 2 | Claves de adm1 (solo si no las tenía en `wireguard/adm1`) y alta de su peer en RD-204 |
| 3 | Regla de entrada para WireGuard y NAT en RD-204 |
| 4 | Escribe `wireguardclient.conf` con las dos claves, levanta el túnel con `wg-quick` (apartado 4.1) y lanza algunas pruebas del paso 5 |

- Lánzalo desde tu equipo (no dentro de un contenedor), con el laboratorio desplegado.
- Se puede repetir las veces que haga falta. Si ya tenías un `wireguardclient.conf`, lo guarda antes como `wireguardclient.conf.copia`.
- Entra en los Mikrotik por SSH con `admin`/`admin` sin pedirte la contraseña. Necesita `ssh` y `scp` en tu equipo, de OpenSSH 8.4 o posterior (Ubuntu 22.04, Debian 11 o más recientes).
- Si un Mikrotik aún está arrancando, el script lo espera hasta 3 minutos. Si no responde, comprueba su arranque con `docker logs -f rd204`.
- Las claves y `wireguardclient.conf` quedan en `wireguard/adm1`. El disco de RD-204 se borra al destruir: exporta su configuración con `ssh -p 2204 admin@localhost /export > rd204-mio.rsc`.
