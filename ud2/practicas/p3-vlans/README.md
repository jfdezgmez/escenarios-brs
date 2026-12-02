# Práctica 3 · VLANs

En esta práctica separarás tres departamentos en VLANs 802.1Q sobre una misma red física, verás las etiquetas en los enlaces troncales y comprobarás que un ataque de inundación MAC no sale de su VLAN.

## Qué vas a aprender

Al terminar sabrás configurar puertos de acceso y troncales 802.1Q, enrutar entre VLANs con un router *on a stick*, identificar las etiquetas VLAN en una captura y explicar por qué las VLAN contienen los ataques de capa 2.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Leer la configuración de puertos access y trunk | Puesta en marcha |
| Configurar subinterfaces VLAN en Mikrotik | Puesta en marcha |
| Distinguir tráfico dentro de una VLAN y entre VLANs | Paso 1 |
| Ver la etiqueta 802.1Q en Wireshark | Paso 2 |
| Comprobar el aislamiento frente a MAC flooding | Paso 3 |
| Filtrar el tráfico entre VLANs, montar la DMZ, crear VLANs nuevas | Ampliación |

**Relación con el proyecto.** El punto 2.2 de la Fase 2 pide segmentar TechFlow en VLANs (mínimo usuarios, servidores/DMZ, WiFi de invitados y gestión), con routing entre VLANs **controlado** y una DMZ que no pueda iniciar tráfico hacia dentro. Es la salvaguarda del riesgo R03 de la Fase 1. La práctica cubre la segmentación; la ampliación cubre el control entre VLANs y la DMZ.

## Conceptos clave

**Dominio de difusión.** Conjunto de equipos que reciben un broadcast de capa 2 (por ejemplo, una petición ARP). Sin VLANs, todos los equipos conectados a los mismos switches forman un único dominio, como viste en la práctica de Subnetting.

**VLAN.** Una red local lógica dentro de la infraestructura física. Cada VLAN es un dominio de difusión separado: un switch nunca reenvía una trama de una VLAN a un puerto de otra. Para pasar de una VLAN a otra hace falta un router.

**Etiqueta 802.1Q.** Cuando una trama viaja entre switches por un enlace compartido, se le inserta una etiqueta de 4 bytes tras las direcciones MAC:

| Campo | Tamaño | Contenido |
| --- | --- | --- |
| TPID | 16 bits | 0x8100: "esta trama lleva etiqueta VLAN" |
| PCP | 3 bits | Prioridad (calidad de servicio) |
| DEI | 1 bit | Puede descartarse ante congestión |
| VID | 12 bits | Número de VLAN: de 1 a 4094 |

**Puerto de acceso (*access*).** Pertenece a una sola VLAN. El equipo conectado envía y recibe tramas normales, sin etiqueta; el switch sabe a qué VLAN pertenecen por el puerto. En Linux se expresa como `PVID` (VLAN asignada a lo que entra sin etiqueta) y `Egress Untagged` (se quita la etiqueta al salir).

**Puerto troncal (*trunk*).** Transporta varias VLANs a la vez, con etiqueta 802.1Q, entre switches o hacia un router. En GNS3 se llamaba tipo `dot1q`.

**VLAN nativa.** La VLAN cuyas tramas viajan sin etiqueta por un troncal. En este laboratorio no se usa: los troncales solo aceptan tramas etiquetadas de las VLAN 10, 20 y 30.

**Router on a stick.** Un solo enlace troncal entre el switch y el router, con una subinterfaz por VLAN (vlan10, vlan20, vlan30). Cada subinterfaz es la puerta de enlace de su VLAN. Todo el tráfico entre VLANs sube al router y vuelve a bajar por el mismo cable, y ahí es donde se puede filtrar.

**Tabla MAC (CAM).** El switch aprende en qué puerto está cada MAC mirando el origen de las tramas que recibe. Si conoce el destino, envía la trama solo por ese puerto. Si no lo conoce, la inunda por todos los puertos de esa VLAN.

**MAC flooding.** Ataque que envía miles de tramas con MAC de origen falsas para llenar la tabla del switch. Un switch con la tabla llena deja de aprender y empieza a inundar el tráfico por todos los puertos de la VLAN, como un hub: el atacante puede ver tráfico ajeno. Las VLAN no impiden el ataque, pero lo encierran en su VLAN. Las contramedidas específicas son *port security* (limitar las MAC por puerto) y la monitorización.

