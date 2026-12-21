# Práctica 2 · Firewall

En esta práctica protegerás una red con tres zonas internas, una DMZ y salida a Internet usando iptables en Linux y el firewall de RouterOS en Mikrotik, con política "denegar todo salvo lo permitido".

## Qué vas a aprender

Al terminar sabrás escribir, ordenar, probar y guardar reglas de firewall con iptables en hosts y routers Linux, traducirlas al firewall de RouterOS y explicar por qué una DMZ no debe poder iniciar conexiones hacia la red interna.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Política por defecto DROP y principio de mínimo privilegio | Todos los pasos |
| Filtrado con estado (`conntrack`) | Pasos 1 a 4 |
| Firewall de puerta de enlace (cadena FORWARD) y antispoofing | Pasos 1 y 2 |
| Aislamiento de la DMZ | Paso 2 |
| Firewall de host (INPUT/OUTPUT) | Paso 3 |
| Firewall, NAT de destino y registro en Mikrotik | Paso 4 |
| Persistencia de reglas | Paso 5 |
| nftables como alternativa moderna | Ampliación |

**Relación con el proyecto.** El punto 2.3 de la Fase 2 os pide situar el firewall, usar *deny-by-default*, escribir las reglas en iptables o nftables, probarlas y justificar cada una por el riesgo que mitiga. Las pruebas de la plantilla (HTTPS desde Internet al servidor web permitido, SSH bloqueado, DMZ sin acceso a la red interna) se hacen todas en este escenario.

## Conceptos clave

**Netfilter e iptables.** Netfilter es el sistema de filtrado del núcleo Linux. `iptables` es la herramienta clásica para darle reglas (en Debian actual, por debajo usa nftables; ver la ampliación).

**Las tres cadenas de la tabla `filter`.** Cada paquete pasa por una sola de ellas, según su origen y destino:

```
                         +-------------------+
  entra --> [routing] -->|  INPUT  (para mí)  |--> proceso local (sshd, nginx...)
               |         +-------------------+                 |
               |                                               v
               |         +-------------------+        +-------------------+
               +-------->| FORWARD (de paso) |------->| OUTPUT (desde mí) |--> sale
                         +-------------------+        +-------------------+
```

- **INPUT:** paquetes cuyo destino es el propio equipo.
- **OUTPUT:** paquetes que genera el propio equipo.
- **FORWARD:** paquetes que el equipo reenvía de una interfaz a otra. Solo existe tráfico aquí en los routers.

Por eso en un **host** se filtra con INPUT y OUTPUT, y en una **puerta de enlace** sobre todo con FORWARD. Las reglas INPUT de un router protegen al propio router, no a la red.

**Política por defecto.** Lo que se hace con un paquete que no coincide con ninguna regla. Con `-P INPUT DROP` todo lo no permitido se descarta: es el principio de **mínimo privilegio** (*deny by default*). Si te olvidas de algo, falla cerrado, no abierto.

**Orden de las reglas.** Se evalúan de arriba abajo y gana la primera que coincide. `-A` añade al final y `-I` inserta al principio. Una regla `ACCEPT` colocada después de un `DROP` que ya coincide nunca se aplica.

**Filtrado con estado.** El módulo `conntrack` recuerda las conexiones. Estados útiles: `NEW` (primer paquete de una conexión), `ESTABLISHED` (paquetes de una conexión ya vista en ambos sentidos), `RELATED` (conexiones asociadas, como errores ICMP), `INVALID`. Con una regla temprana `ESTABLISHED,RELATED -j ACCEPT` solo hay que escribir reglas para el primer paquete (`NEW`) en el sentido permitido: las respuestas pasan solas, y en el sentido contrario no se puede abrir ninguna conexión.

**Elementos de una regla.**

| Opción | Significado | Ejemplo |
| --- | --- | --- |
| `-i` / `-o` | Interfaz de entrada / salida | `-i eth0 -o eth1` |
| `-s` / `-d` | Dirección o red de origen / destino | `-s 192.168.110.0/24` |
| `-p` | Protocolo | `-p tcp`, `-p udp`, `-p icmp` |
| `--dport` | Puerto de destino | `--dport 22` |
| `-m multiport --dports` | Varios puertos | `--dports 80,443` |
| `-m conntrack --ctstate` | Estado de conexión | `--ctstate NEW` |
| `-j` | Acción | `ACCEPT`, `DROP`, `REJECT`, `LOG` |

**DROP frente a REJECT.** `DROP` descarta en silencio: el origen espera hasta agotar el tiempo. `REJECT` contesta con un error. DROP da menos información a un atacante; REJECT facilita el diagnóstico.

**Antispoofing con interfaz y red.** Si una regla dice `-i eth0 -s 192.168.110.0/24`, solo acepta paquetes de esa red **llegados por la interfaz donde está esa red**. Un equipo de otra zona que falsifique una IP de administración entraría por otra interfaz y no coincidiría.

**DMZ (zona desmilitarizada).** Zona para los servidores accesibles desde Internet. Se separa de la red interna para que, si un servidor es comprometido, el atacante no pueda abrir conexiones hacia dentro. La regla de oro: **la red interna puede iniciar conexiones hacia la DMZ, la DMZ no puede iniciarlas hacia la red interna**.

**Firewall de RouterOS.** Usa la misma lógica: cadenas `input`, `forward` y `output`, estados de conexión, orden de arriba abajo y acciones `accept`, `drop`, `log`. Cambia la sintaxis.

## El escenario

Fichero: `p2-firewall.clab.yml`. Todas las IPs, rutas y el NAT de salida ya están configurados; tú añades el firewall.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud2/</code> y entra en http://localhost:8000).</div>

