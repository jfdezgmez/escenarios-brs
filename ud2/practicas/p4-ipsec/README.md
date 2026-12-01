# Práctica 4 · IPsec

En esta práctica protegerás con IPsec (strongSwan) primero el tráfico entre dos equipos y después el tráfico entre dos redes, y comprobarás en las capturas qué cambia en cada modo.

## Qué vas a aprender

Al terminar sabrás configurar strongSwan con `swanctl`, establecer y diagnosticar una asociación IPsec, reconocer el tráfico ESP en una captura y elegir entre modo transporte y modo túnel según lo que haya que proteger.

| Objetivo | Dónde lo practicas |
| --- | --- |
| Escribir una conexión IPsec con clave compartida (PSK) | Paso 1 |
| Levantar la conexión e interpretar `swanctl --list-sas` | Paso 2 |
| Ver IKE y ESP en Wireshark | Paso 3 |
| Explicar la diferencia de tamaño entre transporte y túnel | Paso 4 |
| Conectar dos redes con un túnel sitio a sitio | Paso 5 |
| Elegir y justificar parámetros, y combinar IPsec con un firewall | Ampliación |

**Relación con el proyecto.** El punto 2.4 de la Fase 2 pide un túnel IPsec **sitio a sitio** entre Santiago y Madrid, con parámetros justificados (modo, cifrado, integridad, autenticación) y una captura que demuestre que el tráfico va cifrado. El paso 5 es exactamente eso, a escala reducida.

## Conceptos clave

**IPsec.** Conjunto de protocolos que añade confidencialidad, integridad y autenticación en la capa de red (IP). Al trabajar en esa capa protege cualquier protocolo superior (ICMP, TCP, UDP) sin que las aplicaciones lo sepan.

**AH y ESP.** AH (*Authentication Header*) autentica pero no cifra. ESP (*Encapsulating Security Payload*, protocolo IP 50) cifra y autentica. Hoy se usa casi siempre ESP.

**Asociación de seguridad (SA).** Acuerdo unidireccional entre dos equipos: qué algoritmos y qué claves se usan. Se identifica por un número, el **SPI**, que viaja en claro en cada paquete ESP. Una comunicación bidireccional necesita dos SA. En Linux se ven con `ip xfrm state` (la base de datos de SA, SAD) y las reglas de qué tráfico proteger con `ip xfrm policy` (SPD).

**IKE (Internet Key Exchange).** Protocolo que negocia las SA y genera las claves. Usa UDP 500 (y UDP 4500 cuando hay NAT o cuando strongSwan activa MOBIKE). IKEv2 lo hace en dos intercambios:

1. **IKE_SA_INIT.** Acuerdan algoritmos y hacen un intercambio Diffie-Hellman: obtienen una clave común sin enviarla.
2. **IKE_AUTH.** Ya cifrado, cada extremo demuestra quién es (con la PSK o un certificado) y se crea la primera **CHILD_SA**, la que protege los datos.

Resultado: una **IKE SA** (canal de control) y una o varias **CHILD SA** (las SA de ESP).

**PSK frente a certificados.** Con una clave compartida (*pre-shared key*) basta con que ambos extremos conozcan el mismo secreto. Es cómodo en un laboratorio, pero difícil de gestionar y renovar con muchos extremos. En producción se prefieren certificados.

**Propuestas.** Listas de algoritmos que cada extremo acepta, por ejemplo `aes256-sha256-modp2048`: cifrado AES de 256 bits, integridad HMAC-SHA-256 y grupo Diffie-Hellman de 2048 bits. Si no hay ninguna propuesta común, la negociación falla con `NO_PROPOSAL_CHOSEN`.

**Modo transporte y modo túnel.**

