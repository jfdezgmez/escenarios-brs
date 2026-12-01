# RA-203 (cliente VPN). ether1 = gestión de Containerlab (no la uséis en la práctica)
/system identity set name=RA-203
/interface ethernet set [find default-name=ether2] comment="LAN Administracion 192.168.110.0/24"
/interface ethernet set [find default-name=ether3] comment="Enlace TUNEL 192.168.120.0/24"
/ip address add address=192.168.110.203/24 interface=ether2 comment="LAN Administracion"
/ip address add address=192.168.120.203/24 interface=ether3 comment="Enlace TUNEL"
/ip firewall filter add chain=input in-interface=ether1 action=accept comment="GESTION Containerlab - no borrar"
