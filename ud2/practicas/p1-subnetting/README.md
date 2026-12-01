# Práctica 1 · Subnetting

En esta práctica dividirás el rango 10.10.10.0/24 en cuatro subredes, configurarás hosts, puertas de enlace y rutas en Containerlab, y comprobarás que una separación solo por direcciones IP no aísla a los equipos.

## Qué vas a aprender

Al terminar sabrás calcular el tamaño de una subred a partir del número de equipos, repartir un rango con CIDR y VLSM, configurar direcciones y rutas en Linux y explicar por qué el direccionamiento IP no separa físicamente a los equipos.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Calcular bits de host, máscara, red, broadcast y rango útil | Pasos 1 y 2 |
| Asignar direcciones a hosts y routers con `ip addr` | Pasos 3 y 4 |
| Crear rutas por defecto y rutas específicas con `ip route` | Paso 5 |
| Comprobar conectividad y leer tráfico ARP con `tcpdump` | Paso 6 |
| Diseñar un plan VLSM justificado | Ampliación para la Fase 2 |

**Relación con el proyecto.** El punto 2.1 de la Fase 2 os pide un plan de direccionamiento VLSM para TechFlow en el que cada subred tenga el tamaño justo, con margen razonable y una justificación. Esta práctica es la base de ese plan. La Fase 2 también advierte que una red plana no es válida: el paso 6 te enseña por qué.

## Conceptos clave

**Dirección IPv4 y máscara.** Una dirección IPv4 tiene 32 bits. La máscara indica cuántos bits de la izquierda identifican la red; el resto identifica al equipo dentro de esa red. En notación CIDR se escribe el número de bits de red tras una barra: `10.10.10.0/25` significa 25 bits de red y 7 de host.

**Dirección de red y de broadcast.** En cada subred hay dos direcciones que no se asignan a equipos: la primera (todos los bits de host a 0) identifica la red, y la última (todos a 1) es la de difusión (broadcast).

**Hosts útiles.** Con *n* bits de host hay 2ⁿ direcciones, de las que 2ⁿ − 2 se pueden asignar. La puerta de enlace también consume una de ellas:

```
hosts útiles = 2^n − 2  ≥  equipos + puertas de enlace
```

| Prefijo | Bits de host | Direcciones | Hosts útiles | Máscara |
| --- | --- | --- | --- | --- |
| /25 | 7 | 128 | 126 | 255.255.255.128 |
| /26 | 6 | 64 | 62 | 255.255.255.192 |
| /27 | 5 | 32 | 30 | 255.255.255.224 |
| /28 | 4 | 16 | 14 | 255.255.255.240 |
| /29 | 3 | 8 | 6 | 255.255.255.248 |
| /30 | 2 | 4 | 2 | 255.255.255.252 |

**Alineación.** Una subred de tamaño *B* solo puede empezar en un múltiplo de *B*. Una /27 (32 direcciones) empieza en .0, .32, .64, .96, .128, .160, .192 o .224. Por eso, al repartir, se colocan primero las subredes más grandes.

**De classful a CIDR y VLSM.** Antes, el tamaño de la red lo fijaba la clase (A, B, C). Con CIDR la máscara es libre. Con VLSM (máscara de longitud variable) cada subred del mismo rango tiene su propia máscara, ajustada a los equipos que aloja.

**Puerta de enlace y rutas.** Un equipo entrega directamente los paquetes cuyo destino está en su propia subred. Para cualquier otro destino necesita una ruta: "para llegar a la red X, envía los paquetes al router Y". La ruta por defecto (`default`, 0.0.0.0/0) se usa cuando ninguna otra coincide.

**ARP.** Para entregar un paquete dentro de la subred, el equipo necesita la dirección MAC del destino. La pregunta "¿quién tiene la IP X?" se envía en broadcast de capa 2 y la reciben todos los equipos de la misma capa de enlace, sea cual sea su subred IP.