```
 adm1 .111  adm2 .112           dir1 .112            sat1 .113  sat2 .114
      \      /                     |                      \      /
       sw-adm                    sw-dir                    sw-sat ------------+
          |                        |                         |                |
       eth0 .201 ------------- RL (.201) ------------- eth2 .201         eth0 .202
       (adm 192.168.110.0/24)  eth1 (dir 192.168.111.0/24)  (sat 192.168.112.0/24)
                                                                            RDI (.202)
                                                                          eth1 .202
                                                                              |
                                    www .121 ---- sw-dmz ---------------------+
                                                    |      (DMZ 192.168.120.0/24)
                                              ether2 .203
                                               RDE (Mikrotik)
                                              ether3 .203
                                                    |      (EXT 192.168.200.0/24)
                                              internet .1 ---> Internet real (NAT)
```

| Equipo | Tipo | Interfaces e IPs | Puerta / rutas |
| --- | --- | --- | --- |
| adm1, adm2 | Host | eth0 192.168.110.111 / .112 | RL .201 |
| dir1 | Host | eth0 192.168.111.112 | RL .201 |
| sat1, sat2 | Host | eth0 192.168.112.113 / .114 | adm y dir por RL .201; resto por RDI .202 |
| www | Servidor web (80 y 443) | eth0 192.168.120.121 | redes internas por RDI .202; resto por RDE .203 |
| RL | Router Linux | eth0 adm .201, eth1 dir .201, eth2 sat .201 | por defecto RDI 192.168.112.202 |
| RDI | Router Linux | eth0 sat .202, eth1 dmz .202 | internas por RL; por defecto RDE 192.168.120.203 |
| RDE | Mikrotik | ether2 dmz .203, ether3 ext 192.168.200.203 | internas por RDI; por defecto 192.168.200.1; NAT en ether3 |
| internet | Operador | 192.168.200.1 | Sale a Internet con NAT |

### Cambios respecto a la versión en GNS3

| GNS3 | Containerlab | Motivo |
| --- | --- | --- |
| adm2 y sat2 eran VPCS | Son contenedores Linux | Sirven igual para probar; no les pondrás reglas |
| Un switch troncal común | Cada red tiene su switch hasta RL | Las reglas con `-i eth0 -s ...` solo protegen si cada red llega por su propio cable |
| RDE: ether1 dmz, ether2 config, ether3 NAT | ether1 **gestión**, ether2 dmz, ether3 Internet | Containerlab reserva ether1 |
| WebFig en http://192.168.122.203, admin/abc123. | **http://localhost:8203**, **admin/admin** (CLI: `ssh -p 2203 admin@localhost`) | Containerlab publica WebFig y SSH de RDE en tu equipo (`ports:` del `.clab.yml`) |
| Nube NAT con DHCP | Nodo `internet` con IP fija 192.168.200.1 | Direcciones predecibles |

En RDE ya existe una regla `GESTION Containerlab - no borrar` que acepta todo lo que entra por ether1. Déjala siempre la primera de `input`: si un `drop` queda por encima, perderás el WebFig.

## Puesta en marcha y prueba inicial

Requisitos: imagen de Mikrotik `bastionado/routeros:7` construida y virtualización disponible (`/dev/kvm`). Ver [Trabajar con Containerlab](../../docs/containerlab.md).

1. Despliega: `cd practicas/p2-firewall && sudo containerlab deploy -t p2-firewall.clab.yml`.
2. Espera 1-2 minutos a que arranque RDE. Está listo cuando `ssh -p 2203 admin@localhost` (contraseña `admin`) muestra el prompt `[admin@RDE] >`, o cuando abre `http://localhost:8203`.
3. **Antes de poner ninguna regla**, comprueba que todo funciona. Así, si algo falla después, sabrás que es culpa de una regla y no de la red:

| Desde | Comando | Esperado |
| --- | --- | --- |
| adm1 | `ping -c1 192.168.111.112` | Responde dir1 |
| adm1 | `curl -s http://192.168.120.121` | Página "Esto es un test www" |
| adm1 | `dig +short google.es` | Una IP (necesita Internet en tu equipo) |
| www | `ping -c1 192.168.110.111` | Responde adm1: la DMZ llega a la red interna |
| adm1 | `nc -zv 192.168.120.121 22` | `succeeded`: el SSH de www está abierto a todos |

Las dos últimas filas son justo lo que el firewall debe impedir.

### Orden de trabajo recomendado

Empieza por las puertas de enlace (RL, RDI, RDE) y deja los hosts para el final. Las reglas de host bloquean el ping saliente (OUTPUT solo permite web y DNS), y sin ping es más difícil comprobar las puertas.

### Trabajar con ficheros de reglas

Escribe las reglas de cada equipo en un fichero y ejecútalo, en vez de teclearlas una a una. Si te equivocas, corriges el fichero y lo vuelves a lanzar: empieza con `iptables -F` y deja siempre el mismo resultado.

```bash
docker exec -it rl bash
nano /root/fw.sh        # pega las reglas
bash /root/fw.sh
iptables -L -v -n --line-numbers   # comprueba el resultado y los contadores
```

La columna `pkts` de `iptables -L -v` cuenta los paquetes que han coincidido con cada regla. Es la mejor forma de saber qué regla está actuando.

## Paso 1: la puerta RL

RL une las tres redes internas: administración (`eth0`), dirección (`eth1`) y sat (`eth2`). Por `eth2` sale también todo lo que va hacia RDI, la DMZ e Internet.

**Requisitos.** Políticas DROP; las tres redes internas se comunican entre sí; hacia fuera solo DNS a 8.8.8.8/8.8.4.4, web (80/443) y ping; ping a RL desde la red interna; SSH a RL solo desde adm1.