## El escenario

Fichero: `p3-vlans.clab.yml`. Tres switches de planta, un troncal y dos Mikrotik. Los puertos de los switches se llaman igual que en GNS3 (e0, e1, e6, e11...).

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud2/</code> y entra en http://localhost:8000).</div>

```
            sat1 (VLAN30)
              | e11
           Sw-sp (2ª planta)                adm2 (VLAN10) prog2 (VLAN20)
              | e0 trunk                        | e1      | e6
              |                              Sw-pp (1ª planta)
              |                                 | e0 trunk
              e0                                e1
            +--------------- Sw-TRONCAL ----------+
                     e2 |          | e4 trunk
                        |          |
               e0 trunk |      ether2 (vlan10, vlan20, vlan30)
              Sw-pb (planta baja)  MT-LAN
              | e1      | e6       ether3
         adm1 (V10) prog1 (V20)      |  10.255.255.0/30
                                   ether3
                                    MT-WAN --ether4-- internet (192.168.200.1)
                                   ether2
                                     |
                                   Sw-dmz -- www 10.40.0.1
```

### Puertos de los switches

| Switch | Puerto | Modo | VLAN(s) | Conectado a |
| --- | --- | --- | --- | --- |
| Sw-sp | e0 | trunk | 10, 20, 30 | Sw-TRONCAL e0 |
| Sw-sp | e11 | access | 30 | sat1 |
| Sw-sp | e12 | access | 30 | sat-flood (paso 3) |
| Sw-pp | e0 | trunk | 10, 20, 30 | Sw-TRONCAL e1 |
| Sw-pp | e1 | access | 10 | adm2 |
| Sw-pp | e6 | access | 20 | prog2 |
| Sw-pp | e12 | access | 30 | sat3 (paso 3) |
| Sw-pb | e0 | trunk | 10, 20, 30 | Sw-TRONCAL e2 |
| Sw-pb | e1 | access | 10 | adm1 |
| Sw-pb | e6 | access | 20 | prog1 |
| Sw-TRONCAL | e0, e1, e2, e4 | trunk | 10, 20, 30 | Switches de planta y MT-LAN |

Cada switch se configura con una línea del `.clab.yml`. Por ejemplo, Sw-pp: `lab-switch trunk:e0:10,20,30 access:e1:10 access:e6:20 access:e12:30`.

### Direcciones

| Red | VLAN | Rango | Puerta de enlace | Equipos |
| --- | --- | --- | --- | --- |
| adm (administración) | 10 | 10.10.0.0/16 | MT-LAN vlan10 10.10.0.100 | adm1 .1, adm2 .2 |
| prog (programación) | 20 | 10.20.0.0/16 | MT-LAN vlan20 10.20.0.100 | prog1 .1, prog2 .2 |
| sat (servicio técnico) | 30 | 10.30.0.0/16 | MT-LAN vlan30 10.30.0.100 | sat1 .1, sat3 .3, sat-flood .10 |
| dmz | — | 10.40.0.0/16 | MT-WAN ether2 10.40.0.100 | www .1 |
| enlace MT-LAN ↔ MT-WAN | — | 10.255.255.0/30 | .1 MT-LAN, .2 MT-WAN | — |
| Internet | — | 192.168.200.0/24 | internet .1 | MT-WAN ether4 .200 |

### Cambios respecto a la versión en GNS3

| GNS3 | Containerlab |
| --- | --- |
| Hosts VPCS | Contenedores Linux con la misma IP |
| Switches de GNS3 (propiedades del nodo) | Bridges Linux con VLANs (`bridge vlan show`) |
| MT-LAN: trunk en ether1; ether4 a MT-WAN; ether5 config | Trunk en **ether2**; **ether3** a MT-WAN; gestión por ether1 |
| MT-WAN: ether1 dmz, ether2 Internet, ether3 config | **ether2** dmz, **ether4** Internet, ether3 a MT-LAN |
| WebFig en 192.168.122.100 / .200, admin/abc123. | **http://localhost:8100** (MT-LAN) y **http://localhost:8200** (MT-WAN), **admin/admin** |
| debian_sat_flood con `apt install dsniff` | Nodo `sat-flood` con dsniff ya instalado (el laboratorio no tiene Internet) |

Requisito especial: el núcleo de tu equipo debe admitir VLANs en bridges (`vlan_filtering`). Debian y Ubuntu lo traen activado.