## El escenario

Cuatro zonas, ocho hosts y dos puertas de enlace, todos unidos por switches **sin VLANs**. Fichero: `p1-subnetting.clab.yml`.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud2/</code> y entra en http://localhost:8000).</div>

```
  adm1  adm100        dir1  dir5          sat1  sat20
    \    /              \    /              \    /
    sw-adm              sw-dir              sw-sat
        \                  |                  /
         +------------ sw-troncal -----------+
                      |            |
                   RL (eth0)    RDI (eth0)
                                   |
                                RDI (eth1)
                                   |
                                sw-dmz
                                 /    \
                              dmz1   dmz10
```

| Equipo | Tipo | Interfaz | Conectado a |
| --- | --- | --- | --- |
| adm1, adm100 | Host Linux | eth0 | sw-adm |
| dir1, dir5 | Host Linux | eth0 | sw-dir |
| sat1, sat20 | Host Linux | eth0 | sw-sat |
| dmz1, dmz10 | Host Linux | eth0 | sw-dmz |
| RL | Router Linux | eth0 | sw-troncal |
| RDI | Router Linux | eth0 / eth1 | sw-troncal / sw-dmz |

Tres detalles importan:

- **Ningún equipo tiene IP.** Solo están los cables. El direccionamiento lo pones tú.
- **adm, dir y sat comparten capa de enlace.** sw-adm, sw-dir y sw-sat cuelgan de sw-troncal, así que todos sus equipos están en el mismo dominio de broadcast. La DMZ queda detrás de RDI.
- **RL tiene un solo cable** y las tres IPs irán en `eth0`. RL y RDI ya tienen activado el reenvío de paquetes (`lab-router`).

## Puesta en marcha

Esta práctica no usa Mikrotik y funciona sin virtualización. La primera vez, el despliegue tarda algo más porque descarga la imagen Linux de las prácticas.

1. Despliega el laboratorio:
   ```bash
   cd practicas/p1-subnetting
   sudo containerlab deploy -t p1-subnetting.clab.yml
   ```
2. Comprueba que los 15 contenedores están `running` en la tabla que aparece al final.
3. Abre una consola en un equipo: `docker exec -it adm1 bash`, o en VS Code clic derecho sobre el nodo → *Attach shell*. Verás el prompt `root@adm1:/#`.
4. Comprueba que no tiene IP: `ip -br addr` muestra `eth0 UP` sin dirección.

Al terminar la sesión: `sudo containerlab destroy -t p1-subnetting.clab.yml --cleanup`. Las IPs y rutas puestas a mano se pierden; más abajo se explica cómo dejarlas fijas en el fichero de topología.

## Pasos 1 y 2: bits de host y reparto del rango

**Requisitos.** Partimos de 10.10.10.0/24 (256 direcciones) y hay que alojar: administración hasta 100 hosts, dirección hasta 5, sat hasta 20 y dmz hasta 10. RL tendrá la IP más alta de cada subred a la que se conecta; RDI la más alta de dmz y la más alta menos uno de sat.

### Paso 1. Cuántos bits de host necesita cada red

Busca el menor *n* tal que 2ⁿ − 2 sea mayor o igual que los equipos más las puertas de enlace de esa red.

| Red | Equipos + puertas | Bits de host | Hosts útiles | Prefijo mínimo |
| --- | --- | --- | --- | --- |
| administración | 100 + 1 (RL) = 101 | 7 | 126 | /25 |
| sat | 20 + 2 (RL, RDI) = 22 | 5 | 30 | /27 |
| dmz | 10 + 1 (RDI) = 11 | 4 | 14 | /28 |
| dirección | 5 + 1 (RL) = 6 | 3 | 6 | /29 |

A veces se dice "la menor potencia de dos que supera esa cifra" sin contar red, broadcast y puerta de enlace. Con estos tamaños sale lo mismo, pero no siempre: 126 equipos más su puerta de enlace suman 127 direcciones y no caben en una /25 (126 útiles), aunque 126 sea menor que 128. Cuenta siempre las tres direcciones extra.