```bash
# 1. Limpieza: borra reglas (-F), cadenas propias (-X), contadores (-Z) y NAT
iptables -F; iptables -X; iptables -Z; iptables -t nat -F

# 2. Políticas por defecto: todo lo no permitido se descarta
iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -P OUTPUT DROP

# 3. Bucle local: muchos programas hablan consigo mismos por 127.0.0.1
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT

# 4. Estado: las respuestas de conexiones ya permitidas pasan siempre
iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A INPUT   -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT  -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# 5. Tráfico entre redes internas (cada sentido es una regla)
iptables -A FORWARD -i eth0 -s 192.168.110.0/24 -o eth1 -d 192.168.111.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth1 -s 192.168.111.0/24 -o eth0 -d 192.168.110.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth0 -s 192.168.110.0/24 -o eth2 -d 192.168.112.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth2 -s 192.168.112.0/24 -o eth0 -d 192.168.110.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth1 -s 192.168.111.0/24 -o eth2 -d 192.168.112.0/24 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth2 -s 192.168.112.0/24 -o eth1 -d 192.168.111.0/24 -m conntrack --ctstate NEW -j ACCEPT

# 6. Hacia fuera (por eth2, camino de RDI): DNS público, web y ping
iptables -A FORWARD -p udp -o eth2 -d 8.8.8.8 --dport 53 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -p udp -o eth2 -d 8.8.4.4 --dport 53 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -p tcp -o eth2 -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -p icmp --icmp-type echo-request -o eth2 -m conntrack --ctstate NEW -j ACCEPT

# 7. Gestión del propio RL
iptables -A INPUT -p icmp --icmp-type echo-request -s 192.168.0.0/16 -j ACCEPT
iptables -A INPUT -p tcp -i eth0 -s 192.168.110.111 --dport 22 -m conntrack --ctstate NEW -j ACCEPT
```

**Qué hace cada bloque y por qué.**

1. **Limpieza.** Garantiza que el fichero produce siempre el mismo resultado aunque lo lances varias veces.
2. **Políticas DROP.** Mínimo privilegio. Ojo: con OUTPUT en DROP, el propio RL no puede iniciar nada (ni un `ping` desde RL). Solo responde.
3. **Bucle local.** Sin estas reglas fallarían servicios internos del sistema.
4. **Estado.** Van las primeras porque la mayoría de paquetes son respuestas: se aceptan en la primera comprobación (mejor rendimiento) y no hay que escribir reglas "de vuelta".
5. **Entre redes internas.** Cada regla fija interfaz de entrada, red de origen, interfaz de salida y red de destino. Es la defensa antispoofing: un paquete con origen 192.168.110.x que entre por `eth2` no coincide con nada y se descarta. Solo se permite `NEW`: la respuesta ya la cubre el bloque 4.
6. **Hacia fuera.** No hay `-i` ni `-s`: vale para cualquier red interna, incluida sat (que entra y sale por `eth2` cuando va hacia RDI). El ping saliente se limita a `echo-request` en estado `NEW`.
7. **Gestión.** El ping a RL se permite desde cualquier red 192.168.x.x. El SSH, solo desde adm1 y entrando por `eth0`: si alguien de otra red se pone la IP 192.168.110.111, entraría por otra interfaz y no coincidiría.

**Pruebas de RL** (desde adm1, sin reglas de host todavía):

| Prueba | Comando | Esperado |
| --- | --- | --- |
| eth0 → eth1 | `ping -c1 192.168.111.112` | Responde dir1 |
| eth0 → eth2 | `ping -c1 192.168.112.113` | Responde sat1 |
| DNS saliente | `dig +short google.es` | Una IP |
| Web saliente | `wget -qO- http://google.es \| head -1` | HTML de Google |
| SSH a RL desde adm1 | `nc -zv 192.168.110.201 22` | `succeeded` |
| SSH a RL desde adm2 | `nc -zv -w2 192.168.110.201 22` (en adm2) | Sin respuesta (timeout) |
| eth1 → eth2 | `ping -c1 192.168.112.113` (en dir1) | Responde sat1 |

## Paso 2: la puerta RDI y el aislamiento de la DMZ

RDI separa la red interna (`eth0`, hacia sat y RL) de la DMZ (`eth1`, donde están www y RDE). Todo lo que va a Internet atraviesa la DMZ hasta RDE.

```bash
iptables -F; iptables -X; iptables -Z; iptables -t nat -F
iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -P OUTPUT DROP
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT
iptables -A FORWARD -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A INPUT   -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT  -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT

# Red interna -> servidor www, solo web
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -d 192.168.120.121 -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
# Red interna -> Internet atravesando la DMZ: DNS público, web y ping
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -p udp -d 8.8.8.8 --dport 53 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -p udp -d 8.8.4.4 --dport 53 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
iptables -A FORWARD -i eth0 -s 192.168.0.0/16 -o eth1 -p icmp --icmp-type echo-request -m conntrack --ctstate NEW -j ACCEPT

# Gestión del propio RDI
iptables -A INPUT -p icmp --icmp-type echo-request -i eth0 -s 192.168.112.0/24 -j ACCEPT
iptables -A INPUT -p tcp -i eth0 -s 192.168.110.111 --dport 22 -m conntrack --ctstate NEW -j ACCEPT
```

**Lo más importante es lo que no está.** No hay ninguna regla `FORWARD` con `-i eth1 ... --ctstate NEW`. Ningún equipo de la DMZ puede abrir una conexión hacia la red interna: lo descarta la política DROP. Las respuestas de www a peticiones hechas desde dentro sí pasan, porque son `ESTABLISHED`. Así, si www es comprometido, el atacante queda encerrado en la DMZ.

**Detalles de las reglas.**