```
Paquete original:   [ IP orig ][ datos ]

Modo transporte:    [ IP orig ][ ESP ][ datos            ][ trailer ESP ][ ICV ]
                                       \_____ cifrado ______/

Modo túnel:         [ IP nueva ][ ESP ][ IP orig ][ datos ][ trailer ESP ][ ICV ]
                                        \_________ cifrado __________/
```

- **Transporte:** protege los datos, pero la cabecera IP original queda a la vista. Sirve para proteger la comunicación **entre los dos propios equipos** (host a host).
- **Túnel:** encapsula el paquete IP entero dentro de uno nuevo. Las IPs internas quedan ocultas. Es el modo para unir **redes** a través de dos pasarelas (sitio a sitio).

**strongSwan, swanctl e ipsec.conf.** strongSwan es la implementación de IPsec más usada en Linux. Su demonio IKE se llama `charon`. El formato antiguo de configuración (`/etc/ipsec.conf` y el comando `ipsec`) está declarado obsoleto. Aquí se usa el actual: ficheros en `/etc/swanctl/conf.d/` y el comando `swanctl`.

## El escenario

Fichero: `p4-ipsec.clab.yml`. Dos extremos IPsec (left y right) unidos por un enlace que hace de Internet, cada uno con una pequeña red detrás para el sitio a sitio.

<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud2/</code> y entra en http://localhost:8000).</div>

```
 10.1.0.0/24                 "Internet" 192.168.22.0/24                 10.2.0.0/24
pc-left .10 ---eth1--- left .11 ===eth0========eth0=== right .12 ---eth1--- pc-right .10
              (10.1.0.1)                                    (10.2.0.1)
```

| Equipo | Interfaces | Papel |
| --- | --- | --- |
| left | eth0 192.168.22.11, eth1 10.1.0.1 | Extremo IPsec; pasarela de la red 10.1.0.0/24 ("Santiago") |
| right | eth0 192.168.22.12, eth1 10.2.0.1 | Extremo IPsec; pasarela de la red 10.2.0.0/24 ("Madrid") |
| pc-left | eth0 10.1.0.10 | Equipo de usuario detrás de left |
| pc-right | eth0 10.2.0.10 | Servidor detrás de right (web en 80/443) |

left y right ya tienen rutas hacia la red del otro, así que **todo funciona desde el principio sin cifrar**. Eso permite comparar el antes y el después.

**Dónde va la configuración.** Las carpetas `swanctl/left` y `swanctl/right` de esta práctica están montadas en `/etc/swanctl/conf.d` de cada equipo. Edita los ficheros desde VS Code en tu equipo (o con `nano` dentro del contenedor): es lo mismo, y no se pierden al destruir el laboratorio. strongSwan carga todos los ficheros `*.conf` de esa carpeta.

**Control del servicio.** Los contenedores no tienen systemd, así que se usa un pequeño script:

| Comando | Equivale a (formato antiguo) | Hace |
| --- | --- | --- |
| `lab-ipsec start` | `ipsec start` | Arranca `charon` y carga la configuración |
| `lab-ipsec reload` | `ipsec reload` | Vuelve a leer los ficheros tras editarlos |
| `lab-ipsec status` | `ipsec statusall` | Conexiones cargadas y SA activas |
| `lab-ipsec stop` | `ipsec stop` | Detiene `charon` y borra las SA |
| `lab-ipsec log` | `journalctl` | Sigue el registro de `charon` |

## Puesta en marcha y captura sin cifrar

1. Despliega: `cd practicas/p4-ipsec && sudo containerlab deploy -t p4-ipsec.clab.yml`. No usa Mikrotik.
2. Abre una captura en el enlace "Internet", en la interfaz `eth0` de left:
   ```bash
   docker exec left tcpdump -nni eth0 not arp
   # o con Wireshark:
   docker exec left tcpdump -U -nni eth0 -w - | wireshark -k -i -
   ```
3. En otra terminal, desde left: `ping -c2 192.168.22.12`. Y desde pc-left: `curl -s http://10.2.0.10`.