## Puesta en marcha y revisión de la configuración

1. Despliega: `cd practicas/p3-vlans && sudo containerlab deploy -t p3-vlans.clab.yml`. Espera 1-2 minutos a que arranquen los dos Mikrotik.
2. Revisa un switch de planta. Es el equivalente de abrir *Node properties* en GNS3:
   ```bash
   docker exec sw-pp bridge vlan show
   ```
   ```
   port              vlan-id
   e0                10
                     20
                     30
   e1                10 PVID Egress Untagged
   e6                20 PVID Egress Untagged
   br0               1 PVID Egress Untagged
   ```
   - `e0` lleva 10, 20 y 30 **sin** `Egress Untagged`: es troncal, las tramas salen etiquetadas.
   - `e1` y `e6` tienen una sola VLAN con `PVID Egress Untagged`: son de acceso. Lo que entra sin etiqueta se asigna a esa VLAN y sale sin etiqueta.
   - `br0` es el propio switch; su VLAN 1 no se usa.
3. Revisa MT-LAN, por CLI (`ssh -p 2100 admin@localhost`, contraseña `admin`) o en WebFig (`http://localhost:8100`, menú *Interfaces → VLAN* e *IP → Addresses*):
   ```
   /interface vlan print
   /ip address print
   ```
   Verás vlan10, vlan20 y vlan30 sobre `ether2`, con VLAN ID 10, 20 y 30, y las direcciones 10.10.0.100/16, 10.20.0.100/16 y 10.30.0.100/16.

**Por qué MT-LAN necesita subinterfaces.** Por `ether2` llegan tramas de tres VLANs mezcladas. Cada subinterfaz VLAN solo recibe las tramas con su etiqueta y, al enviar, pone esa etiqueta. Para el router son tres interfaces distintas en tres redes distintas, aunque compartan cable. Así se configuró:

```
/interface vlan add name=vlan10 vlan-id=10 interface=ether2
/ip address add address=10.10.0.100/16 interface=vlan10
```

## Paso 1: conectividad dentro y entre VLANs

| # | Desde | Comando | Esperado | Qué demuestra |
| --- | --- | --- | --- | --- |
| 1 | adm1 (planta baja) | `ping -c2 10.10.0.2` | Responde adm2 (1ª planta) | Misma VLAN en plantas distintas: viaja por los troncales, sin router |
| 2 | adm1 | `ping -c2 10.20.0.1` | Responde prog1 | Distinta VLAN en el mismo switch: pasa por MT-LAN |
| 3 | adm1 | `traceroute -n 10.20.0.1` | Primer salto 10.10.0.100 | El router on a stick es el camino entre VLANs |
| 4 | adm1 | `traceroute -n 10.10.0.2` | Un solo salto, directo | Dentro de la VLAN no hay router |
| 5 | sat1 | `curl -s http://10.40.0.1` | Página de www | VLAN → MT-LAN → MT-WAN → DMZ |
| 6 | prog2 | `ping -c1 8.8.8.8` | Responde (si tu equipo tiene Internet) | MT-WAN hace NAT hacia Internet |

**Pregunta para pensar.** adm1 y prog1 están en el mismo switch, a un puerto de distancia. ¿Por qué su ping sube hasta MT-LAN y vuelve a bajar? Porque están en VLANs distintas: el switch las trata como dos redes separadas y no reenvía tramas de una a otra. Solo un equipo de capa 3 puede pasar el tráfico, y lo hace porque tiene una pata en cada VLAN.

**Comprobación de capa 2.** Desde adm1, `arping -c2 -I eth0 10.20.0.1` no recibe respuesta: la petición ARP (broadcast) no sale de la VLAN 10. Compara con la práctica de Subnetting, donde un arping así sí respondía.

Observa también que, por ahora, el routing entre VLANs es **libre**: cualquier VLAN llega a cualquier otra. Separar VLANs sin filtrar en el router aísla la capa 2, pero no la capa 3. La ampliación lo corrige.

## Paso 2: capturas en los enlaces

En GNS3 se capturaba con clic derecho sobre el enlace. Aquí tienes dos opciones:

- **VS Code:** árbol de Containerlab → nodo → interfaz → *Capture*.
- **Terminal:** captura en el puerto del switch. La opción `-e` muestra la cabecera Ethernet, que es donde va la etiqueta.
  ```bash
  docker exec sw-troncal tcpdump -e -nni e0
  # con Wireshark:
  docker exec sw-troncal tcpdump -U -nni e0 -w - | wireshark -k -i -
  ```