- **Acceso a www solo por 80 y 443.** Los usuarios internos no pueden usar otros puertos del servidor (por ejemplo SSH) ni escanear el resto de la DMZ.
- **`-s 192.168.0.0/16`.** Engloba 110, 111 y 112 en una sola regla. Combinado con `-i eth0` solo acepta esas redes si llegan por el lado interno.
- **Ping a RDI solo desde sat** (la red directamente conectada) y **SSH solo desde adm1** por `eth0`, como en RL.
- **Regla de www y regla general de web.** La segunda (cualquier destino por 80/443) ya incluye a www. La primera no sobra: documenta la intención y seguiría valiendo si un día se restringe la navegación.

**Pruebas de RDI.**

| Desde | Prueba | Comando | Esperado |
| --- | --- | --- | --- |
| adm1 | Web en www | `curl -s http://192.168.120.121` y `curl -sk https://192.168.120.121` | Página de prueba |
| adm1 | SSH en www | `nc -zv -w2 192.168.120.121 22` | Timeout: puerto no permitido |
| adm1 | Ping a www | `ping -c1 192.168.120.121` | Responde (regla de ping saliente) |
| sat1 | Ping a RDI | `ping -c1 192.168.112.202` | Responde |
| dir1 | Ping a RDI | `ping -c1 192.168.112.202` | Sin respuesta (ver nota bajo la tabla) |
| www | Ping a adm1 | `ping -c1 -W2 192.168.110.111` | Sin respuesta: la DMZ no inicia conexiones hacia dentro |
| www | SSH a sat1 | `nc -zv -w2 192.168.112.113 22` | Timeout |

Revisa la quinta fila con atención: la regla de ping a RDI exige origen 192.168.112.0/24, así que el ping de dir1 (192.168.111.112) **no** responde. Es un buen ejemplo de cómo leer una regla: acierta el resultado antes de probarlo.

Mira los contadores con `iptables -L FORWARD -v -n --line-numbers` después de las pruebas: verás qué reglas han actuado.

## Paso 3: reglas de los hosts

El firewall de host protege a cada equipo aunque el atacante ya esté dentro de su red (por ejemplo, otro equipo de la misma LAN). Se aplica en adm1, dir1, sat1 y www. adm2 y sat2 se quedan sin reglas: se usan como equipos de prueba.

**Requisitos.** Políticas DROP; tráfico local permitido; ESTABLISHED/RELATED permitido; salida NEW solo para web y DNS a 8.8.8.8/8.8.4.4; SSH entrante solo desde la red sat; en www, además, web entrante.

Guarda esto en tu equipo como `fw-host.sh`:

```bash
iptables -F; iptables -X; iptables -Z
iptables -P OUTPUT DROP
iptables -P INPUT DROP
iptables -P FORWARD DROP
# Tráfico local
iptables -A INPUT  -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT
# Conexiones ya establecidas
iptables -A INPUT  -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m conntrack --ctstate ESTABLISHED,RELATED -j ACCEPT
# Salida: web y DNS público
iptables -A OUTPUT -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
iptables -A OUTPUT -p udp --dport 53 -d 8.8.8.8 -j ACCEPT
iptables -A OUTPUT -p udp --dport 53 -d 8.8.4.4 -j ACCEPT
# Entrada: SSH solo desde la red sat
iptables -A INPUT -p tcp --dport 22 -s 192.168.112.0/24 -m conntrack --ctstate NEW -j ACCEPT
```

Y aplícalo a los cuatro hosts desde tu equipo:

```bash
for h in adm1 dir1 sat1 www; do
  docker exec -i $h sh -c 'cat > /root/fw-host.sh' < fw-host.sh
  docker exec $h bash /root/fw-host.sh
done
# Solo en www: el servicio web debe aceptar conexiones
docker exec www iptables -A INPUT -p tcp -m multiport --dports 80,443 -m conntrack --ctstate NEW -j ACCEPT
```

(El fichero se copia con `docker exec -i ... cat >` porque `docker cp` hacia un contenedor falla con Docker rootless, como en los equipos del instituto: `failed to Lchown`.)

**Por qué cada regla.**

- **FORWARD en DROP en un host.** Un host no debe reenviar nada. Si alguien activa el reenvío, el firewall sigue impidiéndolo.
- **OUTPUT en DROP.** Limita lo que puede hacer un programa malicioso que se ejecute en el equipo: no podrá conectar con un servidor de control por un puerto cualquiera ni usar un DNS propio.
- **DNS solo a 8.8.8.8 y 8.8.4.4.** Evita que se use otro servidor DNS (para saltarse filtros o sacar información escondida en consultas DNS). La regla no lleva `NEW`, pero el efecto es el mismo: la respuesta la cubre ESTABLISHED.
- **SSH desde sat.** El servicio técnico administra los equipos; nadie más puede conectarse por SSH.

**Una incoherencia del enunciado.** sat1 también recibe estas reglas, y su OUTPUT no permite iniciar conexiones SSH. Resultado: sat1 no puede administrar a nadie por SSH; solo sat2 (sin reglas) puede. Si quieres que sat1 sí pueda, añade en sat1:

```bash
iptables -A OUTPUT -p tcp --dport 22 -d 192.168.0.0/16 -m conntrack --ctstate NEW -j ACCEPT
```

Cuando un requisito habla de "entrada a A desde B", revisa también la "salida de B hacia A".

**Pruebas de hosts** (desde adm1, dir1 o sat1):

