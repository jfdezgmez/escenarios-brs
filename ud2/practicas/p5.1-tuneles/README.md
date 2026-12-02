# Práctica 5.1 · Túneles (PPP/L2TP)

En esta práctica unirás dos sedes con un túnel PPP sobre L2TP entre dos Mikrotik y comprobarás, capturándolo, que un túnel no es lo mismo que un túnel cifrado.

## Qué vas a aprender

Al terminar sabrás montar un servidor y un cliente PPP sobre L2TP en Mikrotik, explicar qué hace cada pieza (pool, perfil, credenciales, servidor), resolver el problema de la ruta de vuelta y demostrar con una captura que un túnel L2TP sin IPsec no cifra.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Configurar un servidor L2TP (pool, perfil, secret, servidor) | Paso 1 |
| Configurar un cliente L2TP con ruta por defecto | Paso 2 |
| Diagnosticar y corregir la ruta de vuelta | Paso 3 |
| Capturar el túnel y protegerlo con IPsec | Paso 4 |
| Comparar L2TP, IPsec y WireGuard | Ampliación |

**Relación con el proyecto.** El punto 2.4 de la Fase 2 cita esta práctica como recurso para la conexión entre Santiago y Madrid. La idea clave para el proyecto es que un túnel conecta, pero no protege por sí solo: el requisito de TechFlow es que el tráfico entre sedes viaje **cifrado**.

## Conceptos clave

**Túnel.** Mecanismo que mete (encapsula) paquetes de una red dentro de otros paquetes que viajan por una red intermedia, normalmente Internet. Para los equipos de los extremos, el túnel es como un cable directo entre las dos redes.

**VPN.** Red privada virtual: el uso de túneles para unir de forma privada ubicaciones remotas. Dos tipos: **sitio a sitio** (une dos redes; aquí, Administración y Dirección) y **acceso remoto** (un usuario suelto se conecta a la red; práctica 5.2). "Privada" solo es cierto si el túnel se cifra.

**PPP.** Protocolo punto a punto, heredado de las conexiones por módem. Aporta tres cosas al túnel:

- **Autenticación** del cliente con usuario y contraseña: PAP (contraseña en claro), CHAP, MS-CHAPv1 o MS-CHAPv2. Las dos de Microsoft se consideran débiles hoy, sobre todo MS-CHAPv1.
- **Asignación de direcciones** (IPCP): el servidor da al cliente una IP de un *pool* y le indica servidores DNS.
- **Una interfaz punto a punto** en cada extremo, por la que se enruta.

**L2TP.** Protocolo de túnel de capa 2 que transporta tramas PPP dentro de UDP, puerto **1701**. Tiene un canal de control (establecer y mantener el túnel) y un canal de datos. **L2TP no cifra nada.** Por eso en la práctica real casi siempre se usa **L2TP/IPsec**: IPsec cifra el UDP 1701 completo.

**Piezas de la configuración en RouterOS.**

| Pieza | Qué es | En esta práctica |
| --- | --- | --- |
| Pool | Rango de IPs para los clientes | `clientes-vpn`: 192.168.200.10-20 |
| Perfil (*PPP Profile*) | Plantilla de la conexión: IP local del servidor, pool de los clientes, DNS | `clientes` |
| Secret | Credenciales de un cliente y el perfil que se le aplica | usuario `vpn`, clave `abc123.` |
| Servidor L2TP | Activa el servicio y elige perfil por defecto y métodos de autenticación | MS-CHAPv2 y MS-CHAPv1 |
| Cliente L2TP | Interfaz que se conecta al servidor | `l2tp-vpn` en RA-203 |

## El escenario

Fichero: `p5.1-tuneles.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud2/</code> y entra en http://localhost:8000).</div>

```
 Administración 192.168.110.0/24                                   Dirección 192.168.111.0/24
 adm1 .111 \                                                                / dir1 .112
            sw-adm --ether2-- RA-203 ==ether3====TÚNEL====ether4== RD-204 --ether2-- sw-dir
 adm2 .112 /           (.203)  VPN Client  192.168.120.0/24  VPN Server (.204)
                                                                  ether3 (.204)
                                                                    |
                                                         internet .1 (192.168.122.0/24)