No pongas filtro de captura en `tcpdump` (por ejemplo `icmp`): en un troncal las tramas llevan etiqueta y un filtro simple puede no coincidir. Si usas Wireshark, filtra después con el filtro de visualización `vlan` o `icmp || arp`.

### Captura 1: troncal Sw-sp ↔ Sw-TRONCAL

Captura en `sw-troncal` puerto `e0` y lanza desde sat1 `ping -c2 10.30.0.100`. Verás líneas como:

```
aa:c1:ab:..:..:.. > aa:c1:ab:..:..:.., ethertype 802.1Q (0x8100), length 102: vlan 30, p 0, ethertype IPv4 (0x0800), 10.30.0.1 > 10.30.0.100: ICMP echo request
```

En Wireshark, despliega la trama: entre *Ethernet II* e *Internet Protocol* aparece la capa **802.1Q Virtual LAN** con `ID: 30`. Esa es la etiqueta.

### Captura 2: enlace de acceso sat1 ↔ Sw-sp

Captura en `sw-sp` puerto `e11` con el mismo ping. La trama **no** lleva etiqueta: el equipo final no sabe que existe una VLAN. El switch pone la etiqueta al entrar el tráfico al troncal y la quita al salir por un puerto de acceso.

### Ejercicio: los otros troncales

Repite el ping de sat1 capturando a la vez en `sw-troncal` e1 (hacia Sw-pp), e2 (hacia Sw-pb) y e4 (hacia MT-LAN). Antes, borra la caché ARP de sat1 (`ip neigh flush all`).

| Enlace | Qué ves | Por qué |
| --- | --- | --- |
| e4 (MT-LAN) | ARP y los ICMP, con `vlan 30` | Es el camino hacia la puerta de enlace |
| e1 (Sw-pp) | Solo la petición ARP, con `vlan 30` | El ARP es broadcast: se inunda por todos los puertos de la VLAN 30. Los ICMP son unicast y el troncal ya sabe que la MAC del router está en e4 |
| e2 (Sw-pb) | También la petición ARP, con `vlan 30` | El troncal permite la VLAN 30 aunque en la planta baja no haya ningún equipo de sat |

La última fila tiene interés práctico: un troncal que transporta VLANs innecesarias reparte broadcasts inútiles y amplía el alcance de un ataque. Se corrige **podando** VLANs (*VLAN pruning*): permite en cada troncal solo las VLANs que hacen falta. Pruébalo en el `.clab.yml`: en sw-troncal cambia `trunk:e2:10,20,30` por `trunk:e2:10,20` y en sw-pb `trunk:e0:10,20,30` por `trunk:e0:10,20`. Vuelve a desplegar y repite la captura en e2: el ARP de la VLAN 30 ya no aparece.

## Paso 3: prueba de MAC flooding

El objetivo no es comprobar si el ataque tiene éxito, sino ver que el tráfico de inundación de una VLAN no llega a las demás.

### 3.1 Añadir el atacante y la víctima

El atacante (`sat-flood`) y un segundo equipo de sat en otra planta (`sat3`) están preparados en el `.clab.yml`, comentados. Modificar la topología es parte del ejercicio:

1. Abre `p3-vlans.clab.yml` y quita el `#` de los nodos `sat-flood` y `sat3` (sección *Prueba de MAC flooding*) y de sus dos enlaces (al final del fichero). Respeta la sangría.
2. Vuelve a desplegar: `sudo containerlab destroy -t p3-vlans.clab.yml --cleanup` y después `deploy`.
3. Comprueba: sat-flood (10.30.0.10) en Sw-sp puerto e12, y sat3 (10.30.0.3) en Sw-pp puerto e12, ambos en la VLAN 30. Desde sat3, `ping -c1 10.30.0.1` debe responder.

sat-flood ya tiene `dsniff` instalado (contiene `macof`). No hace falta `apt install`: los equipos del laboratorio no tienen Internet directo.

### 3.2 Lanzar el ataque y capturar

Prepara capturas en varios enlaces (una terminal o pestaña de VS Code por enlace) y después, en sat-flood:

```bash
macof -i eth0 -n 20
```

`macof` envía tramas con MAC de origen y destino aleatorias. `-n 20` limita a 20 tramas; repítelo cuantas veces necesites.