| Prueba | Comando | Esperado y por qué |
| --- | --- | --- |
| DNS autorizado | `dig google.es` | Respuesta con IP: UDP 53 a 8.8.8.8 permitido |
| DNS no autorizado | `dig @4.4.4.4 google.es` | `connection timed out`: destino 4.4.4.4 no permitido |
| Web | `wget -qO- http://google.es \| head -1` | HTML: TCP 80 permitido |
| SMTP | `openssl s_client -connect smtp.gmail.com:25 -starttls smtp` | Se queda esperando: TCP 25 no permitido |
| Ping | `ping -c1 google.es` | `0 received` (según la versión de ping, también `sendmsg: Operation not permitted`): el propio OUTPUT descarta el ICMP |
| SSH desde sat2 a adm1 | `ssh root@192.168.110.111` (en sat2; clave `abc123.`) | Pide contraseña: permitido |
| SSH desde adm2 a dir1 | `nc -zv -w2 192.168.111.112 22` (en adm2) | Timeout: origen no es sat |
| Web en www desde adm2 | `curl -s http://192.168.120.121` | Página de prueba |

En las tres pruebas bloqueadas el paquete no llega a salir del equipo: lo descarta su propio OUTPUT. Comprueba con `iptables -L OUTPUT -v -n` que el contador de la política DROP sube con cada intento.

## Paso 4: RDE (Mikrotik)

RDE es el router perimetral: une la DMZ (`ether2`) con Internet (`ether3`) y hace NAT de salida.

**Requisitos.** Permitir desde las redes internas (adm, dir, sat) la web saliente en estado NEW y el DNS a 8.8.8.8/8.8.4.4; permitir ESTABLISHED y RELATED; permitir DNS entrante por ether3 desde 8.8.8.8/8.8.4.4; permitir tráfico entrante por ether3 hacia la web de www.

### Cómo entrar

- **WebFig:** `http://localhost:8203`, usuario `admin`, contraseña `admin`. Menú *IP → Firewall*, pestaña *Filter Rules*, botón *New* (en versiones antiguas, *Add New*).
- **CLI:** `ssh -p 2203 admin@localhost` desde tu equipo. Puedes pegar los bloques de abajo tal cual.

La semántica es la misma que en iptables: cadena (*Chain*), condiciones (direcciones, protocolo, puertos, interfaces, *Connection State*), acción (*Action*) y comentario. Las reglas se evalúan de arriba abajo; en WebFig puedes arrastrarlas para cambiar el orden.

### Solución por CLI

```
# Listas de direcciones: una regla sirve para varias redes
/ip firewall address-list
add list=redes-internas address=192.168.110.0/24
add list=redes-internas address=192.168.111.0/24
add list=redes-internas address=192.168.112.0/24
add list=dns-publicos address=8.8.8.8
add list=dns-publicos address=8.8.4.4

# Publicar www: lo que llega a la IP pública de RDE por 80/443 se envía a www
/ip firewall nat
add chain=dstnat in-interface=ether3 protocol=tcp dst-port=80,443 action=dst-nat to-addresses=192.168.120.121 comment="Publicar www"

/ip firewall filter
add chain=forward connection-state=established,related action=accept comment="TRAFICO ESTABLISHED RELATED"
add chain=forward src-address-list=redes-internas out-interface=ether3 protocol=tcp dst-port=80,443 connection-state=new action=accept comment="Internas -> web"
add chain=forward src-address-list=redes-internas out-interface=ether3 protocol=udp dst-port=53 dst-address-list=dns-publicos connection-state=new action=accept comment="Internas -> DNS publicos"
add chain=forward in-interface=ether3 dst-address=192.168.120.121 protocol=tcp dst-port=80,443 connection-state=new connection-nat-state=dstnat action=accept comment="Internet -> www"
add chain=forward action=drop comment="POLITICA forward DROP"
add chain=input connection-state=established,related action=accept comment="input ESTABLISHED RELATED"
add chain=input in-interface=ether3 protocol=udp src-port=53 src-address-list=dns-publicos action=accept comment="DNS entrante desde DNS publicos"
add chain=input action=drop comment="POLITICA input DROP"
```

Compruébalo con `/ip firewall filter print`. La regla `GESTION Containerlab - no borrar` debe seguir la primera.

### Explicación

- **No hay "política" en RouterOS.** El equivalente de `-P DROP` es una regla final `action=drop` en cada cadena. Todas las demás deben quedar por encima; por eso se añaden en este orden.
- **El acceso desde Internet a www necesita NAT de destino.** www tiene una IP privada (192.168.120.121), que no existe en Internet. Desde fuera se conecta a la IP de RDE (192.168.200.203) y la regla `dst-nat` reescribe el destino. La regla de filtro posterior acepta solo conexiones que hayan pasado por ese NAT (`connection-nat-state=dstnat`) y vayan a www por 80/443. El requisito habla de "tráfico entrante hacia www" pero sin el NAT la regla nunca coincidiría.
- **El DNS entrante desde 8.8.8.8 es redundante.** Las respuestas a consultas hechas desde dentro ya son ESTABLISHED. La regla solo tendría efecto sin filtrado con estado. Se deja para cumplir el enunciado, en `input`, para las consultas del propio RDE.
- **No hay regla para ICMP.** Un ping desde la red interna a Internet se para en RDE, aunque RL y RDI lo dejen pasar. Es coherente con los hosts, que tampoco pueden hacer ping hacia fuera. Si quieres permitirlo, añade una regla `protocol=icmp icmp-options=8:0` antes del drop.
- **Cuidado en WebFig con los campos vacíos.** Si despliegas un campo (la flecha) y lo dejas vacío o marcas el `!` (negación), la regla cambia de significado. Revisa cada regla en la lista y en la vista de detalle: campos como *Connection State* no aparecen en la lista pero sí actúan.

### Pruebas desde Internet

El nodo `internet` hace de equipo externo (192.168.200.1):