Fíjate en dirección: 6 equipos llenan exactamente una /29. Funciona, pero sin ningún margen de crecimiento.

### Paso 2. Reparto de 10.10.10.0/24

Se divide el rango en dos mitades /25. La primera es para administración. La segunda se parte en cuatro /27 iguales y se usan tres de ellas:

| Dirección de red | Asignada a | Último byte en binario (red \| host) | Direcciones |
| --- | --- | --- | --- |
| 10.10.10.0/25 | administración | 0 \| 0000000 | 128 |
| 10.10.10.128/27 | sat | 100 \| 00000 | 32 |
| 10.10.10.160/27 | dirección | 101 \| 00000 | 32 |
| 10.10.10.192/27 | dmz | 110 \| 00000 | 32 |
| 10.10.10.224/27 | libre | 111 \| 00000 | 32 |

Cómo leer la columna binaria: en /25 solo el primer bit del último byte es de red. En /27 son los tres primeros: `100` = 128, `101` = 160, `110` = 192. Los cinco bits restantes son de host.

**Por qué /27 para dirección y dmz si bastaban /29 y /28.** Es una simplificación: todas las subredes pequeñas tienen el mismo tamaño. Eso es subnetting de longitud fija dentro de la segunda mitad, no VLSM ajustado. Desperdicia 24 direcciones en dirección y 16 en dmz. En la Fase 2 os piden justificar cada tamaño: la ampliación de esta práctica rehace el reparto con VLSM.

Comprueba que tu reparto es válido con dos preguntas: ¿cada red empieza en un múltiplo de su tamaño? ¿alguna se solapa con otra? Si las dos respuestas son sí y no, es correcto.

## Pasos 3 y 4: direcciones de hosts y puertas de enlace

### Paso 3. Rangos de cada subred

| Red | Rango asignable | Broadcast | Hosts que la usan |
| --- | --- | --- | --- |
| 10.10.10.0/25 (adm) | 10.10.10.1 – 10.10.10.126 | 10.10.10.127 | adm1 = .1, adm100 = .100 |
| 10.10.10.128/27 (sat) | 10.10.10.129 – 10.10.10.158 | 10.10.10.159 | sat1 = .129, sat20 = .148 |
| 10.10.10.160/27 (dir) | 10.10.10.161 – 10.10.10.190 | 10.10.10.191 | dir1 = .161, dir5 = .165 |
| 10.10.10.192/27 (dmz) | 10.10.10.193 – 10.10.10.222 | 10.10.10.223 | dmz1 = .193, dmz10 = .202 |

Cómo se calcula cada fila: la primera asignable es la de red + 1; el broadcast es la red + tamaño − 1; la última asignable es el broadcast − 1. Por ejemplo, sat: 128 + 32 − 1 = 159.

El número del host coincide con su posición en la red (sat20 es el vigésimo de sat: 128 + 20 = 148). Es un convenio útil para recordar las IPs.

### Paso 4a. Asignar las direcciones a los hosts

Entra en cada host y añade la dirección **con su prefijo**. El prefijo es imprescindible: sin él Linux supone /32 y el equipo no sabría qué vecinos están en su red.

```bash
# en adm1
ip addr add 10.10.10.1/25 dev eth0
# en adm100
ip addr add 10.10.10.100/25 dev eth0
# en sat1 y sat20
ip addr add 10.10.10.129/27 dev eth0      # sat20: 10.10.10.148/27
# en dir1 y dir5
ip addr add 10.10.10.161/27 dev eth0      # dir5: 10.10.10.165/27
# en dmz1 y dmz10
ip addr add 10.10.10.193/27 dev eth0      # dmz10: 10.10.10.202/27
```