Mira también cómo crece la tabla MAC del switch:

```bash
docker exec sw-sp bridge fdb show br br0 | grep -vc permanent    # antes y después
```

### 3.3 Qué se ve en cada enlace

| Enlace (dónde capturar) | ¿Aparecen las tramas? | Por qué |
| --- | --- | --- |
| Troncal Sw-sp ↔ Sw-TRONCAL (`sw-troncal` e0) | Sí, con `vlan 30` | El destino es desconocido: Sw-sp la inunda por todos sus puertos de la VLAN 30, troncal incluido |
| sat1 ↔ Sw-sp (`sw-sp` e11) | Sí, sin etiqueta | Puerto de acceso de la VLAN 30 en el mismo switch |
| sat3 ↔ Sw-pp (`sw-pp` e12) | Sí, sin etiqueta | Otro switch, pero misma VLAN: la inundación viaja por los troncales |
| prog2 ↔ Sw-pp (`sw-pp` e6) | **No** | Puerto de la VLAN 20 |
| Otros troncales (`sw-troncal` e1, e2, e4) | Sí, con `vlan 30` | Todos transportan la VLAN 30. MT-LAN las recibe en vlan30 y las descarta |
| adm1, adm2, prog1 | **No** | Puertos de las VLAN 10 y 20 |

La pregunta "¿qué ocurre en los otros troncales?" es la clave: el tráfico de ataque llega a todos los troncales que transportan su VLAN, pero nunca sale por un puerto de otra VLAN. Con la poda de VLANs del paso 2, tampoco llegaría a la planta baja.

**Una diferencia con un switch real.** Un switch físico tiene una tabla MAC limitada (miles de entradas) y, llena, empieza a inundar todo el tráfico. El bridge de Linux admite muchas más entradas, así que 20 tramas no lo saturan. Lo que ves en las capturas es la inundación de destinos desconocidos, que es el mismo mecanismo que aprovecha el ataque y basta para comprobar el aislamiento.

## Cuestiones de la práctica explicadas

**¿Qué diferencia hay entre separar con subredes y separar con VLANs?** Las subredes separan en capa 3 y solo en la configuración de cada equipo. Las VLANs separan en capa 2 dentro de los switches: un equipo no puede ver ni alcanzar por ARP a otro de distinta VLAN, aunque cambie su IP. Para pasar de una a otra hay que atravesar un router, donde se puede filtrar.

**¿Por qué los enlaces entre switches son troncales y los de los equipos son de acceso?** Entre switches viajan varias VLANs por un mismo cable, así que cada trama debe indicar a cuál pertenece (etiqueta). Un equipo final pertenece a una sola VLAN y no necesita saberlo; el switch le pone y le quita la etiqueta.

**¿Qué contiene la etiqueta 802.1Q?** Cuatro bytes: el identificador 0x8100, la prioridad, el bit DEI y el número de VLAN (12 bits, de 1 a 4094).

**¿Por qué MT-LAN tiene una sola interfaz física y tres direcciones?** Es un router *on a stick*: el troncal le entrega las tres VLANs por ether2 y cada subinterfaz VLAN actúa como una interfaz independiente, con la puerta de enlace de su red.

**¿Qué permite hacer un ataque de MAC flooding?** Llenar la tabla MAC del switch para que, sin poder aprender más direcciones, inunde todo el tráfico como un hub. El atacante puede entonces capturar comunicaciones ajenas y preparar ataques de suplantación (*spoofing*) o *man in the middle*. También degrada la red (denegación de servicio).

**¿Qué ocurre con el tráfico de inundación en los otros enlaces troncales?** Circula por todos los troncales que transportan la VLAN 30, etiquetado con ese número, y llega a todos los puertos de acceso de la VLAN 30 de cualquier planta. No llega a ningún puerto de las VLAN 10 y 20.

**Entonces, ¿las VLANs evitan el ataque?** No. Lo **contienen**: el daño se queda en una VLAN. Para evitarlo hacen falta medidas específicas en los switches: limitar las MAC por puerto (*port security*), autenticar los puertos (802.1X, Fase 3) y monitorizar.

**¿Qué inconvenientes tienen las VLANs?** Requieren switches gestionables compatibles con 802.1Q, una administración más cuidadosa y documentación (qué VLAN va en cada puerto). Un error de configuración, como un puerto de acceso en la VLAN equivocada o un troncal con VLANs de más, rompe el aislamiento sin que nadie lo note.

