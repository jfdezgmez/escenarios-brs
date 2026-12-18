# UD3 · Criptografía, certificados y autenticación

Prácticas de la unidad en Containerlab: cifrado y firma con OpenSSL, certificados digitales y una autoridad de certificación propia, y servicios de autenticación en red. Cada práctica es un pequeño laboratorio con varios equipos Linux, y en él veréis en una captura de tráfico qué protege cada técnica y qué deja al descubierto.

| Práctica | Qué se trabaja | Equipos |
| --- | --- | --- |
| [1 · Criptografía y firma digital](practicas/p1-criptografia-firma/README.md) | Cifrado simétrico y asimétrico, codificación frente a cifrado, cifrado híbrido y firma digital con OpenSSL en una red escuchada; certificado de firma, firma de un PDF con pyHanko, validación, detección de cambios y contrafirma | alice, bob, eva |
| [2 · Certificados](practicas/p2-certificados/README.md) | Autoridad de certificación propia, petición de firma (CSR), certificado de servidor con subjectAltName, HTTPS con nginx, confianza en clientes y navegador, formatos; con la misma CA, proxy inverso con HTTPS delante de una intranet y autenticación con certificado de cliente además de la contraseña | ca, www, intranet, cliente |
| [3 · Kerberos](practicas/p3-kerberos/README.md) | Reino y KDC, principales y keytab, SSH sin contraseña con tiques, delegación, preautenticación (AS-REP roasting) | kdc, servidor, cliente |
| [4 · RADIUS](practicas/p4-radius/README.md) | FreeRADIUS, el NAS y su secreto compartido, proxy Squid que autentica contra RADIUS, qué viaja en claro en cada tramo, BlastRADIUS | radius, proxy, cliente |
| [5 · TACACS+](practicas/p5-tacacs/README.md) | tac_plus-ng, SSH de un equipo con `pam_tacplus`, autenticación, autorización y contabilidad por separado, cifrado del paquete, cuenta de emergencia | tacacs, equipo, admin |
| [6 · Redes inalámbricas (opcional)](practicas/p6-wifi/README.md) | WPA2/WPA3-Enterprise con 802.1X/EAP (PEAP y EAP-TLS) contra FreeRADIUS, validación del certificado del servidor y RADIUS falso, y rotura sin conexión de un handshake WPA2-PSK con `aircrack-ng` | radius, impostor, ap, atacante |

## Antes de empezar

- **Containerlab y Docker**, igual que en la UD2. Si ya hicisteis sus prácticas, no hay que instalar nada más. Si no, seguid la guía [Trabajar con Containerlab](https://github.com/jfdezgmez/escenarios-brs/blob/master/ud2/docs/containerlab.md) de la UD2, incluido `preparar-equipo.sh` en los equipos del instituto.
- **[Trabajar en el laboratorio](docs/laboratorio.md)**: lo propio de esta unidad. Cómo pasar ficheros entre equipos, cómo capturar tráfico, la carpeta `trabajo/` y el uso del navegador de vuestro equipo con los servicios del laboratorio.

## Web de la documentación

Estos mismos README, con el esquema interactivo de cada práctica:

```bash
cd ud3
docker compose up        # http://localhost:8003
```

## Organización

```
ud3/
├── README.md                   este índice
├── docs/laboratorio.md         uso del laboratorio en esta unidad
├── images/                     imagen Linux de los equipos (bastionado-ud3) y su construcción local
└── practicas/pN-tema/          README.md, pN-tema.clab.yml, esquema.json, configurar-todo.sh y trabajo/
```