```

| Equipo | Interfaces | Configuración inicial |
| --- | --- | --- |
| adm1, adm2 | eth0 192.168.110.111 / .112 | Puerta de enlace 192.168.110.203 |
| dir1 | eth0 192.168.111.112 | Puerta de enlace 192.168.111.204 |
| RA-203 | ether2 LAN 192.168.110.203, ether3 enlace 192.168.120.203 | Sin ruta por defecto (la pondrá el túnel) |
| RD-204 | ether2 LAN 192.168.111.204, ether3 Internet 192.168.122.204, ether4 enlace 192.168.120.204 | Ruta por defecto 192.168.122.1 y NAT por ether3 |
| internet | 192.168.122.1 | Salida real a Internet |

El enlace 192.168.120.0/24 entre los dos routers representa Internet: el camino público por el que viajará el túnel.

### Cambios respecto a la versión en GNS3

| GNS3 | Containerlab |
| --- | --- |
| RA-203: ether1 LAN, ether2 config, ether5 túnel | **ether2** LAN, **ether3** túnel, ether1 gestión |
| RD-204: ether1 LAN, ether2 config, ether3 NAT (DHCP), ether5 túnel | **ether2** LAN, **ether3** Internet (IP fija .204), **ether4** túnel, ether1 gestión |
| WebFig en 192.168.122.203 / .204, admin/abc123. | **http://localhost:8203** y **http://localhost:8204**, **admin/admin** |
| adm2 era un VPCS | Contenedor Linux |

Para la CLI: `ssh -p 2203 admin@localhost` y `ssh -p 2204 admin@localhost` desde tu equipo (contraseña `admin`).

## Puesta en marcha y comprobaciones iniciales

1. Despliega: `cd practicas/p5.1-tuneles && sudo containerlab deploy -t p5.1-tuneles.clab.yml`. Espera 1-2 minutos a los dos Mikrotik.
2. En RD-204 ejecuta `/ip address print`. Deben aparecer las tres direcciones de la tabla, además de la de gestión en ether1 (172.31.255.30, la usa Containerlab).
3. Pruebas antes del túnel:

| Desde | Comando | Esperado | Por qué |
| --- | --- | --- | --- |
| adm1 | `ping -c1 192.168.110.203` | Responde | RA-203 es su puerta de enlace |
| RA-203 | `/ping 192.168.120.204 count=2` | Responde | Enlace directo entre routers |
| RA-203 | `/ping 192.168.111.204 count=2` | `no route to host` | RA-203 no sabe llegar a la LAN de Dirección |
| adm1 | `ping -c1 -W2 192.168.111.112` | Sin respuesta | Lo mismo, desde un host |
| dir1 | `ping -c1 8.8.8.8` | Responde (si tu equipo tiene Internet) | RD-204 ya sale a Internet con NAT |

El objetivo de la práctica es que las filas 3 y 4 funcionen a través del túnel, y que Administración salga a Internet por la conexión de Dirección.

## Paso 1: servidor L2TP en RD-204

Todo se puede hacer en WebFig (`http://localhost:8204`) o en la CLI. Se indican las dos rutas; elige una.

### 1.1 Pool de direcciones para los clientes

- WebFig: *IP → Pool → New*. Nombre `clientes-vpn`, *Addresses* `192.168.200.10-192.168.200.20`.
- CLI: `/ip pool add name=clientes-vpn ranges=192.168.200.10-192.168.200.20`

**Por qué.** Cada cliente que se conecta recibe una IP de este rango para su extremo del túnel. 11 direcciones = como máximo 11 clientes a la vez. El rango no debe coincidir con ninguna red existente.

### 1.2 Perfil PPP

- WebFig: *PPP → Profiles → New*. Nombre `clientes`, *Local Address* `192.168.120.204`, *Remote Address* `clientes-vpn`, *DNS Server* `8.8.8.8`.
- CLI: `/ppp profile add name=clientes local-address=192.168.120.204 remote-address=clientes-vpn dns-server=8.8.8.8`

**Por qué.** El perfil es la plantilla de cada conexión. `local-address` es la IP del lado del servidor en la interfaz PPP; `remote-address` indica de dónde sale la IP del cliente; el DNS se envía al cliente al conectarse.

