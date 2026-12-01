# MT-WAN: router frontera con la DMZ y salida a Internet.
# ether1 = gestión de Containerlab (no la uséis en la práctica)
/system identity set name=MT-WAN
/interface ethernet set [find default-name=ether2] comment="DMZ 10.40.0.0/16"
/interface ethernet set [find default-name=ether3] comment="Enlace con MT-LAN"
/interface ethernet set [find default-name=ether4] comment="Internet"
/ip address add address=10.40.0.100/16 interface=ether2 comment="DMZ"
/ip address add address=10.255.255.2/30 interface=ether3 comment="Enlace MT-LAN"
/ip address add address=192.168.200.200/24 interface=ether4 comment="Internet"
/ip route add dst-address=0.0.0.0/0 gateway=192.168.200.1 comment="Salida a Internet"
/ip route add dst-address=10.10.0.0/16 gateway=10.255.255.1 comment="adm via MT-LAN"
/ip route add dst-address=10.20.0.0/16 gateway=10.255.255.1 comment="prog via MT-LAN"
/ip route add dst-address=10.30.0.0/16 gateway=10.255.255.1 comment="sat via MT-LAN"
/ip dns set servers=8.8.8.8,8.8.4.4
/ip firewall nat add chain=srcnat out-interface=ether4 action=masquerade comment="NAT salida Internet"
/ip firewall filter add chain=input in-interface=ether1 action=accept comment="GESTION Containerlab - no borrar"