Comprueba con `ip -br addr` y con `ip route`: al poner la dirección aparece sola una ruta "conectada", por ejemplo `10.10.10.0/25 dev eth0 proto kernel scope link`. Esa ruta es la que permite hablar con los vecinos sin router.

Prueba ya: desde adm1, `ping -c2 10.10.10.100` responde (misma subred). `ping -c2 10.10.10.129` devuelve `Network is unreachable`: adm1 no tiene ninguna ruta hacia sat.

### Paso 4b. Direcciones de las puertas de enlace

| Router | Red | Regla del enunciado | IP |
| --- | --- | --- | --- |
| RL | adm | más alta del rango | 10.10.10.126 |
| RL | sat | más alta del rango | 10.10.10.158 |
| RL | dir | más alta del rango | 10.10.10.190 |
| RDI | sat | más alta menos uno | 10.10.10.157 |
| RDI | dmz | más alta del rango | 10.10.10.222 |

```bash
# en RL: las tres direcciones en la misma interfaz
ip addr add 10.10.10.126/25 dev eth0
ip addr add 10.10.10.158/27 dev eth0
ip addr add 10.10.10.190/27 dev eth0
# en RDI
ip addr add 10.10.10.157/27 dev eth0
ip addr add 10.10.10.222/27 dev eth1
```

**Por qué RL puede tener tres IPs en una sola interfaz.** Las tres subredes viajan por el mismo cable (todo cuelga del troncal), así que una sola tarjeta llega a las tres. Linux admite varias direcciones por interfaz. Si RL tuviera un cable por red, sería igual de válido poner una IP en cada interfaz. RDI sí necesita dos interfaces, porque la DMZ está en otro switch.

**Por qué RDI no usa la .158 en sat.** Porque ya la tiene RL. Dos equipos con la misma IP provocan un conflicto: los demás alternarían entre las dos MAC al resolver por ARP.

## Paso 5: rutas

Cada equipo debe saber a quién entregar lo que no es de su subred. Piensa siempre en la ida **y en la vuelta**: un ping solo funciona si el destino también sabe responder.

| Equipo | Ruta | Comando | Por qué |
| --- | --- | --- | --- |
| adm1, adm100 | por defecto → RL | `ip route add default via 10.10.10.126` | RL es su única salida |
| dir1, dir5 | por defecto → RL | `ip route add default via 10.10.10.190` | Igual, usando la IP de RL en su red |
| dmz1, dmz10 | por defecto → RDI | `ip route add default via 10.10.10.222` | RDI es su única salida |
| sat1, sat20 | adm → RL | `ip route add 10.10.10.0/25 via 10.10.10.158` | sat tiene dos routers: hay que decir cuál usar para cada destino |
| sat1, sat20 | dir → RL | `ip route add 10.10.10.160/27 via 10.10.10.158` | |
| sat1, sat20 | dmz → RDI | `ip route add 10.10.10.192/27 via 10.10.10.157` | |
| RL | por defecto → RDI | `ip route add default via 10.10.10.157` | RL conoce adm, dir y sat (conectadas); le falta dmz |
| RDI | por defecto → RL | `ip route add default via 10.10.10.158` | RDI conoce sat y dmz; le faltan adm y dir |

Tres ideas que conviene entender:

1. **La puerta de enlace debe estar en tu misma subred.** dir1 usa 10.10.10.190 y no 10.10.10.126, aunque las dos sean de RL: dir1 solo "ve" directamente las direcciones de 10.10.10.160/27. Si intentas `ip route add default via 10.10.10.126` en dir1, Linux responde `Nexthop has invalid gateway`.
2. **En sat las rutas son específicas, no por defecto.** Con dos routers, una única ruta por defecto enviaría todo a uno de ellos. Funcionaría igualmente (RL reenvía a RDI y viceversa), pero dando un rodeo. Las rutas específicas envían cada paquete por el camino directo.
3. **RL y RDI se apuntan mutuamente como ruta por defecto.** Para las redes del escenario es correcto, porque cada uno conoce sus redes conectadas. Pero un destino que no existe (por ejemplo 8.8.8.8) rebotaría entre los dos hasta agotar el TTL. Compruébalo: `ping -c1 8.8.8.8` desde adm1 devuelve `Time to live exceeded`. En una red real, solo el router que sale a Internet tiene la ruta por defecto hacia fuera.