En la captura se ve todo: `ICMP echo request` con sus IPs, y en Wireshark, el contenido HTTP completo (clic derecho → *Follow → TCP Stream*). Esto es lo que vería cualquiera con acceso a un punto intermedio de Internet. Guarda esta captura: es la referencia del "antes".

## Paso 1: IPsec host a host en modo transporte

Objetivo: cifrar todo el tráfico entre left (192.168.22.11) y right (192.168.22.12), autenticándose con una clave compartida.

### Fichero de left: `swanctl/left/host2host.conf`

```
connections {
  left-right {
    version = 2
    local_addrs  = 192.168.22.11
    remote_addrs = 192.168.22.12
    rekey_time = 0
    local {
      auth = psk
      id = 192.168.22.11
    }
    remote {
      auth = psk
      id = 192.168.22.12
    }
    children {
      host-host {
        mode = transport
        esp_proposals = aes128-sha1
        start_action = trap
        rekey_time = 0
      }
    }
  }
}
secrets {
  ike-left-right {
    id-1 = 192.168.22.11
    id-2 = 192.168.22.12
    secret = "abc123."
  }
}
```

### Fichero de right: `swanctl/right/host2host.conf`

Es el mismo con los papeles cambiados: el nombre de la conexión pasa a `right-left`, `local_addrs` y el `id` de `local` pasan a 192.168.22.12, y `remote_addrs` y el `id` de `remote` pasan a 192.168.22.11. El bloque `secrets` puede quedarse igual: lista las dos identidades que comparten la clave, sin importar el orden.

### Qué significa cada línea

| Línea (swanctl) | Formato antiguo (ipsec.conf) | Significado |
| --- | --- | --- |
| `connections { left-right { ... } }` | `conn left-right` | Nombre de la conexión. Es solo una etiqueta |
| `version = 2` | `keyexchange=ike` | IKEv2 (la versión actual) |
| `local_addrs` / `remote_addrs` | `left=` / `right=` | Direcciones de los dos extremos. `local` es siempre este equipo |
| `rekey_time = 0` | `rekey=no` | No renegociar claves periódicamente. Solo para simplificar el laboratorio |
| `local { auth = psk ... }` / `remote { ... }` | `authby=psk` | Ambos se autentican con clave compartida |
| `id = ...` | (implícito: la IP) | Identidad con la que se presenta cada extremo; debe coincidir con `secrets` |
| `mode = transport` | `type=transport` | Modo transporte |
| `esp_proposals = aes128-sha1` | `esp=aes128-sha1!` | ESP con AES-128 y HMAC-SHA1. En swanctl la lista ya es estricta (el `!` antiguo significaba "solo esto") |
| `start_action = trap` | `auto=route` | La SA no se crea al arrancar, sino cuando aparece el primer paquete que hay que proteger |
| `secrets { ike-... { secret = ... } }` | `/etc/ipsec.secrets` | La clave compartida |

No se indica `proposals` para IKE: strongSwan usa su lista por defecto, que incluye algoritmos actuales. En la ampliación se fijan explícitamente.

**Sobre los algoritmos elegidos.** AES-128 sigue siendo seguro. SHA-1 ya no se recomienda para firmas, aunque como HMAC en ESP todavía no está roto; se usa aquí para comparar tamaños en el paso 4. En la Fase 2 usad SHA-256 o superior.

## Paso 2: establecer la conexión e interpretar el estado

1. Arranca strongSwan en los dos equipos:
   ```bash
   docker exec left lab-ipsec start
   docker exec right lab-ipsec start
   ```
   Cada uno debe responder `loaded connection '...'` y `successfully loaded 1 connections`. Si aparece un error de sintaxis, corrígelo y usa `lab-ipsec reload`.
2. En right, deja el estado a la vista: `docker exec -it right watch -n1 swanctl --list-sas`. De momento no hay ninguna SA.
3. Desde left: `ping -c3 192.168.22.12`. Con `start_action = trap`, el primer paquete dispara la negociación y puede perderse mientras tanto; los siguientes responden.