## Ampliación para la Fase 2

Hasta aquí el routing entre VLANs es libre y la DMZ no tiene ninguna protección. La Fase 2 exige lo contrario. Estos ejercicios cubren lo que falta.

### A. Routing entre VLANs controlado (en MT-LAN)

Política de ejemplo. Escríbela antes de configurar: es la tabla que os pide la plantilla.

| Origen | Destino | Permitido |
| --- | --- | --- |
| adm (VLAN 10) | prog y sat | Todo |
| sat (VLAN 30) | adm y prog | Solo SSH (soporte técnico) |
| prog (VLAN 20) | adm y sat | Nada |
| Cualquier VLAN | DMZ e Internet (hacia MT-WAN) | Sí (MT-WAN decide qué entra en la DMZ) |
| Resto entre VLANs | — | Bloqueado |

```
/ip firewall filter
add chain=forward connection-state=established,related action=accept comment="Respuestas"
add chain=forward connection-state=invalid action=drop comment="Invalidas"
add chain=forward in-interface=vlan10 out-interface=vlan20 action=accept comment="adm -> prog"
add chain=forward in-interface=vlan10 out-interface=vlan30 action=accept comment="adm -> sat"
add chain=forward in-interface=vlan30 out-interface=vlan10 protocol=tcp dst-port=22 action=accept comment="sat -> adm SSH"
add chain=forward in-interface=vlan30 out-interface=vlan20 protocol=tcp dst-port=22 action=accept comment="sat -> prog SSH"
add chain=forward out-interface=ether3 action=accept comment="VLANs -> MT-WAN"
add chain=forward action=drop comment="Resto entre VLANs DROP"
```

| Prueba | Comando | Esperado |
| --- | --- | --- |
| adm → prog | en adm1: `ping -c1 10.20.0.1` | Responde |
| prog → adm | en prog1: `ping -c1 -W2 10.10.0.1` | Sin respuesta |
| sat → adm por SSH | en sat1: `nc -zv 10.10.0.1 22` | `succeeded` |
| sat → adm por ping | en sat1: `ping -c1 -W2 10.10.0.1` | Sin respuesta |
| prog → web de la DMZ | en prog1: `curl -s http://10.40.0.1` | Página de www |

### B. DMZ protegida (en MT-WAN)

Requisitos: desde Internet solo se llega a la web de www; desde la LAN se llega a la web de www y a Internet; la DMZ no inicia nada hacia la LAN.

```
/ip firewall nat
add chain=dstnat in-interface=ether4 protocol=tcp dst-port=80,443 action=dst-nat to-addresses=10.40.0.1 comment="Publicar www"
/ip firewall filter
add chain=forward connection-state=established,related action=accept comment="Respuestas"
add chain=forward connection-state=invalid action=drop comment="Invalidas"
add chain=forward in-interface=ether4 out-interface=ether2 protocol=tcp dst-port=80,443 connection-nat-state=dstnat action=accept comment="Internet -> www"
add chain=forward in-interface=ether3 out-interface=ether2 protocol=tcp dst-port=80,443 action=accept comment="LAN -> www"
add chain=forward in-interface=ether3 out-interface=ether4 action=accept comment="LAN -> Internet"
add chain=forward action=drop comment="Resto DROP (incluye DMZ -> LAN)"
```

| Prueba (plantilla de la Fase 2) | Comando | Esperado |
| --- | --- | --- |
| HTTP desde Internet a la web | `docker exec internet curl -s http://192.168.200.200` | Página de www |
| SSH desde Internet a www | `docker exec internet nc -zv -w2 192.168.200.200 22` | Timeout |
| Usuarios → web de la DMZ | en adm1: `curl -s http://10.40.0.1` | Página de www |
| Usuarios → SSH de la DMZ | en adm1: `nc -zv -w2 10.40.0.1 22` | Timeout |
| DMZ → usuarios | en www: `ping -c1 -W2 10.10.0.1` | Sin respuesta |

### C. Nuevas VLANs: invitados y gestión

La Fase 2 pide como mínimo una VLAN de invitados (riesgo R03) y otra de gestión. Ejemplo con la VLAN 50 de invitados (10.50.0.0/16):

