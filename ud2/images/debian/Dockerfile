# Imagen única para todos los nodos Linux de las prácticas de Bastionado:
# hosts, routers Linux (RL, RDI, left, right...), switches (bridge Linux) y el
# nodo "internet". Todo el software va preinstalado: los nodos del laboratorio
# NO tienen salida a Internet hasta que la configuráis vosotros.
#
# Publicación:   automática en ghcr.io/jfdezgmez/bastionado-debian (workflow .github/workflows/imagen.yml)
# Construcción local:  ./images/build.sh

ARG BASE=debian:trixie-slim
FROM ${BASE}

LABEL org.opencontainers.image.title="bastionado-debian" \
      org.opencontainers.image.source="https://github.com/jfdezgmez/escenarios-brs" \
      org.opencontainers.image.description="Nodo Linux para las prácticas de Bastionado de Redes (Containerlab)"

ENV DEBIAN_FRONTEND=noninteractive \
    TERM=xterm \
    LANG=C.UTF-8

# iptables-persistent pregunta si guardar las reglas al instalarse: respondemos que no.
RUN echo "iptables-persistent iptables-persistent/autosave_v4 boolean false" | debconf-set-selections \
 && echo "iptables-persistent iptables-persistent/autosave_v6 boolean false" | debconf-set-selections \
 && apt-get update \
 && apt-get install -y --no-install-recommends \
      iproute2 iputils-ping traceroute net-tools procps \
      iptables nftables iptables-persistent conntrack \
      tcpdump bind9-dnsutils curl wget netcat-openbsd nmap openssl ca-certificates \
      openssh-server openssh-client \
      strongswan-swanctl strongswan-charon libstrongswan-standard-plugins \
      wireguard-tools \
      dsniff \
      nginx python3 \
      vim-tiny nano less tini \
 # Utilidades opcionales: si alguna no existe en la versión de Debian, se avisa y se sigue
 && for p in libstrongswan-extra-plugins iputils-arping ethtool iperf3; do \
      apt-get install -y --no-install-recommends "$p" || echo "AVISO: paquete $p no disponible"; \
    done \
 && rm -rf /var/lib/apt/lists/*

# Acceso SSH de laboratorio (root / abc123.). Solo para el laboratorio.
RUN echo 'root:abc123.' | chpasswd \
 && mkdir -p /run/sshd \
 && sed -i 's/^#\?PermitRootLogin.*/PermitRootLogin yes/' /etc/ssh/sshd_config \
 && rm -f /etc/ssh/ssh_host_*

# Servidor web de pruebas (HTTP 80 y HTTPS 443 con certificado autofirmado)
RUN mkdir -p /etc/nginx/tls \
 && openssl req -x509 -nodes -newkey rsa:2048 -days 3650 \
      -subj "/CN=www.bastionado.lab" \
      -keyout /etc/nginx/tls/www.key -out /etc/nginx/tls/www.crt 2>/dev/null \
 && rm -f /etc/nginx/sites-enabled/default

# Con algunas versiones de Docker (29 rootless, por ejemplo) «docker exec» arranca los procesos
# con umask 0000 y lo que se crea queda con permisos 666/777: ssh rechaza su configuración y
# dpkg-deb el directorio DEBIAN. La consola (docker exec -it NODO bash) recupera la habitual.
RUN printf '\n# Permisos normales aunque docker exec llegue con umask 0000\numask 022\n' >> /etc/bash.bashrc

COPY scripts/ /usr/local/bin/
COPY nginx-www.conf /etc/nginx/conf.d/www.conf
COPY charon-logging.conf /etc/strongswan.d/charon-logging-lab.conf
RUN chmod +x /usr/local/bin/*

# tini como PID 1 recoge los procesos terminados (charon, nginx...)
ENTRYPOINT ["/usr/bin/tini", "--", "/usr/local/bin/lab-entrypoint"]