Aquí se usa como `local-address` la misma IP que RD-204 ya tiene en ether4. Funciona, pero lo más limpio es una IP exclusiva del túnel, fuera del pool, como 192.168.200.1. Puedes probar ambas.

### 1.3 Credenciales (secret)

- WebFig: *PPP → Secrets → New*. *Name* `vpn`, *Password* `abc123.`, *Service* `l2tp`, *Profile* `clientes`.
- CLI: `/ppp secret add name=vpn password=abc123. service=l2tp profile=clientes`

**Por qué.** Cada cliente se autentica con usuario y contraseña. `service=l2tp` impide que estas credenciales sirvan para otros servicios PPP del router. En la Fase 3 esta tabla local se sustituirá por un servidor RADIUS.

### 1.4 Activar el servidor L2TP

- WebFig: *PPP → Interface → L2TP Server*. Marca *Enabled*, *Default Profile* `clientes`, *Authentication* `mschap2` y `mschap1`.
- CLI: `/interface l2tp-server server set enabled=yes default-profile=clientes authentication=mschap2,mschap1`

**Por qué.** Abre el servicio en UDP 1701. Solo se aceptan los dos métodos MS-CHAP: PAP enviaría la contraseña en claro y CHAP obliga a guardar las contraseñas de forma recuperable. Aun así, MS-CHAPv1 es débil; en el paso 4 se elimina.

Compruébalo con `/interface l2tp-server server print`: `enabled: yes`.

## Paso 2: cliente L2TP en RA-203

- WebFig (`http://localhost:8203`): *PPP → Interface → New → L2TP Client*. *Name* `l2tp-vpn`, *Connect To* `192.168.120.204`, *User* `vpn`, *Password* `abc123.`, marca *Add Default Route*.
- CLI:
  ```
  /interface l2tp-client add name=l2tp-vpn connect-to=192.168.120.204 user=vpn password=abc123. add-default-route=yes profile=default disabled=no
  ```

**Por qué cada opción.**

- `connect-to`: la IP pública del servidor (su ether4).
- `add-default-route=yes`: cuando el túnel esté arriba, RA-203 enviará por él todo lo que no sea de sus redes directas. Por eso Administración saldrá a Internet a través de Dirección. La ruta hacia el propio servidor no se ve afectada, porque 192.168.120.0/24 es una red conectada.
- `profile=default`: perfil sin cifrado PPP (MPPE). El perfil por defecto del cliente, `default-encryption`, intentaría negociar MPPE, un cifrado antiguo basado en RC4 que ya no se considera seguro. Sin él, en el paso 4 verás claramente qué transporta L2TP.

**Comprobación.**

- En RA-203: `/interface l2tp-client print` muestra `R` (*running*) en `l2tp-vpn`, y `/interface l2tp-client monitor l2tp-vpn once` muestra `status: connected`.
- En RA-203: `/ip address print` tiene una dirección nueva del pool (por ejemplo 192.168.200.20) en `l2tp-vpn`; `/ip route print` tiene una ruta por defecto con gateway `l2tp-vpn`.
- En RD-204: `/ppp active print` muestra al usuario `vpn` conectado, y aparece una interfaz dinámica llamada `<l2tp-vpn>` (el nombre se forma con el usuario).

## Paso 3: pruebas y ruta de vuelta

### Pruebas desde el cliente (RA-203)

| Prueba | Comando en RA-203 | Esperado | Qué demuestra |
| --- | --- | --- | --- |
| Ping a la LAN de RD-204 | `/ping 192.168.111.204 count=3` | Responde | El túnel funciona y la ruta por defecto apunta a él |
| Ping a dir1 | `/ping 192.168.111.112 count=3` | Responde | Se llega a un equipo de la otra sede |
| Configurar DNS | `/ip dns set servers=8.8.8.8` | — | RA-203 necesita un DNS para resolver nombres |
| Ping a Internet | `/ping google.es count=3` | Responde | Sale por el túnel y RD-204 hace NAT hacia Internet |

Todas funcionan porque el tráfico sale de RA-203 con origen en su IP del túnel (192.168.200.x), una red que RD-204 conoce: es su interfaz `<l2tp-vpn>`.

### El problema: ping de adm1 a dir1

