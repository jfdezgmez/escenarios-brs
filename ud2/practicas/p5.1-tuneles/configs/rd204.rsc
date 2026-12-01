# RD-204 (servidor VPN). ether1 = gestión de Containerlab (no la uséis en la práctica)
/system identity set name=RD-204
/interface ethernet set [find default-name=ether2] comment="LAN Direccion 192.168.111.0/24"
/interface ethernet set [find default-name=ether3] comment="Internet 192.168.122.0/24"
/interface ethernet set [find default-name=ether4] comment="Enlace TUNEL 192.168.120.0/24"
/ip address add address=192.168.111.204/24 interface=ether2 comment="LAN Direccion"
/ip address add address=192.168.122.204/24 interface=ether3 comment="Internet"
/ip address add address=192.168.120.204/24 interface=ether4 comment="Enlace TUNEL"
/ip route add dst-address=0.0.0.0/0 gateway=192.168.122.1 comment="Salida a Internet"
/ip dns set servers=8.8.8.8,8.8.4.4
/ip firewall nat add chain=srcnat out-interface=ether3 action=masquerade comment="NAT salida Internet"
/ip firewall filter add chain=input in-interface=ether1 action=accept comment="GESTION Containerlab - no borrar"
