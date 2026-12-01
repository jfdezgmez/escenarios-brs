# Configuración inicial de RDE (RouterOS). Containerlab la importa al arrancar.
# ether1 = gestión de Containerlab (no la uséis en la práctica)
/system identity set name=RDE
/interface ethernet set [find default-name=ether2] comment="DMZ 192.168.120.0/24"
/interface ethernet set [find default-name=ether3] comment="EXT / Internet 192.168.200.0/24"
/ip address add address=192.168.120.203/24 interface=ether2 comment="DMZ"
/ip address add address=192.168.200.203/24 interface=ether3 comment="EXT"
/ip route add dst-address=0.0.0.0/0 gateway=192.168.200.1 comment="Salida a Internet"
/ip route add dst-address=192.168.110.0/24 gateway=192.168.120.202 comment="adm via RDI"
/ip route add dst-address=192.168.111.0/24 gateway=192.168.120.202 comment="dir via RDI"
/ip route add dst-address=192.168.112.0/24 gateway=192.168.120.202 comment="sat via RDI"
/ip dns set servers=8.8.8.8,8.8.4.4
/ip firewall nat add chain=srcnat out-interface=ether3 action=masquerade comment="NAT salida Internet"
# Protege la gestión de Containerlab: dejad siempre esta regla la PRIMERA de input
/ip firewall filter add chain=input in-interface=ether1 action=accept comment="GESTION Containerlab - no borrar"