La salida de `swanctl --list-sas` será parecida a esta:

```
right-left: #1, ESTABLISHED, IKEv2, 6a8358a3c05afdec_i 643c9206412d5058_r*
  local  '192.168.22.12' @ 192.168.22.12[4500]
  remote '192.168.22.11' @ 192.168.22.11[4500]
  AES_CBC-128/HMAC_SHA2_256_128/PRF_HMAC_SHA2_256/ECP_256
  established 8s ago
  host-host: #1, reqid 1, INSTALLED, TRANSPORT, ESP:AES_CBC-128/HMAC_SHA1_96
    installed 8s ago
    in  c43f966c,    252 bytes,     3 packets
    out ce6d2a79,    252 bytes,     3 packets
    local  192.168.22.12/32
    remote 192.168.22.11/32
```

Cómo leerla:

- **Primera línea:** la IKE SA está `ESTABLISHED`. Los dos números son los SPI de IKE del iniciador (`_i`) y del respondedor (`_r`); el asterisco marca cuál es este equipo.
- **`[4500]`:** la negociación empezó en UDP 500 y pasó a 4500. strongSwan lo hace por MOBIKE (soporte de movilidad) aunque no haya NAT.
- **Línea de algoritmos de IKE:** AES-128, integridad SHA-256, función pseudoaleatoria SHA-256 y Diffie-Hellman de curva elíptica de 256 bits (ECP_256). Son los valores por defecto negociados.
- **`host-host: ... INSTALLED, TRANSPORT`:** la CHILD SA está instalada en el núcleo, en modo transporte, con los algoritmos pedidos.
- **`in c43f966c` / `out ce6d2a79`:** los SPI de ESP de cada sentido y los contadores de bytes y paquetes. Si suben con cada ping, el tráfico va cifrado.
- **`local` / `remote` .../32:** los selectores de tráfico: qué se protege. Aquí, solo lo que va de un equipo al otro.

Comprueba también lo que ha instalado el núcleo: `ip xfrm state` (las dos SA, con sus claves) e `ip xfrm policy` (las reglas que deciden qué paquetes se cifran).

Para forzar una renegociación desde cero: `swanctl --terminate --ike left-right` en left (o `lab-ipsec stop` y `start` en ambos).

## Paso 3: análisis del tráfico ESP

Con la conexión establecida, abre la captura en `eth0` de left (como en la puesta en marcha) y lanza `ping -c1 192.168.22.12` desde left. Si quieres ver también la negociación, termina antes la SA (`swanctl --terminate --ike left-right`).

| Paquetes en la captura | Protocolo | Qué son |
| --- | --- | --- |
| 192.168.22.11:500 → 192.168.22.12:500 y vuelta | UDP 500, `ISAKMP IKE_SA_INIT` | Primer intercambio de IKEv2: algoritmos y Diffie-Hellman, en claro |
| ...:4500 → ...:4500 y vuelta | UDP 4500, `IKE_AUTH` | Autenticación y creación de la CHILD SA, ya cifrado |
| 192.168.22.11 → 192.168.22.12 | `ESP (SPI=0x...)` | El ping cifrado |
| 192.168.22.12 → 192.168.22.11 | `ESP (SPI=0x...)` | La respuesta, con el SPI del otro sentido |

Despliega un paquete ESP en Wireshark:

- **Cabecera IP:** origen y destino son left y right: en modo transporte la cabecera original queda visible.
- **ESP:** solo dos campos en claro, el **SPI** (coincide con el `in`/`out` de `swanctl --list-sas`) y el **número de secuencia** (sube en cada paquete; sirve para detectar repeticiones).
- **Resto:** bytes cifrados. Ya no se ve que es un ICMP, ni su contenido.