Desde adm1: `ping -c2 -W2 192.168.111.112`. **No responde.** Sigue el paquete:

1. adm1 → RA-203 (su puerta de enlace). Correcto.
2. RA-203 → túnel (ruta por defecto). Correcto.
3. RD-204 → dir1 (red conectada). Correcto: dir1 recibe el ping.
4. dir1 responde a 192.168.110.111 a través de RD-204. RD-204 busca una ruta hacia 192.168.110.0/24: no tiene ninguna específica, así que usa la ruta por defecto, **hacia Internet**. La respuesta se pierde.

Compruébalo capturando en ether3 de RD-204 desde el nodo internet: `docker exec internet tcpdump -nni eth1 icmp`. Verás salir hacia Internet las respuestas destinadas a 192.168.110.111.

### La solución: ruta hacia la LAN del cliente

Opción A: ruta estática en RD-204 por la interfaz del túnel.

- WebFig: *IP → Routes → New*. *Dst. Address* `192.168.110.0/24`, *Gateway* `<l2tp-vpn>`.
- CLI: `/ip route add dst-address=192.168.110.0/24 gateway="<l2tp-vpn>"`

Inconveniente: la interfaz `<l2tp-vpn>` es dinámica. Si el túnel se cae y se vuelve a crear, la ruta puede quedar inactiva.

Opción B, más robusta: indicar en el secret qué red hay detrás del cliente. RouterOS crea la ruta cada vez que el usuario se conecta y la borra al desconectarse.

```
/ppp secret set [find name=vpn] routes="192.168.110.0/24"
```

Luego reinicia el túnel desde RA-203 (`/interface l2tp-client disable l2tp-vpn` y `enable`) y comprueba con `/ip route print` en RD-204 que aparece la ruta.

Con cualquiera de las dos, repite desde adm1: `ping -c2 192.168.111.112` responde, y `ping -c1 8.8.8.8` también (Administración sale a Internet a través de Dirección). Con `traceroute -n 192.168.111.112` verás los saltos 192.168.110.203, 192.168.120.204 (o la IP local del perfil) y el destino.

## Paso 4: captura del túnel y cifrado con IPsec

### 4.1 Capturar el enlace entre los routers

Los dos extremos del enlace son Mikrotik, así que se captura en el contenedor que envuelve a RA-203. Su interfaz Linux `eth2` corresponde a `ether3` de RouterOS:

```bash
sudo ip netns exec ra203 tcpdump -nni eth2 udp port 1701
# con Wireshark:
sudo ip netns exec ra203 tcpdump -U -nni eth2 -w - | wireshark -k -i -
```

Si no tienes `sudo` (por ejemplo, en los equipos del instituto), arranca `tcpdump` en un contenedor de la imagen Linux que comparte la red de RA-203: ve las mismas interfaces. Páralo con Ctrl+C y se borra solo:

```bash
docker run --rm -it --network container:ra203 --entrypoint tcpdump \
    ghcr.io/jfdezgmez/bastionado-debian:latest -nni eth2 udp port 1701
```

En VS Code también puedes capturar desde el árbol: nodo ra203 → interfaz `eth2` → *Capture*.

Lanza desde adm1 `ping -c2 192.168.111.112`. En Wireshark verás, capa a capa:

```
Ethernet
 IP 192.168.120.203 -> 192.168.120.204        (cabecera exterior, la de "Internet")
  UDP 1701 -> 1701
   L2TP (Tunnel Id, Session Id)
    PPP (protocolo IP)
     IP 192.168.110.111 -> 192.168.111.112    (¡en claro!)
      ICMP Echo request
```

El paquete original viaja entero y legible dentro del túnel. Si desde adm1 haces `curl -s http://...` hacia un servidor de Dirección, podrás leer el HTTP completo. Al conectarse, también se ve en claro la negociación PPP (LCP, MS-CHAP, IPCP con la IP asignada y el DNS), incluido el nombre de usuario `vpn`.

**Conclusión: un túnel L2TP une redes, pero no las protege.** Cualquiera en el camino puede leer y modificar el tráfico.

### 4.2 L2TP/IPsec

RouterOS puede envolver L2TP en IPsec automáticamente:

```
# En RD-204 (servidor)
/interface l2tp-server server set use-ipsec=required ipsec-secret=Otra-Clave-Larga-2026
# En RA-203 (cliente)
/interface l2tp-client set l2tp-vpn use-ipsec=yes ipsec-secret=Otra-Clave-Larga-2026
```

`required` hace que el servidor rechace clientes sin IPsec. Espera a que el túnel se restablezca (`/interface l2tp-client monitor l2tp-vpn once`) y repite la captura **sin filtro** (`tcpdump -nni eth2`). Ahora solo aparecen paquetes `ESP` (o UDP 500/4500 durante la negociación): el UDP 1701, PPP, las IPs internas y el ICMP han desaparecido de la vista. En RD-204, `/ip ipsec active-peers print` muestra la asociación.

### 4.3 Endurecer la autenticación

Ya con IPsec, quita MS-CHAPv1: `/interface l2tp-server server set authentication=mschap2`. Y cambia la contraseña `abc123.` del secret por una larga: es lo que protege el acceso aunque el canal esté cifrado.

## Cuestiones de la práctica explicadas

**¿Qué papel tiene cada router?** RD-204 es el servidor VPN (LNS): espera conexiones, autentica y asigna direcciones. RA-203 es el cliente (LAC): inicia la conexión. En un sitio a sitio el cliente suele ser la sede pequeña.

**¿Para qué sirve el pool?** Para dar a cada cliente una IP en su extremo del túnel. Sin pool habría que fijar las direcciones a mano en cada secret.

**¿Qué diferencia hay entre perfil y secret?** El perfil es común (direcciones, DNS, opciones de la conexión); el secret es individual (usuario, contraseña, perfil a aplicar y, opcionalmente, rutas). Muchos secrets pueden compartir un perfil.

**¿Por qué "Add Default Route" en el cliente?** Para que todo el tráfico de Administración, incluido el de Internet, vaya por el túnel. La alternativa es una ruta solo hacia 192.168.111.0/24 (túnel parcial, *split tunnel*) y dejar que Internet salga por la conexión local. El túnel completo permite aplicar en la sede central los mismos controles a todo el tráfico.

**¿Por qué los pings desde RA-203 funcionan y los de adm1 no?** Porque el origen es distinto. RA-203 usa su IP del túnel, que RD-204 conoce. adm1 usa 192.168.110.111, y RD-204 no tiene ruta hacia esa red, así que envía la respuesta por su ruta por defecto, hacia Internet. Un túnel sitio a sitio necesita que cada extremo sepa qué redes hay detrás del otro.

**¿Por qué Administración sale a Internet por Dirección?** Por la ruta por defecto del túnel en RA-203 y el NAT de RD-204 en ether3. Visto desde Internet, todo el tráfico sale con la IP de Dirección.

**¿Se podría usar otro protocolo?** Sí: PPTP, SSTP, OpenVPN o el propio L2TP/IPsec. Cambia la forma de encapsular y, sobre todo, la seguridad. PPTP está roto; SSTP y OpenVPN usan TLS; L2TP/IPsec usa IPsec. La elección se justifica por los requisitos de seguridad.

**¿Es seguro el túnel de la práctica?** No: sin IPsec, L2TP viaja en claro, y MS-CHAPv1 con una contraseña corta es vulnerable. Lo demuestra la captura del paso 4.

## Ampliación para la Fase 2

### 1. Elegir la tecnología del túnel entre sedes

La Fase 2 pide IPsec entre Santiago y Madrid. Esta tabla ayuda a justificar por qué no basta con L2TP:

| | L2TP solo | L2TP/IPsec | IPsec sitio a sitio (práctica 4) | WireGuard (práctica 5.2) |
| --- | --- | --- | --- | --- |
| Cifrado | No | Sí (IPsec) | Sí | Sí |
| Autenticación de usuario | Sí (PPP) | Sí (PPP) | No (autentica equipos) | No (claves por equipo) |
| Asignación de IP al cliente | Sí | Sí | No | Manual |
| Sobrecarga | Baja | Alta (doble encapsulado) | Media | Baja |
| Uso típico | Ninguno sin IPsec | Acceso remoto con usuario | Unión de sedes | Acceso remoto y unión de sedes |

La autenticación por usuario que aporta PPP es la que en la Fase 3 se centralizará en un servidor RADIUS.