| Prueba | Comando | Esperado |
| --- | --- | --- |
| HTTP a la web publicada | `docker exec internet curl -s http://192.168.200.203` | Página de www |
| HTTPS a la web publicada | `docker exec internet curl -sk https://192.168.200.203` | Página de www |
| SSH a RDE desde Internet | `docker exec internet nc -zv -w2 192.168.200.203 22` | Timeout |
| Acceso directo a la IP privada | `docker exec internet curl -s -m3 http://192.168.120.121` | Timeout: no hay ruta en Internet hacia una IP privada |

### Ejercicio de log

```
/ip firewall filter add chain=forward action=log log-prefix="IPTABLES_FORWARD" place-before=0 comment="LOG forward"
/system logging add topics=firewall action=disk
/log print where topics~"firewall"
```

- `action=log` no decide nada: registra el paquete y deja que lo evalúen las reglas siguientes. Por eso se coloca arriba del todo (`place-before=0`): si fuera la última, solo vería lo que nadie ha aceptado antes.
- Por defecto el registro está en memoria y se pierde al reiniciar; `action=disk` lo guarda en disco.
- Registrar todo el tráfico satura el log. Una alternativa más útil: cambia la regla final `POLITICA forward DROP` por dos, una `action=log log-prefix="FWD-DROP"` y otra `action=drop`, para registrar solo lo que se bloquea. Te servirá como evidencia en la Fase 2.

## Paso 5: persistencia de las reglas

Las reglas de iptables viven en memoria: se pierden al reiniciar el equipo o al destruir el laboratorio.

**En los nodos Linux.** El paquete `iptables-persistent` ya está instalado. Para guardar las reglas actuales:

```bash
iptables-save > /etc/iptables/rules.v4
```

En este laboratorio, la carpeta `/etc/iptables` de adm1, dir1, sat1, www, RL y RDI está montada en `persist/<nodo>/` dentro de esta carpeta. El fichero sobrevive al `destroy` y, al volver a desplegar, el arranque del nodo lo carga solo (en el log del nodo verás `[lab] reglas iptables restauradas`).

Para volver a empezar sin reglas, borra el fichero: `rm persist/rl/rules.v4` (desde tu equipo) y vuelve a desplegar.

`iptables-save` también es la mejor forma de **documentar** el firewall: su salida es el listado exacto de reglas, en el formato que se puede volver a cargar con `iptables-restore`.

**En el Mikrotik.** RouterOS guarda la configuración en su disco, pero ese disco se borra al destruir el laboratorio. Dos opciones:

1. Copiar la configuración: `/ip firewall export` muestra las reglas como comandos. Pégalas en un fichero de tu equipo.
2. Hacerla permanente en el escenario: añade esos comandos al final de `configs/rde.rsc`. Se aplicarán en cada despliegue.

## Paso 6: batería de pruebas completa

Con todas las reglas puestas (RL, RDI, RDE y hosts), lanza estas pruebas. Cada una atraviesa al menos una puerta, así que comprueba varias reglas a la vez. Usa adm2 y sat2 como origen cuando necesites ping, porque no tienen reglas de host.

| # | Desde | Comando | Esperado | Reglas que intervienen |
| --- | --- | --- | --- | --- |
| 1 | adm2 | `ping -c1 8.8.8.8` | Sin respuesta | RL y RDI lo dejan pasar; RDE no permite ICMP |
| 2 | adm1 | `dig google.es` | IP de google.es | Host (OUTPUT 53), RL, RDI, RDE (DNS públicos), NAT |
| 3 | adm1 | `dig @1.1.1.1 google.es` | Timeout | OUTPUT del host; RDE también lo bloquearía |
| 4 | dir1 | `wget -qO- http://example.com` | HTML | Host, RL, RDI y RDE (web saliente) |
| 5 | adm2 | `curl -s http://192.168.120.121` | Página de www | RL y RDI (web a www), INPUT de www |
| 6 | adm2 | `nc -zv -w2 192.168.120.121 22` | Timeout | RDI: solo 80/443 hacia www |
| 7 | www | `curl -s -m3 http://192.168.110.111` | Timeout | RDI: la DMZ no inicia conexiones hacia dentro |
| 8 | internet | `curl -s http://192.168.200.203` | Página de www | DNAT y forward de RDE, INPUT de www |
| 9 | internet | `nc -zv -w2 192.168.200.203 22` | Timeout | input de RDE |
| 10 | sat2 | `ssh root@192.168.111.112` | Pide contraseña | RL (sat → dir), INPUT de dir1 |
| 11 | adm1 | `ssh root@192.168.110.201` | Timeout | OUTPUT de adm1 no permite SSH saliente |

La prueba 11 merece una reflexión: RL permite SSH desde adm1, pero adm1 no puede iniciarlo porque sus reglas de host no lo permiten. Para que el administrador pueda gestionar RL hay que abrir también la salida en su equipo:

```bash
iptables -A OUTPUT -p tcp --dport 22 -d 192.168.110.201 -m conntrack --ctstate NEW -j ACCEPT
iptables -A OUTPUT -p tcp --dport 22 -d 192.168.112.202 -m conntrack --ctstate NEW -j ACCEPT
```

Cuando una prueba no da el resultado esperado, localiza la regla culpable con los contadores (`iptables -L -v -n` en Linux, columnas *Bytes/Packets* en WebFig) o añadiendo temporalmente una regla `LOG` (ver la ampliación).

## Cuestiones de la práctica explicadas

**¿Por qué la política por defecto es DROP en las tres cadenas?** Porque garantiza el mínimo privilegio: solo pasa lo que se ha pensado y escrito. Con ACCEPT por defecto, cualquier olvido es un agujero; con DROP, un olvido es un servicio que no funciona, que se detecta y se corrige.