Si la CHILD SA hubiera viajado encapsulada en UDP (por NAT), verías `UDP 4500 → ESP`. Aquí no hay NAT, así que ESP va directamente sobre IP (protocolo 50).

Compara con la captura del "antes": el ping y el HTTP eran legibles; ahora no. Ojo: el `curl` de pc-left a pc-right **sigue en claro**, porque la conexión host a host solo protege el tráfico entre las direcciones 192.168.22.11 y .12. Proteger las redes de detrás es el trabajo del paso 5.

## Paso 4: modo túnel y comparación de tamaños

1. Guarda la captura del ping en modo transporte.
2. En los ficheros de left y right cambia `mode = transport` por `mode = tunnel`.
3. Recarga y fuerza una SA nueva: en los dos equipos `lab-ipsec reload`, y en left `swanctl --terminate --ike left-right`.
4. Captura de nuevo un `ping -c1 192.168.22.12` desde left. En `swanctl --list-sas` la CHILD SA ahora dice `TUNNEL`.

Con `aes128-sha1`, el tamaño de la trama ESP que muestra Wireshark (columna *Length*) es **150 bytes en transporte** y **166 en túnel**. Se pueden calcular a mano. El ping lleva 64 bytes de ICMP:

| Parte | Transporte | Túnel |
| --- | --- | --- |
| Ethernet | 14 | 14 |
| IP exterior | 20 | 20 |
| Cabecera ESP (SPI + secuencia) | 8 | 8 |
| Vector de inicialización de AES-CBC | 16 | 16 |
| Lo que se cifra | ICMP 64 | IP original 20 + ICMP 64 = 84 |
| + 2 bytes de trailer ESP, relleno hasta múltiplo de 16 | 66 → **80** | 86 → **96** |
| ICV (HMAC-SHA1 truncado a 96 bits) | 12 | 12 |
| **Total** | **150** | **166** |

La diferencia es de 16 bytes, no de 20 (la cabecera IP interna), porque el relleno de AES ajusta el bloque cifrado a múltiplos de 16. Si cambias los algoritmos, los tamaños cambian; el razonamiento es el mismo.

**Conclusión.** El modo túnel cuesta algo más de espacio, pero oculta también las direcciones originales. Entre dos equipos no aporta mucho (las direcciones exterior e interior coinciden). Entre dos pasarelas es imprescindible: las direcciones interiores son las de los equipos de cada red.

## Paso 5: IPsec sitio a sitio

Ahora left y right actúan como pasarelas: cifran el tráfico entre la red 10.1.0.0/24 ("Santiago") y la red 10.2.0.0/24 ("Madrid"). Los equipos de las redes no necesitan saber nada de IPsec.

1. Desactiva la conexión host a host para que no interfiera: renombra `host2host.conf` a `host2host.conf.off` en las dos carpetas (solo se cargan los `*.conf`).
2. Crea `swanctl/left/site2site.conf`:

```
connections {
  santiago-madrid {
    version = 2
    local_addrs  = 192.168.22.11
    remote_addrs = 192.168.22.12
    proposals = aes256-sha256-modp2048
    local {
      auth = psk
      id = santiago.lab
    }
    remote {
      auth = psk
      id = madrid.lab
    }
    children {
      lan-lan {
        mode = tunnel
        local_ts  = 10.1.0.0/24
        remote_ts = 10.2.0.0/24
        esp_proposals = aes256-sha256-modp2048
        start_action = trap
        dpd_action = trap
      }
    }
    dpd_delay = 30s
  }
}
secrets {
  ike-s2s {
    id-1 = santiago.lab
    id-2 = madrid.lab
    secret = "Cl4ve-Larga-Y-Aleatoria-2026"
  }
}
```