Compruébalo en cada equipo con `ip route`. La ruta por defecto aparece como `default via ...`.

**Hacer las direcciones y rutas permanentes.** Se escriben en el `exec` del nodo, dentro del `.clab.yml`, y se aplican en cada despliegue:

```yaml
    adm1:
      group: lab
      exec:
        - ip addr add 10.10.10.1/25 dev eth0
        - ip route add default via 10.10.10.126
```

## Paso 6: pruebas y captura de ARP

### Batería de pings

| Origen | Prueba | Resultado esperado |
| --- | --- | --- |
| Host de administración | ping a sat, dmz y dirección | Responden los tres |
| Host de sat | ping a administración, dmz y dirección | Responden los tres |
| Host de dirección | ping a administración, sat y dmz | Responden los tres |
| Host de dmz | ping a administración, sat y dirección | Responden los tres |

Puedes lanzarla entera desde tu equipo (fuera de los contenedores) con un bucle:

```bash
for src in adm1 sat1 dir1 dmz1; do
  for dst in 10.10.10.100 10.10.10.148 10.10.10.165 10.10.10.202; do
    docker exec $src ping -c1 -W2 $dst >/dev/null && echo "$src -> $dst OK" || echo "$src -> $dst FALLA"
  done
done
```

Si algo falla, sigue el paquete con `traceroute -n <destino>` desde el origen: el último salto que responde te dice dónde se pierde. Revisa la ruta de ida en el origen y la de vuelta en el destino.

### Captura de ARP en el troncal

Todo lo que pasa por sw-troncal se ve en su bridge `br0`. Abre una captura filtrando ARP:

```bash
docker exec sw-troncal tcpdump -nni br0 arp
# o con Wireshark:
docker exec sw-troncal tcpdump -U -nni br0 -w - | wireshark -k -i -
```

En otra terminal borra las cachés ARP (`ip neigh flush all` en adm1, sat1, dir1 y RL) y repite algunos pings. Verás peticiones de **todas** las subredes por el mismo sitio:

```
ARP, Request who-has 10.10.10.126 tell 10.10.10.1      <- adm1 busca a RL
ARP, Request who-has 10.10.10.161 tell 10.10.10.190    <- RL busca a dir1
ARP, Request who-has 10.10.10.157 tell 10.10.10.129    <- sat1 busca a RDI
```

Las tres subredes comparten el mismo dominio de broadcast. Ahora prueba esto desde adm1, que está en 10.10.10.0/25:

```bash
arping -c2 -I eth0 10.10.10.129        # sat1 responde con su MAC
ip addr add 10.10.10.140/27 dev eth0   # adm1 se pone una IP de sat...
ping -c1 10.10.10.129                  # ...y llega a sat1 sin pasar por RL
ip addr del 10.10.10.140/27 dev eth0   # deshazlo
```

Cualquier equipo puede hablar en capa 2 con cualquier otro, y le basta con cambiarse la IP para entrar en otra subred saltando al router. Por eso la separación por direcciones es solo lógica. La práctica 3 (VLANs) la convierte en separación real.

### ICMP Redirect (observación opcional)

RL recibe y reenvía por la misma interfaz `eth0`. Un router en esa situación suele enviar un *ICMP Redirect* al origen para decirle "tienes un camino más corto". Aquí está desactivado (`lab-router`) porque hacía fallar pings de forma intermitente. Si quieres verlo, en RL ejecuta `for f in /proc/sys/net/ipv4/conf/*/send_redirects; do echo 1 > $f; done` y haz ping de sat1 a adm1: aparecerá `Redirect Host(New nexthop: ...)`. Es otro síntoma de que todos comparten el mismo cable.

