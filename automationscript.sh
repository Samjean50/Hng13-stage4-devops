#Automation script without configuring the vpcctl

# Creating the first VPC

sudo sysctl -w net.ipv4.ip_forward=1 # Port forwarding
 
sudo ip link add br-myvpc type bridge
 
sudo ip addr add 10.0.0.1/16 dev br-myvpc
 
sudo ip link set br-myvpc up
 
 
## ip addr show br-myvpc
 
 
# Your First Subnet: The Public Web Tier
 
sudo ip netns add ns-myvpc-web
 
sudo ip link add veth-web type veth peer name veth-web-ns
 
sudo ip link set veth-web-ns netns ns-myvpc-web
 
sudo ip link set veth-web master br-myvpc
sudo ip link set veth-web up
 
sudo ip addr add 10.0.1.1/24 dev br-myvpc
 
sudo ip netns exec ns-myvpc-web ip link set lo up
sudo ip netns exec ns-myvpc-web ip addr add 10.0.1.2/24 dev veth-web-ns
sudo ip netns exec ns-myvpc-web ip link set veth-web-ns up
 
sudo ip netns exec ns-myvpc-web ip route add default via 10.0.1.1
 
# Implementing NAT
 
DEFAULT_IFACE=$(ip route | grep default | awk '{print $5}' | head -n1)
echo "Using interface: $DEFAULT_IFACE"
 
sudo iptables -t nat -A POSTROUTING -s 10.0.1.0/24 -o $DEFAULT_IFACE -j MASQUERADE
 
sudo iptables -A FORWARD -i br-myvpc -o $DEFAULT_IFACE -j ACCEPT
sudo iptables -A FORWARD -i $DEFAULT_IFACE -o br-myvpc -m state --state RELATED,ESTABLISHED -j ACCEPT
 
## sudo ip netns exec ns-myvpc-web ping -c 3 8.8.8.8
 
 
# Creating a Private Subnet
 
sudo ip netns add ns-myvpc-db
sudo ip link add veth-db type veth peer name veth-db-ns
sudo ip link set veth-db-ns netns ns-myvpc-db
sudo ip link set veth-db master br-myvpc
sudo ip link set veth-db up
sudo ip addr add 10.0.2.1/24 dev br-myvpc
 
 
sudo ip netns exec ns-myvpc-db ip link set lo up
sudo ip netns exec ns-myvpc-db ip addr add 10.0.2.2/24 dev veth-db-ns
sudo ip netns exec ns-myvpc-db ip link set veth-db-ns up
sudo ip netns exec ns-myvpc-db ip route add default via 10.0.2.1
 
## Try sudo ip netns exec ns-myvpc-db ping 8.8.8.8 and you'll see it timeout. 
 
# Testing Inter-Subnet Communication
 
## sudo ip netns exec ns-myvpc-web ping -c 3 10.0.2.2
 
## sudo ip netns exec ns-myvpc-db ping -c 3 10.0.1.2
 
# Building a Second VPC
 
sudo ip link add br-vpc2 type bridge
sudo ip addr add 10.1.0.1/16 dev br-vpc2
sudo ip link set br-vpc2 up
 
 
sudo ip netns add ns-vpc2-app
sudo ip link add veth-app type veth peer name veth-app-ns
sudo ip link set veth-app-ns netns ns-vpc2-app
sudo ip link set veth-app master br-vpc2
sudo ip link set veth-app up
sudo ip addr add 10.1.1.1/24 dev br-vpc2
 
 
sudo ip netns exec ns-vpc2-app ip link set lo up
sudo ip netns exec ns-vpc2-app ip addr add 10.1.1.2/24 dev veth-app-ns
sudo ip netns exec ns-vpc2-app ip link set veth-app-ns up
sudo ip netns exec ns-vpc2-app ip route add default via 10.1.1.1
 
 
DEFAULT_IFACE=$(ip route | grep default | awk '{print $5}' | head -n1)
sudo iptables -t nat -A POSTROUTING -s 10.1.1.0/24 -o $DEFAULT_IFACE -j MASQUERADE
sudo iptables -A FORWARD -i br-vpc2 -o $DEFAULT_IFACE -j ACCEPT
sudo iptables -A FORWARD -i $DEFAULT_IFACE -o br-vpc2 -m state --state RELATED,ESTABLISHED -j ACCEPT
 