3. Crea `swanctl/right/site2site.conf` invirtiendo los papeles: conexión `madrid-santiago`, `local_addrs = 192.168.22.12`, `remote_addrs = 192.168.22.11`, `local` con `id = madrid.lab`, `remote` con `id = santiago.lab`, `local_ts = 10.2.0.0/24` y `remote_ts = 10.1.0.0/24`. El bloque `secrets` es idéntico.
4. En los dos: `lab-ipsec stop` y `lab-ipsec start`.
5. Desde pc-left: `ping -c3 10.2.0.10` y `curl -s http://10.2.0.10`.

**Qué es nuevo y por qué.**

| Línea | Por qué |
| --- | --- |
| `local_ts` / `remote_ts` | Selectores de tráfico: se protege lo que va de una red a la otra. Antes eran las propias IPs de los extremos |
| `mode = tunnel` | Obligatorio entre pasarelas: hay que transportar paquetes con origen y destino distintos de los extremos |
| `proposals` y `esp_proposals` con `aes256-sha256-modp2048` | Algoritmos fijados: AES-256, SHA-256 y Diffie-Hellman de 2048 bits. Al incluir el grupo DH en ESP se activa PFS (cada renovación de claves es independiente de las anteriores) |
| `id = santiago.lab` | Identidades por nombre, no por IP: si cambia la IP pública de una sede, la identidad sigue siendo válida |
| `dpd_delay` / `dpd_action` | *Dead Peer Detection*: si el otro extremo deja de responder, se borra la SA y se vuelve a negociar con el siguiente paquete |
| Clave larga | Una PSK corta como `abc123.` puede romperse por fuerza bruta capturando la negociación |

**Comprobación con dos capturas a la vez.**

| Dónde | Comando | Qué se ve |
| --- | --- | --- |
| Enlace "Internet" | `docker exec left tcpdump -nni eth0 not arp` | Solo ESP entre 192.168.22.11 y .12. Las IPs 10.1.0.10 y 10.2.0.10 no aparecen |
| Red de Santiago | `docker exec left tcpdump -nni eth1` | El ping y el HTTP en claro, entre 10.1.0.10 y 10.2.0.10 |

Esa pareja de capturas es justo la evidencia que pide la plantilla de la Fase 2: "Captura de tráfico entre sedes: tráfico cifrado, non lexible". Comprueba también que el tráfico entre left y right (por ejemplo, `ping 192.168.22.12` desde left) ya **no** va cifrado: no entra en los selectores.

## Cuestiones de la práctica explicadas

**¿En qué capa trabaja IPsec y qué ventaja tiene?** En la capa de red. Protege cualquier tráfico IP sin modificar las aplicaciones, a diferencia de TLS, que protege conexión a conexión.

**¿Qué aporta cada propiedad?** Confidencialidad: nadie en el camino puede leer los datos (cifrado AES). Integridad: cualquier modificación se detecta (ICV con HMAC). Autenticación: cada extremo demuestra que es quien dice ser (PSK o certificado), lo que impide que un tercero se haga pasar por el otro extremo.

**¿Qué significa `auto=route` (ahora `start_action = trap`)?** Que la conexión se carga pero no se negocia hasta que aparece tráfico que coincide con sus selectores. La alternativa, `start_action = start`, la negocia nada más arrancar.

**¿Por qué la primera vez se pierde un ping?** Porque ese paquete es el que dispara la negociación IKE. Mientras se negocia, el núcleo lo retiene o lo descarta.

**¿Qué se ve de un paquete ESP sin la clave?** Las IPs de la cabecera exterior, el SPI y el número de secuencia. Nada más.

**¿Por qué el paquete en modo túnel es más grande?** Porque lleva dentro el paquete IP original completo, con su cabecera, y encima una cabecera IP nueva. La diferencia exacta depende del relleno del cifrado (16 bytes con AES-CBC en este caso).

**¿Cuándo se usa cada modo?** Transporte, para proteger la comunicación entre dos equipos que son a la vez extremos y destinatarios (por ejemplo, entre dos servidores). Túnel, cuando los extremos IPsec son pasarelas que protegen el tráfico de otros equipos: VPN entre sedes o de acceso remoto.