## Cuestiones de la práctica explicadas

**¿Por qué 7 bits para 100 hosts y no 6?** Con 6 bits hay 62 hosts útiles; no caben 100. Con 7 hay 126, suficientes para 100 equipos y RL.

**¿Qué significa que la separación sea "lógica" y no "física"?** Las subredes existen solo en la configuración IP de cada equipo. Físicamente todos comparten switches y cables, así que las tramas de capa 2 (ARP, broadcast) llegan a todos. Lo has visto en la captura del troncal.

**¿Qué riesgo tiene compartir capa de enlace?** Tres riesgos principales. *ARP spoofing*: un equipo responde a peticiones ARP con su propia MAC y se coloca en medio de una comunicación ajena (ataque *man in the middle*). *Salto de subred*: un equipo se cambia la IP y entra en otra subred sin pasar por el router ni por su firewall. *Difusión*: los broadcasts de unos afectan al rendimiento de todos.

**Entonces, ¿para qué sirve el subnetting?** Ordena el direccionamiento, limita el alcance de los broadcasts de capa 3 y obliga a que el tráfico entre zonas pase por un router, donde se puede filtrar (práctica 2). Pero solo es seguro si va acompañado de una separación en capa 2: cables distintos o VLANs (práctica 3).

**¿Por qué en sat hacen falta rutas específicas?** Porque sat tiene dos salidas, RL y RDI, y cada una lleva a sitios distintos. Con una sola ruta por defecto el tráfico iría siempre al mismo router y este tendría que reenviarlo al otro.

**¿Por qué los routers necesitan rutas si ya tienen IP en varias redes?** Las redes conectadas las conocen solos. RL no está conectado a la dmz y RDI no lo está a adm ni a dir: para esas necesitan una ruta.

**¿Qué pasa si un host tiene mal la máscara?** Si adm1 se configura como 10.10.10.1/24, creerá que todo 10.10.10.x es vecino: intentará hablar directamente con sat1 por ARP. En este escenario incluso funcionaría (comparten cable), pero se saltaría el router: es un error de configuración que deja un agujero de seguridad.

**¿Por qué se reserva la IP más alta para la puerta de enlace?** Es un convenio: hace que la puerta sea fácil de recordar y deja las direcciones bajas para los hosts. También es habitual usar la primera (.1). Lo importante es que sea coherente en toda la red y que esté documentado.

## Ampliación para la Fase 2: VLSM ajustado

El reparto de la práctica usa /27 para todas las redes pequeñas. La Fase 2 pide que cada subred tenga el tamaño justificado "ni sobredimensionado ni justo". Este ejercicio rehace el plan con VLSM.

### Método

1. Calcula para cada zona los equipos actuales, las puertas de enlace y un margen de crecimiento razonable (por ejemplo, un 30-50 %).
2. Elige el prefijo más pequeño que lo cubra.
3. Ordena las zonas de mayor a menor y asígnalas una detrás de otra. Así cada red queda alineada a su tamaño.
4. Deja el espacio sobrante en bloques grandes, al final, para zonas futuras.

### Plan VLSM propuesto para 10.10.10.0/24

| Zona | Necesarios (equipos + puertas) | Con margen | Red | Hosts útiles | Puerta(s) |
| --- | --- | --- | --- | --- | --- |
| administración | 101 | ~120 | 10.10.10.0/25 | 126 | RL .126 |
| sat | 22 | ~28 | 10.10.10.128/27 | 30 | RL .158, RDI .157 |
| dmz | 11 | ~14 | 10.10.10.160/28 | 14 | RDI .174 |
| dirección | 6 | ~9 | 10.10.10.176/28 | 14 | RL .190 |
| libre | — | — | 10.10.10.192/26 | 62 | Reserva (gestión, invitados...) |