## sudo ip netns exec ns-myvpc-web ping -c 3 10.1.1.2
 
 
# VPC Peering
 
sudo ip link add peer-vpc1-vpc2 type veth peer name peer-vpc2-vpc1
sudo ip link set peer-vpc1-vpc2 master br-myvpc
sudo ip link set peer-vpc2-vpc1 master br-vpc2
sudo ip link set peer-vpc1-vpc2 up
sudo ip link set peer-vpc2-vpc1 up
 
sudo ip route add 10.1.0.0/16 dev br-myvpc
sudo ip route add 10.0.0.0/16 dev br-vpc2
 
sudo ip netns exec ns-myvpc-web ip route add 10.1.0.0/16 via 10.0.0.1
sudo ip netns exec ns-myvpc-db ip route add 10.1.0.0/16 via 10.0.0.1
sudo ip netns exec ns-vpc2-app ip route add 10.0.0.0/16 via 10.1.0.1
 
sudo iptables -A FORWARD -i br-myvpc -o br-vpc2 -j ACCEPT
sudo iptables -A FORWARD -i br-vpc2 -o br-myvpc -j ACCEPT
 
## sudo ip netns exec ns-myvpc-web ping -c 3 10.1.1.2
 
## sudo ip netns exec ns-vpc2-app ping -c 3 10.0.1.2
 
# Implementing Security Groups 
 
sudo ip netns exec ns-myvpc-web iptables -P INPUT DROP
 
sudo ip netns exec ns-myvpc-web iptables -A INPUT -i lo -j ACCEPT
 
sudo ip netns exec ns-myvpc-web iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
 

# add our application-specific rules.
sudo ip netns exec ns-myvpc-web iptables -A INPUT -p tcp --dport 80 -j ACCEPT
sudo ip netns exec ns-myvpc-web iptables -A INPUT -p tcp --dport 443 -j ACCEPT
sudo ip netns exec ns-myvpc-web iptables -A INPUT -p tcp --dport 22 -j DROP


# View your handiwork.
sudo ip netns exec ns-myvpc-web iptables -L INPUT -n -v


# Start the web server inside the namespace.
sudo ip netns exec ns-myvpc-web python3 -m http.server 80 --directory /var/www/vpc > /dev/null 2>&1 &



# Now access it from anywhere in your VPC.
curl http://10.0.1.2:80



# Try accessing it from the private subnet.
sudo ip netns exec ns-myvpc-db curl http://10.0.1.2:80


# Look at your host’s routing table.
ip route

# Check your bridge configurations.
ip addr show br-myvpc


# Look inside a namespace.
sudo ip netns exec ns-myvpc-web ip addr
sudo ip netns exec ns-myvpc-web ip route


# Check your NAT rules.
sudo iptables -t nat -L -n -v


# Start by killing any running processes.
sudo pkill -f "python3 -m http.server"



# Delete the namespaces.
sudo ip netns delete ns-myvpc-web
sudo ip netns delete ns-myvpc-db
sudo ip netns delete ns-vpc2-app


# Bring down and delete the bridges.
sudo ip link set br-myvpc down
sudo ip link set br-vpc2 down
sudo ip link delete br-myvpc
sudo ip link delete br-vpc2


# Clean up iptables rules.
sudo iptables -t nat -F
sudo iptables -F
sudo iptables -F FORWARD


# Verify everything is gone.
ip link show type bridge
ip netns list