**¿Qué aporta el sitio a sitio frente al host a host?** Que todos los equipos de una sede hablan con los de la otra de forma cifrada sin instalar nada en ellos. Toda la configuración está en dos equipos.

## Ampliación para la Fase 2

### 1. Parámetros del túnel justificados

La plantilla del punto 2.4 pide una tabla como esta. Ejemplo con la configuración del paso 5:

| Parámetro | Valor elegido | Justificación |
| --- | --- | --- |
| Modo | Túnel | Une dos redes completas a través de pasarelas; oculta las IPs internas |
| Cifrado | AES-256-CBC (o AES-256-GCM) | Estándar vigente sin debilidades conocidas. GCM cifra y autentica a la vez y es más eficiente |
| Integridad | HMAC-SHA-256 | SHA-1 ya no se recomienda |
| Intercambio de claves | IKEv2, DH grupo 14 (2048 bits) con PFS | IKEv1 está obsoleto; PFS impide que una clave comprometida descifre tráfico anterior |
| Autenticación | PSK larga (laboratorio) / certificados (producción) | La PSK basta para la simulación; con varias sedes o usuarios, certificados |
| Redes conectadas | Santiago 10.1.0.0/24 ↔ Madrid 10.2.0.0/24 | Selectores `local_ts` / `remote_ts` |

Para probar AES-GCM: `esp_proposals = aes256gcm16-modp2048` (en GCM no se indica algoritmo de integridad aparte).

### 2. IPsec junto a un firewall con política DROP

En la simulación integrada (punto 2.5) las pasarelas tendrán también firewall. Si left tuviera políticas DROP, el túnel no se establecería hasta añadir:

```bash
# Negociación IKE y ESP con el otro extremo
iptables -A INPUT  -s 192.168.22.12 -p udp -m multiport --dports 500,4500 -j ACCEPT
iptables -A OUTPUT -d 192.168.22.12 -p udp -m multiport --dports 500,4500 -j ACCEPT
iptables -A INPUT  -s 192.168.22.12 -p esp -j ACCEPT
iptables -A OUTPUT -d 192.168.22.12 -p esp -j ACCEPT
# Tráfico entre sedes: solo si ha llegado o va a salir por el túnel
iptables -A FORWARD -s 10.2.0.0/24 -d 10.1.0.0/24 -m policy --dir in  --pol ipsec -j ACCEPT
iptables -A FORWARD -s 10.1.0.0/24 -d 10.2.0.0/24 -m policy --dir out --pol ipsec -j ACCEPT
```

El módulo `-m policy --pol ipsec` es la pieza importante: permite tráfico de Madrid **solo si ha llegado cifrado**. Si alguien envía paquetes con origen 10.2.0.x sin pasar por el túnel, no coinciden. Puedes limitarlo más, por ejemplo solo al puerto del servidor de ficheros.

Si la pasarela hace también NAT hacia Internet (MASQUERADE), excluye el tráfico del túnel, o se traduciría antes de cifrarse y ya no coincidiría con los selectores:

```bash
iptables -t nat -I POSTROUTING -m policy --dir out --pol ipsec -j ACCEPT
```

### 3. Prueba cruzada para el punto 2.5

"PC de usuario en Madrid accede al servidor de ficheros de Santiago" se demuestra con tres evidencias tomadas a la vez: la conexión funciona en el equipo de Madrid, la captura en el enlace entre sedes solo muestra ESP, y los contadores de `swanctl --list-sas` (y de la regla `-m policy` del firewall) suben.

### 4. Para ir más lejos