**¿Por qué las reglas ESTABLISHED,RELATED van al principio?** Por dos motivos. Rendimiento: la mayoría de paquetes pertenecen a conexiones ya aceptadas y se resuelven en la primera regla. Simplicidad: no hace falta escribir reglas para las respuestas, y en el sentido contrario solo pasa lo que responda a algo iniciado desde el lado permitido.

**¿Qué diferencia hay entre filtrar en el host y en la puerta de enlace?** La puerta protege a una red entera frente a otras (cadena FORWARD) y es el punto único de control. El host se protege a sí mismo (INPUT/OUTPUT), también frente a equipos de su propia red, que no pasan por ninguna puerta. Se usan juntas: defensa en profundidad.

**¿Cómo evitan las reglas de RL el IP spoofing?** Cada regla de paso exige la combinación interfaz de entrada + red de origen. Un paquete con origen falsificado llega por una interfaz que no corresponde a esa red y no coincide con ninguna regla. Esto solo funciona si cada red tiene su propio enlace físico (o su VLAN): con todas las redes en el mismo cable, la interfaz no diría nada.

**¿Qué consigue RDI no teniendo ninguna regla NEW desde la DMZ?** Que un servidor comprometido en la DMZ no pueda atacar a la red interna. Solo puede contestar a conexiones iniciadas desde dentro.

**¿Por qué el SSH a los routers se limita a adm1 y a una interfaz?** Para reducir la superficie de ataque del plano de control. Si un equipo de otra red se pone la IP de adm1, su paquete entraría por otra interfaz y no coincidiría.

**¿En qué se parecen y se diferencian iptables y el firewall de Mikrotik?** Misma lógica: cadenas input/forward/output, estados de conexión, orden de arriba abajo y primera coincidencia. Diferencias: RouterOS no tiene política de cadena (se usa una regla final `drop`), permite listas de direcciones reutilizables y se puede gestionar por web. En la interfaz web hay campos que no se ven en la lista pero actúan.

**¿Para qué sirve la regla de log?** Para auditar y diagnosticar: deja constancia de qué tráfico pasa o se bloquea. Es la evidencia que piden las pruebas de la Fase 2.

**¿Por qué hace falta MASQUERADE en RDE?** Las IPs internas son privadas y no son válidas en Internet. El NAT de origen sustituye la IP de origen por la de RDE en ether3; al volver la respuesta, la tabla de conexiones deshace el cambio y la entrega al equipo original.

**¿Qué aporta la persistencia?** Que la seguridad no dependa de que alguien recuerde volver a cargar las reglas tras un reinicio. Un firewall que desaparece al reiniciar es un firewall que falla abierto.

## Ampliación para la Fase 2

### 1. Las mismas reglas de RDI en nftables

La Fase 2 permite usar nftables y pide justificar la elección. nftables es el sustituto moderno de iptables: una sola herramienta (`nft`) para IPv4 e IPv6, conjuntos de valores (`{ 80, 443 }`) y un fichero legible que se carga de una vez.

Primero deja iptables vacío y en ACCEPT, para no mezclar los dos sistemas: `iptables -F; iptables -P INPUT ACCEPT; iptables -P FORWARD ACCEPT; iptables -P OUTPUT ACCEPT`. Después guarda esto como `/root/rdi.nft` en RDI:

```
flush ruleset
table inet filtro {
  chain input {
    type filter hook input priority 0; policy drop;
    iif "lo" accept
    ct state established,related accept
    iifname "eth0" ip saddr 192.168.112.0/24 icmp type echo-request accept
    iifname "eth0" ip saddr 192.168.110.111 tcp dport 22 ct state new accept
  }
  chain forward {
    type filter hook forward priority 0; policy drop;
    ct state established,related accept
    iifname "eth0" oifname "eth1" ip saddr 192.168.0.0/16 ip daddr 192.168.120.121 tcp dport { 80, 443 } ct state new accept
    iifname "eth0" oifname "eth1" ip saddr 192.168.0.0/16 ip daddr { 8.8.8.8, 8.8.4.4 } udp dport 53 ct state new accept
    iifname "eth0" oifname "eth1" ip saddr 192.168.0.0/16 tcp dport { 80, 443 } ct state new accept
    iifname "eth0" oifname "eth1" ip saddr 192.168.0.0/16 icmp type echo-request ct state new accept
    log prefix "RDI-DROP " limit rate 5/second
  }
  chain output {
    type filter hook output priority 0; policy drop;
    oif "lo" accept
    ct state established,related accept
  }
}
```

Cárgalo con `nft -f /root/rdi.nft` y míralo con `nft list ruleset`. Comprueba que pasan las mismas pruebas del paso 2. Para que persista en este laboratorio: `nft list ruleset > /etc/iptables/nftables.nft` (el arranque del nodo lo carga).

| | iptables | nftables |
| --- | --- | --- |
| Política | `iptables -P FORWARD DROP` | `policy drop;` en la cadena |
| Varios puertos | `-m multiport --dports 80,443` | `tcp dport { 80, 443 }` |
| Varias IPs | una regla por IP | `ip daddr { 8.8.8.8, 8.8.4.4 }` |
| Estado | `-m conntrack --ctstate NEW` | `ct state new` |
| IPv4 + IPv6 | dos herramientas | una tabla `inet` |
| Carga | regla a regla | fichero completo, de forma atómica |

### 2. Evidencias: registrar lo bloqueado

La Fase 2 pide pruebas con evidencia. Tres fuentes:

- **Contadores:** `iptables -L -v -n --line-numbers` o `nft list ruleset` (añade `counter` a una regla nft para contar). Haz una captura antes y después de una prueba.
- **Registro:** una regla final `iptables -A FORWARD -j LOG --log-prefix "RL-DROP "` (o la línea `log` del fichero nft). Los mensajes van al log del núcleo de tu equipo, no del contenedor. Actívalo una vez con `sudo sysctl -w net.netfilter.nf_log_all_netns=1` y léelos con `sudo dmesg -w | grep DROP`.
- **Capturas de tráfico:** `tcpdump` en las dos interfaces del firewall muestra el paquete que entra y no sale.

### 3. Justificar cada regla por riesgo

La plantilla de la Fase 2 tiene una columna "Xustificación (risco que mitiga)". Ejemplo con reglas de esta práctica:

| Nº | Origen | Destino | Porto/Protocolo | Acción | Riesgo que mitiga |
| --- | --- | --- | --- | --- | --- |
| 1 | Internet | www (DNAT) | TCP/80, 443 | ACCEPT | Servicio público necesario; solo esos puertos quedan expuestos |
| 2 | DMZ | Red interna | Cualquiera (NEW) | DROP | Un servidor web comprometido no puede saltar a la red interna |
| 3 | Red interna | DNS distinto de 8.8.8.8/8.8.4.4 | UDP/53 | DROP | Fuga de datos por DNS y evasión de filtros |
| 4 | Cualquiera salvo adm1 | Routers | TCP/22 | DROP | Acceso no autorizado a la administración de la red |

### 4. Firewall entre VLANs

En TechFlow las zonas internas serán VLANs (práctica 3). El firewall se coloca en el router que hace el routing entre VLANs y sus reglas usan las subinterfaces VLAN (`-i eth1.10 -o eth1.30`, o `in-interface=vlan10` en Mikrotik) igual que aquí se usan eth0, eth1 y eth2. La ampliación de la práctica de VLANs tiene un ejemplo.

### 5. Reglas como código

Guarda los ficheros de reglas (`fw.sh`, `rdi.nft`, `rde.rsc`) en el repositorio de vuestra simulación. Así el firewall es reproducible por otra persona, que es lo que pide el entregable, y cada cambio queda registrado.

## Problemas frecuentes

| Síntoma | Causa probable | Solución |
| --- | --- | --- |
| Tras aplicar las reglas no funciona nada | Falta la regla ESTABLISHED,RELATED o está en la cadena equivocada | `iptables -L -v -n`: debe estar en INPUT, OUTPUT y FORWARD |
| Una regla ACCEPT no actúa (contador a 0) | Hay una regla anterior que coincide antes, o interfaz/red mal puesta | Revisa el orden con `--line-numbers`; comprueba la interfaz con `ip -br addr` |
| El tráfico sale pero no vuelve | Falta permitir ESTABLISHED en el otro router del camino | Revisa todas las puertas que atraviesa el paquete |
| `dig` y `wget` no funcionan pero el ping interno sí | Tu equipo no tiene Internet, o RDE aún no tiene sus reglas | Prueba desde el nodo `internet`: `docker exec internet ping -c1 8.8.8.8` |
| WebFig de RDE no carga | RDE arrancando, o un `drop` de input está por encima de la regla GESTION | Espera; por consola (`docker exec -it rde telnet 127.0.0.1 5000`) mueve o desactiva la regla |
| Me he bloqueado a mí mismo en un nodo Linux | Política DROP sin la regla adecuada | `docker exec` no depende de la red: entra y ejecuta `iptables -P INPUT ACCEPT; iptables -F` |
| Las reglas vuelven solas tras desplegar | Hay un `rules.v4` guardado en `persist/<nodo>/` | Bórralo si quieres empezar de cero |
| No veo los mensajes de LOG | Los LOG de contenedores están desactivados en el núcleo | `sudo sysctl -w net.netfilter.nf_log_all_netns=1` en tu equipo |

## Configurar la práctica de una vez (último recurso)

Si has perdido las reglas (por ejemplo, destruiste el laboratorio sin guardarlas) y necesitas volver rápido al punto en que estabas, el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta aplica de una vez las reglas de los pasos 1 a 5.

Úsalo solo si no hay otra forma: repite los comandos de este README sin explicarlos, y el porqué de cada regla está en los pasos.

```bash
cd practicas/p2-firewall
./configurar-todo.sh        # todos los pasos
./configurar-todo.sh 2      # solo hasta el paso 2: RL y RDI
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Reglas de RL |
| 2 | Reglas de RDI |
| 3 | Reglas de host en adm1, dir1, sat1 y www, y la web entrante de www |
| 4 | Listas de direcciones, NAT de destino y filtro de RDE |
| 5 | Guarda las reglas de los nodos Linux en `persist/<nodo>/rules.v4` y lanza varias pruebas del paso 6 |

- Lánzalo desde tu equipo (no dentro de un contenedor), con el laboratorio desplegado. Si en tu equipo `docker` necesita `sudo`, lánzalo con `sudo`.
- Se puede repetir: cada equipo empieza borrando sus reglas (`iptables -F` en Linux; en RDE, todas salvo `GESTION Containerlab - no borrar`). Ten en cuenta que también se borra lo que hubieras añadido tú, como la regla de log.
- No aplica las reglas opcionales: el SSH saliente de sat1 (paso 3) ni el de adm1 (paso 6).
- Entra en los Mikrotik por SSH con `admin`/`admin` sin pedirte la contraseña. Necesita `ssh` y `scp` en tu equipo, de OpenSSH 8.4 o posterior (Ubuntu 22.04, Debian 11 o más recientes).
- Si un Mikrotik aún está arrancando, el script lo espera hasta 3 minutos. Si no responde, comprueba su arranque con `docker logs -f rde`.
- Tras el paso 5, al volver a desplegar, los nodos Linux cargan solos sus reglas. RDE no: guárdalas como se explica en el paso 5.
