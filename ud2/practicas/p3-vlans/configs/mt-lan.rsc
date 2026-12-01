# MT-LAN: router-on-a-stick. Una subinterfaz VLAN por departamento sobre el trunk ether2.
# ether1 = gestión de Containerlab (no la uséis en la práctica)
/system identity set name=MT-LAN
/interface ethernet set [find default-name=ether2] comment="TRUNK 802.1Q hacia Sw-TRONCAL"
/interface ethernet set [find default-name=ether3] comment="Enlace con MT-WAN"
/interface vlan add name=vlan10 vlan-id=10 interface=ether2 comment="adm"
/interface vlan add name=vlan20 vlan-id=20 interface=ether2 comment="prog"
/interface vlan add name=vlan30 vlan-id=30 interface=ether2 comment="sat"
/ip address add address=10.10.0.100/16 interface=vlan10
/ip address add address=10.20.0.100/16 interface=vlan20
/ip address add address=10.30.0.100/16 interface=vlan30
/ip address add address=10.255.255.1/30 interface=ether3 comment="Enlace MT-WAN"
/ip route add dst-address=0.0.0.0/0 gateway=10.255.255.2 comment="Hacia MT-WAN"
/ip dns set servers=8.8.8.8,8.8.4.4
/ip firewall filter add chain=input in-interface=ether1 action=accept comment="GESTION Containerlab - no borrar"