Dirección podría ir en una /29 (6 útiles), pero quedaría llena desde el primer día; con una /28 hay sitio para 8 equipos más. Comparado con el reparto anterior, este plan libera un bloque /26 entero contiguo.

### Ejemplo de justificación (formato de la plantilla de la Fase 2)

> *dmz, 10.10.10.160/28, 14 hosts útiles, 11 necesarios.* Aloja 10 servidores y la puerta de enlace RDI. Una /29 (6 útiles) no basta. Una /27 (30) dejaría 19 direcciones sin uso en una zona expuesta a Internet, donde conviene que el rango sea pequeño y fácil de controlar con el firewall. La /28 deja 3 direcciones de margen.

### Ejercicio

1. Copia `p1-subnetting.clab.yml` como `p1-vlsm.clab.yml` y cambia `name: p1-vlsm`.
2. Añade a cada nodo, en `exec`, la dirección y las rutas del nuevo plan. Recuerda: en sat, la ruta hacia la dmz pasa a ser `10.10.10.160/28` y hacia dirección `10.10.10.176/28`.
3. Despliega y repite la batería de pings. Todo debe responder.
4. Responde: si mañana se añade una red de invitados con 40 equipos, ¿dónde la colocarías y con qué prefijo? (Solución: 10.10.10.192/26, que da 62 útiles para 40 equipos y su puerta).

Para TechFlow seguirás el mismo método con el inventario de zonas de la plantilla: usuarios, servidores, gestión, WiFi de invitados y la sede de Madrid. En la práctica 3 cada una de esas subredes se convertirá en una VLAN.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `Network is unreachable` | El origen no tiene ruta hacia ese destino | Añade la ruta o la ruta por defecto (`ip route`) |
| `Nexthop has invalid gateway` | La puerta de enlace no está en la subred del equipo | Usa la IP del router que pertenece a tu subred |
| El ping sale pero no vuelve | Falta la ruta de vuelta en el destino o en un router intermedio | `traceroute -n` desde ambos extremos |
| `Time to live exceeded` | Bucle de rutas por defecto entre RL y RDI | Normal para destinos que no existen en el escenario |
| `RTNETLINK answers: File exists` | La dirección o la ruta ya estaba puesta | Comprueba con `ip addr` / `ip route`; bórrala con `del` si está mal |
| Has puesto una IP mal | — | `ip addr del 10.10.10.x/yy dev eth0` y vuelve a añadirla |
| Todo se ha perdido | Has destruido el laboratorio | Escribe la configuración en el `exec` del `.clab.yml` |

## Configurar la práctica de una vez (último recurso)

Si has perdido la configuración (por ejemplo, destruiste el laboratorio sin pasar las direcciones al `.clab.yml`) y necesitas volver rápido al punto en que estabas, el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez los comandos de los pasos 4 y 5.

Úsalo solo si no hay otra forma: repite los comandos de este README sin explicarlos, y el porqué de cada dirección y cada ruta está en los pasos.

```bash
cd practicas/p1-subnetting
./configurar-todo.sh        # pasos 4 y 5
./configurar-todo.sh 4      # solo el paso 4: direcciones, sin rutas
```

| Paso | Qué hace el script |
| --- | --- |
| 1 a 3 | Nada: son cálculos |
| 4 | Pone las direcciones de los hosts, de RL y de RDI. Antes borra las que tuviera cada interfaz, así que también corrige una IP mal puesta |
| 5 | Pone las rutas de todos los equipos y lanza la batería de pings del paso 6 |

- Lánzalo desde tu equipo (no dentro de un contenedor), con el laboratorio desplegado. Si en tu equipo `docker` necesita `sudo`, lánzalo con `sudo`.
- Se puede repetir las veces que haga falta: el resultado es siempre el mismo.
- Para no volver a necesitarlo, copia los comandos en el `exec` de cada nodo del `.clab.yml`, como se explica al final del paso 5.
