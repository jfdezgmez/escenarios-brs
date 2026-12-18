# Trabajar en el laboratorio

Las prácticas de esta unidad usan Containerlab igual que las de la UD2: la instalación, el despliegue, la entrada en los equipos y los problemas generales están en la guía [Trabajar con Containerlab](https://github.com/jfdezgmez/escenarios-brs/blob/master/ud2/docs/containerlab.md) de la UD2. Aquí está solo lo propio de la UD3.

## 1. La imagen de los equipos

Todos los equipos usan la imagen `ghcr.io/jfdezgmez/bastionado-ud3`. Es la de la UD2 con los servicios de esta unidad ya instalados y **sin configurar**: OpenSSL, nginx, OpenLDAP (slapd), Kerberos, FreeRADIUS, Squid, tac_plus-ng (TACACS+), tshark y pyHanko. Configurarlos es lo que haréis en cada práctica. Incluye también algunas herramientas de prueba: `radtest` y `eapol_test` (RADIUS y 802.1X/EAP), `tacc` (TACACS+), `aircrack-ng` y `lab-wpa-captura` (práctica opcional de wifi) y `lab-pdf`, que crea un PDF sencillo para firmarlo (`lab-pdf contrato.pdf "Título" "Línea 1" "Línea 2"`). Los equipos no tienen Internet, así que no uséis `apt install`: todo lo necesario ya está.

La primera vez que despleguéis una práctica, Containerlab descarga la imagen, que ocupa unos 800 MB. Si no hay Internet en el aula o habéis modificado `images/debian`, construidla en local:

```bash
cd ud3
./images/build.sh
```

## 2. La carpeta `trabajo/`

Cada equipo que genera ficheros (claves, certificados, mensajes) tiene montada la carpeta `/trabajo`, y su consola empieza en ella. Lo que guardéis ahí:

- **No se pierde al destruir el laboratorio.** Está en vuestro equipo, en `practicas/<práctica>/trabajo/<equipo>/`.
- **Se ve desde vuestro equipo**, por ejemplo para importar en el navegador un certificado creado en el laboratorio.

Lo que guardéis fuera de `/trabajo` (configuraciones en `/etc`, ficheros en `/root`...) se pierde al destruir el laboratorio.

Los ficheros los crea el usuario `root` del contenedor. Si Docker funciona con `sudo`, en vuestro equipo serán de `root` y para borrarlos necesitaréis `sudo`, o borradlos desde el propio contenedor. Con Docker rootless (equipos del instituto) son de vuestro usuario.

Git ignora todo lo que hay en `trabajo/` salvo el `LEEME.txt`: vuestras claves privadas no se suben al repositorio.

## 3. Pasar ficheros entre equipos

Una de las ideas de la unidad es que los ficheros **viajan por la red**, y lo que viaja se puede capturar. Según lo que queráis ver, usad una forma u otra:

| Forma | Ejemplo | Cuándo |
| --- | --- | --- |
| `nc` (sin protección) | en el que recibe `nc -l 5000 > fichero`; en el que envía `nc -N destino 5000 < fichero` | Cuando la práctica quiere que veáis en una captura lo que viaja |
| `scp` (por SSH, cifrado) | `scp fichero root@ca:/trabajo/` | Para pasar ficheros sin que importe qué viaja (una petición de certificado a la CA, por ejemplo) |
| Por vuestro equipo | `cp practicas/p2-certificados/trabajo/ca/CA.pem practicas/p2-certificados/trabajo/www/` | Si `scp` da problemas: copiar entre las carpetas `trabajo/` desde fuera |

Todos los equipos tienen el servidor SSH en marcha con el usuario `root` y la contraseña `abc123.`. La primera vez que os conectéis a un equipo, `scp` pregunta si confiáis en su huella: responded `yes`. Es la misma idea que un certificado: aceptáis la clave pública del servidor, aquí sin que nadie la garantice.

## 4. Capturar tráfico

En la UD2 capturabais para ver por dónde iban los paquetes. Aquí lo importante es **qué contienen**: si se lee una contraseña, un mensaje o un certificado.

| Para | Orden (dentro del equipo) |
| --- | --- |
| Ver el contenido de lo que viaja a un puerto | `tshark -l -i eth0 -f "tcp port 5000" -Y data -T fields -e data.text -o data.show_as_text:TRUE` |
| Ver los paquetes con su contenido en texto | `tcpdump -nni eth0 -A port 389` |
| Ver los protocolos decodificados (LDAP, Kerberos, RADIUS, TLS) | `tshark -i eth0 -f "port 389"` |
| Guardar la captura para abrirla en Wireshark | `tcpdump -nni eth0 -w /trabajo/captura.pcap` (Ctrl+C para terminar) y abrid el fichero desde `trabajo/` en vuestro equipo |
| Verla en Wireshark en directo, desde vuestro equipo | `docker exec ldap tcpdump -U -nni eth0 -w - \| wireshark -k -i -` |

`tshark` es el Wireshark de línea de órdenes: decodifica los mismos protocolos y admite los mismos filtros de visualización con `-Y`. Por ejemplo, `-Y ldap.simple` muestra solo los paquetes de LDAP que llevan una contraseña. Las capturas `.pcap` no se suben al repositorio.

## 5. El navegador de vuestro equipo

Algunos servicios (las webs con HTTPS, el proxy) se prueban también con el navegador de vuestro equipo. El equipo que da el servicio publica su puerto en `127.0.0.1`, y cada práctica indica la dirección. Por ejemplo:

```
https://www.bastionado.localhost:8443
```

En la práctica 4 lo que se publica es un proxy: se configura en el navegador como proxy HTTP (`127.0.0.1`, puerto `3128`). Usad un perfil del navegador aparte o deshaced el cambio al terminar.

**Por qué `.localhost`.** Un certificado solo es válido para los nombres que lleva dentro, así que hay que entrar por nombre, no por IP. Los navegadores resuelven cualquier nombre que termine en `.localhost` a vuestro propio equipo (`127.0.0.1`) sin tocar `/etc/hosts`, que en los equipos del instituto no podéis modificar. Por eso los certificados de las prácticas incluyen, además del nombre del servicio dentro del laboratorio, su equivalente en `.localhost`.

**Importar una autoridad de certificación.** Para que el navegador confíe en los certificados que emitís en el laboratorio, importad el certificado de vuestra CA desde la carpeta `trabajo/`:

- **Firefox**: Ajustes → Privacidad & Seguridad → Certificados → *Ver certificados* → pestaña *Autoridades* → *Importar*. Marcad "Confiar en esta CA para identificar sitios web".
- **Chrome y Chromium**: `chrome://certificate-manager` → *Certificados locales* → *Personalizado* → *Importar*. En versiones anteriores: Configuración → Privacidad y seguridad → Seguridad → *Gestionar certificados* → *Autoridades*.

!!! warning "Borrad la CA al terminar"
    Una CA en la que confía vuestro navegador puede firmar un certificado para **cualquier** sitio, también para vuestro banco, y el navegador lo aceptaría sin avisar. La clave privada de la CA de la práctica está en una carpeta sin protección. Al terminar, eliminadla del navegador desde el mismo sitio donde la importasteis.