1. **Topología.** Añade un nodo `inv1` (`ip addr add 10.50.0.1/16 dev eth0` y ruta por defecto a 10.50.0.100) conectado a `sw-pb:e10`. En sw-pb añade `access:e10:50` y cambia su troncal a `trunk:e0:10,20,30,50`. En sw-troncal añade la VLAN 50 a `e2` y `e4`.
2. **MT-LAN.** `/interface vlan add name=vlan50 vlan-id=50 interface=ether2` y `/ip address add address=10.50.0.100/16 interface=vlan50`.
3. **MT-WAN.** Necesita la ruta de vuelta: `/ip route add dst-address=10.50.0.0/16 gateway=10.255.255.1`.
4. **Aislamiento.** En MT-LAN, por encima de la regla "VLANs -> MT-WAN":
   ```
   add chain=forward in-interface=vlan50 dst-address=10.0.0.0/8 action=drop comment="Invitados: nada interno" place-before=[find comment="VLANs -> MT-WAN"]
   add chain=input in-interface=vlan50 action=drop comment="Invitados: no gestionan el router"
   ```
   Prueba: desde inv1, `ping -c1 -W2 10.10.0.1` no responde y `ping -c1 8.8.8.8` sí.

La **VLAN de gestión** (por ejemplo, la 99) agrupa las direcciones de administración de switches y routers, y solo se permite el acceso a ella desde los equipos de los administradores. En un switch Linux se da una IP al propio switch en esa VLAN así:

```bash
bridge vlan add dev br0 vid 99 self
ip link add link br0 name br0.99 type vlan id 99
ip addr add 10.99.0.11/24 dev br0.99 && ip link set br0.99 up
```

### D. Plantilla de la Fase 2 rellenada con este escenario (fragmento)

| VLAN ID | Nombre | Red asociada | Propósito | Acceso permitido a otras VLANs |
| --- | --- | --- | --- | --- |
| 10 | adm | 10.10.0.0/16 | Administración | prog y sat; DMZ (web) e Internet |
| 20 | prog | 10.20.0.0/16 | Programación | Solo DMZ (web) e Internet |
| 30 | sat | 10.30.0.0/16 | Servicio técnico | SSH a adm y prog; DMZ (web) e Internet |
| 50 | invitados | 10.50.0.0/16 | WiFi de visitantes | Solo Internet |

Recuerda que para TechFlow las redes saldrán de vuestro plan VLSM de la práctica 1, no de estas /16 didácticas.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| `lab-switch ... Operation not supported` al desplegar | El núcleo no admite VLANs en bridges | Usa Debian o Ubuntu con su núcleo estándar |
| Dos equipos de la misma VLAN no se ven entre plantas | La VLAN falta en algún troncal del camino | `bridge vlan show` en cada switch del camino |
| Un equipo no llega a su puerta de enlace | Falta la VLAN en el troncal hacia MT-LAN (e4) o la subinterfaz en MT-LAN | `bridge vlan show dev e4` y `/interface vlan print` |
| Ping entre VLANs falla tras poner el firewall | Falta la regla `established,related` o el orden es incorrecto | `/ip firewall filter print stats` y revisa contadores |
| WebFig de un Mikrotik no responde | Arrancando, o un `drop` en `input` por encima de la regla GESTION | Espera; mueve la regla con `/ip firewall filter move` |
| Al descomentar sat-flood falla el despliegue | Sangría incorrecta en el YAML | Los nodos van con 4 espacios y sus propiedades con 6 |
| En la captura del troncal no aparece `vlan` | Estás capturando en un puerto de acceso | Los puertos e0 de planta y e0/e1/e2/e4 del troncal son los troncales |

## Configurar la práctica de una vez (último recurso)

En esta práctica no hay nada que volver a configurar con comandos, así que no tiene script `configurar-todo.sh`. Las VLANs de los switches, los dos Mikrotik y las direcciones de los hosts vienen en `p3-vlans.clab.yml` y en `configs/`, y se aplican solas en cada despliegue. Los pasos son pruebas y capturas.

Lo único que cambias a mano son los ficheros de la práctica: la poda de VLANs del paso 2 y los nodos `sat-flood` y `sat3` del paso 3. Esos cambios se quedan en el `.clab.yml` aunque destruyas el laboratorio. Si lo has estropeado:

```bash
cd practicas/p3-vlans
git diff p3-vlans.clab.yml        # qué has cambiado
git checkout p3-vlans.clab.yml    # vuelve a dejarlo como estaba
```
