#!/bin/bash

# 1. Create VPC
sudo vpcctl create-vpc production 10.0.0.0/16

# 2. Create subnets
sudo vpcctl create-subnet production web 10.0.1.0/24 public
sudo vpcctl create-subnet production app 10.0.2.0/24 private
sudo vpcctl create-subnet production db 10.0.3.0/24 private

# 3. Deploy applications
sudo vpcctl deploy-app production web python 80
sudo vpcctl deploy-app production app python 8080
sudo vpcctl deploy-app production db python 5432

# 4. Test connectivity
echo "Testing internet access from web tier..."
sudo vpcctl test-internet production web

echo "Testing web → app communication..."
sudo vpcctl test-connectivity production web 10.0.2.2

echo "Testing app → db communication..."
sudo vpcctl test-connectivity production app 10.0.3.2

# 5. Apply security policies
cat > /tmp/web-policy.json <<EOF
{
  "subnet": "10.0.1.0/24",
  "ingress": [
    {"port": 80, "protocol": "tcp", "action": "allow"},
    {"port": 443, "protocol": "tcp", "action": "allow"}
  ]
}
EOF
sudo vpcctl apply-policy production /tmp/web-policy.json

# 6. List all VPCs
sudo vpcctl list-vpcs

# 7. Cleanup when done
sudo vpcctl delete-vpc production