- **Certificados:** `pki --gen`, `pki --self` y `pki --issue` crean una CA y certificados para cada sede. En `local` se pasa a `auth = pubkey` y `certs = ...`.
- **IPsec en Mikrotik:** RouterOS tiene IPsec nativo (*IP → IPsec*: *Peers*, *Identities*, *Proposals*, *Policies*). Si vuestra topología usa Mikrotik como pasarela de una sede, los conceptos son los mismos.
- **Fase 3:** la VPN de Madrid será la base del caso obligatorio de RADIUS (autenticación individual de usuarios).

## Problemas frecuentes

El primer paso siempre es el registro: `docker exec -it left lab-ipsec log` (y lo mismo en right) mientras repites la prueba.

| Síntoma o mensaje | Causa probable | Solución |
| --- | --- | --- |
| Error al cargar (`parsing ... failed`) | Llave o igual mal puestos en el fichero | Revisa el fichero; cada bloque `{` necesita su `}` |
| `NO_PROPOSAL_CHOSEN` | Los extremos no comparten algoritmos | Usa exactamente las mismas `proposals` y `esp_proposals` en los dos |
| `AUTHENTICATION_FAILED` | PSK distinta, o `id` que no coincide con `secrets` | Compara los dos ficheros: `id` local de uno = `id` remoto del otro |
| `TS_UNACCEPTABLE` | Selectores `local_ts` / `remote_ts` no simétricos | El `local_ts` de left debe ser el `remote_ts` de right y viceversa |
| `connecting to 'unix:///var/run/charon.vici' failed` | `charon` no está en marcha | `lab-ipsec start` |
| `unable to add SAD entry` | El núcleo del equipo no tiene los módulos de IPsec | En Debian/Ubuntu están; carga `sudo modprobe esp4` en tu equipo |
| La SA está `INSTALLED` pero el ping de pc-left no pasa | Falta ruta en las pasarelas, o un firewall bloquea | `ip route` en left y right; revisa iptables |
| Las dos conexiones (host a host y sitio a sitio) se pisan | Ambas usan las mismas IPs de extremo | Deja solo una activa (`.conf.off` para la otra) |

## Configurar la práctica de una vez (último recurso)

Si has perdido o estropeado la configuración de strongSwan y necesitas volver rápido al punto en que estabas, el script [`configurar-todo.sh`](configurar-todo.sh) de esta carpeta escribe los ficheros y levanta las conexiones de los pasos 1 a 5.

Úsalo solo si no hay otra forma: escribe los ficheros de este README sin explicarlos, y el significado de cada línea está en los pasos.

```bash
cd practicas/p4-ipsec
./configurar-todo.sh        # todos los pasos: termina con el sitio a sitio
./configurar-todo.sh 2      # solo hasta el paso 2: host a host en modo transporte
./configurar-todo.sh 4      # solo hasta el paso 4: host a host en modo túnel
```

| Paso | Qué hace el script |
| --- | --- |
| 1 | Escribe `host2host.conf` en `swanctl/left` y `swanctl/right`, en modo transporte. Si había un `site2site.conf`, lo desactiva |
| 2 | Arranca strongSwan en left y right y lanza un ping para que se negocie la SA |
| 3 | Nada: es una captura |
| 4 | Cambia `host2host.conf` a modo túnel y fuerza una SA nueva |
| 5 | Desactiva `host2host.conf` (pasa a `.conf.off`), escribe `site2site.conf` en los dos extremos, reinicia strongSwan y comprueba la web de pc-right |

- Lánzalo desde tu equipo (no dentro de un contenedor), con el laboratorio desplegado y **sin `sudo`**: así los ficheros de `swanctl/` siguen siendo tuyos y puedes editarlos en VS Code.
- Si ya tenías un fichero con otro contenido, el script guarda tu versión como `.copia` antes de sustituirlo. strongSwan solo carga los `*.conf`, así que la copia no le afecta.
- Se puede repetir las veces que haga falta.
- Los ficheros quedan en `swanctl/` y no se pierden al destruir. Tras volver a desplegar, basta con `lab-ipsec start` en left y en right.