### 2. Ejercicio: túnel parcial

Quita `add-default-route` del cliente (`/interface l2tp-client set l2tp-vpn add-default-route=no`) y añade solo la ruta a la otra sede: `/ip route add dst-address=192.168.111.0/24 gateway=l2tp-vpn`. Comprueba que adm1 sigue llegando a dir1 pero ya no sale a Internet (RA-203 no tiene salida propia). Razona qué opción elegirías para TechFlow y por qué.

### 3. Evidencias para la memoria

Para demostrar que el túnel entre sedes está cifrado necesitas dos capturas del mismo tráfico: una en el enlace público (solo ESP) y otra en la LAN de destino (tráfico en claro), más la salida de `/ip ipsec active-peers print` o `swanctl --list-sas`.

## Problemas frecuentes

Para ver qué pasa en la conexión: `/log print where topics~"l2tp|ppp"` en los dos routers.

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| El cliente se queda en `connecting` | Servidor desactivado o IP de `connect-to` incorrecta | `/interface l2tp-server server print`; ping de RA-203 a 192.168.120.204 |
| `authentication failed` en el log | Usuario, contraseña o `service` del secret | Revisa `/ppp secret print` |
| Conecta pero se cae al momento | Método de autenticación o cifrado PPP incompatible | Usa `profile=default` en el cliente y MS-CHAPv2 en ambos |
| RA-203 llega a dir1 pero adm1 no | Falta la ruta de vuelta a 192.168.110.0/24 en RD-204 | Paso 3: ruta estática o `routes=` en el secret |
| adm1 llega a dir1 pero no a Internet | El cliente no tiene ruta por defecto por el túnel | `add-default-route=yes`; comprueba el NAT de RD-204 |
| Con IPsec no conecta | Clave `ipsec-secret` distinta en cada extremo | Escríbela igual en los dos |
| `ip netns exec ra203` falla | Laboratorio no desplegado o nombre distinto | `sudo containerlab inspect -a`; usa el nombre de la columna *Name* |
| `sudo: se requiere una contraseña` al capturar | No tienes permisos de administrador en el equipo | Usa la captura con `docker run ... --network container:ra203` del paso 4.1 |

## Configurar la práctica de una vez (último recurso)

Si has perdido la configuración de los Mikrotik (por ejemplo, destruiste el laboratorio sin exportarla) y necesitas volver rápido al punto en que estabas, el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez los comandos de los pasos 1 a 4 en RD-204 y RA-203.

Úsalo solo si no hay otra forma: repite los comandos de este README sin explicarlos, y el porqué de cada opción está en los pasos.

```bash
cd practicas/p5.1-tuneles
./configurar-todo.sh        # todos los pasos: termina con L2TP/IPsec
./configurar-todo.sh 3      # solo hasta el paso 3: túnel sin cifrar, con la ruta de vuelta
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Pool, perfil, secret y servidor L2TP en RD-204 |
| 2 | Cliente `l2tp-vpn` en RA-203 |
| 3 | DNS en RA-203 y ruta de vuelta en el secret (opción B). Reinicia el túnel y comprueba que adm1 llega a dir1 |
| 4 | L2TP/IPsec en los dos routers y solo MS-CHAPv2 en el servidor. La contraseña del secret no la cambia: elígela tú |

- Lánzalo desde tu equipo (no dentro de un contenedor), con el laboratorio desplegado.
- Se puede repetir: antes de crear el pool, el perfil, el secret o el cliente, borra el que hubiera con el mismo nombre.
- Entra en los Mikrotik por SSH con `admin`/`admin` sin pedirte la contraseña. Necesita `ssh` y `scp` en tu equipo, de OpenSSH 8.4 o posterior (Ubuntu 22.04, Debian 11 o más recientes).
- Si un Mikrotik aún está arrancando, el script lo espera hasta 3 minutos. Si no responde, comprueba su arranque con `docker logs -f rd204`.
- El disco de los Mikrotik se borra al destruir. Para no volver a necesitar el script, exporta tu configuración: `ssh -p 2204 admin@localhost /export > rd204-mio.rsc`, y en RA-203 `ssh -p 2203 admin@localhost /export > ra203-mio.rsc`.
