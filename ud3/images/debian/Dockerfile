# Imagen de los nodos de las prácticas de la UD3 (criptografía, certificados y autenticación).
#
# Parte de la imagen de la UD2 (bastionado-debian): conserva sus scripts lab-* (lab-switch,
# lab-router...), OpenSSL, nginx, tcpdump y SSH, y añade los servicios de esta unidad.
# TACACS+ (tac_plus-ng y pam_tacplus) no está en Debian: se compila en una etapa previa.
# Los paquetes van instalados pero SIN CONFIGURAR: la configuración es lo que se hace
# en cada práctica (dpkg-reconfigure slapd, krb5_newrealm...). Los nodos no tienen Internet.
#
# Publicación: automática en ghcr.io/jfdezgmez/bastionado-ud3 (workflow .github/workflows/ud3.yml)
# Construcción local:  ./images/build.sh   (desde ud3/)

ARG BASE=ghcr.io/jfdezgmez/bastionado-debian:latest

# --- Etapa de compilación: TACACS+ (práctica 2.4) ---------------------------------------
# Ni el servidor tac_plus-ng ni el módulo PAM pam_tacplus están en Debian 13: se compilan
# aquí, en versiones fijas, y a la imagen final solo pasan los programas compilados.
FROM debian:trixie-slim AS tacacs
RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates git build-essential autoconf automake libtool pkg-config gnulib \
      libpam0g-dev libssl-dev libpcre2-dev libc-ares-dev zlib1g-dev perl
WORKDIR /src
# tac_plus-ng (Marc Huber, event-driven-servers)
RUN git clone -q https://github.com/MarcJHuber/event-driven-servers.git \
 && cd event-driven-servers && git checkout -q cd8c7a7a3360777a8a3b0f892d716241ca66e398 \
 && ./configure --prefix=/usr/local --etcdir=/etc/tac_plus-ng tac_plus-ng >/dev/null \
 && make >/dev/null && make install >/dev/null
# pam_tacplus 1.7.0 y su cliente tacc. La macro que se borra ya no existe en el gnulib de Debian 13.
RUN git clone -q --depth 1 --branch v1.7.0 https://github.com/kravietz/pam_tacplus.git \
 && cd pam_tacplus \
 && gnulib-tool --makefile-name=Makefile.gnulib --libtool --import fcntl crypto/md5 array-list \
      list xlist getrandom realloc-posix explicit_bzero xalloc getopt-gnu >/dev/null \
 && sed -i "/gl_PREREQ_EXPLICIT_BZERO/d" configure.ac \
 && autoreconf -fi >/dev/null 2>&1 \
 && ./configure --prefix=/usr --enable-pamdir=/usr/lib/x86_64-linux-gnu/security >/dev/null \
 && make >/dev/null && make install DESTDIR=/out >/dev/null

# --- Imagen final ------------------------------------------------------------------------
FROM ${BASE}

LABEL org.opencontainers.image.title="bastionado-ud3" \
      org.opencontainers.image.source="https://github.com/jfdezgmez/escenarios-brs" \
      org.opencontainers.image.description="Nodo Linux para las prácticas de criptografía y autenticación de Bastionado (Containerlab)"

# policy-rc.d impide que los servicios arranquen al instalarlos (no hay systemd en el contenedor).
# Con DEBIAN_FRONTEND=noninteractive los paquetes quedan con la configuración por defecto.
RUN printf '#!/bin/sh\nexit 101\n' > /usr/sbin/policy-rc.d && chmod +x /usr/sbin/policy-rc.d \
 && echo "wireshark-common wireshark-common/install-setuid boolean false" | debconf-set-selections \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      slapd ldap-utils \
      krb5-kdc krb5-admin-server krb5-user \
      freeradius freeradius-utils libpam-radius-auth \
      eapoltest aircrack-ng \
      squid \
      tshark \
      poppler-utils qpdf \
      python3-venv \
      libc-ares2 libpcre2-8-0 \
      whiptail \
 && rm -f /usr/sbin/policy-rc.d \
 && rm -rf /var/lib/apt/lists/*

# pyHanko (firma de PDF, práctica 1.1): no está en Debian, va en un entorno virtual propio.
# Desde la versión 0.38 la orden "pyhanko" está en el paquete pyhanko-cli.
RUN python3 -m venv /opt/pyhanko \
 && /opt/pyhanko/bin/pip install --no-cache-dir --quiet pyhanko-cli \
 && printf '#!/bin/sh\n# Sin el aviso de que DSA está obsoleto, que pyHanko muestra en cada orden\nPYTHONWARNINGS="ignore:DSA is deprecated" exec /opt/pyhanko/bin/pyhanko "$@"\n' \
      > /usr/local/bin/pyhanko && chmod +x /usr/local/bin/pyhanko

# TACACS+: el servidor tac_plus-ng con sus bibliotecas, el módulo PAM y el cliente tacc
COPY --from=tacacs /usr/local/sbin/tac_plus-ng /usr/local/sbin/
COPY --from=tacacs /usr/local/lib/libmavis.so* /usr/local/lib/
COPY --from=tacacs /usr/local/lib/mavis/ /usr/local/lib/mavis/
COPY --from=tacacs /out/usr/lib/libtac.so* /usr/lib/
COPY --from=tacacs /out/usr/lib/x86_64-linux-gnu/security/pam_tacplus.so /usr/lib/x86_64-linux-gnu/security/
COPY --from=tacacs /out/usr/bin/tacc /usr/local/bin/
RUN ldconfig && mkdir -p /etc/tac_plus-ng

COPY scripts/ /usr/local/bin/
# Sin la web de pruebas de la UD2 (lab-www): en esta unidad nginx empieza sin ningún sitio
# y su configuración TLS es parte de las prácticas.
RUN chmod +x /usr/local/bin/lab-* \
 && rm -f /etc/nginx/conf.d/www.conf

# La imagen de la UD2 fija DEBIAN_FRONTEND=noninteractive para todo el contenedor. En esta
# unidad hay que responder a las preguntas de dpkg-reconfigure (slapd, krb5-config): con
# whiptail y el modo dialog se ven como ventanas en la terminal.
ENV DEBIAN_FRONTEND=dialog

# Las prácticas montan una carpeta de trabajo en /trabajo (lo que se guarda ahí sobrevive
# al destruir el laboratorio y se ve desde el equipo): la consola empieza en ella.
RUN echo '[ -d /trabajo ] && [ "$PWD" = / ] && cd /trabajo' >> /root/.bashrc
