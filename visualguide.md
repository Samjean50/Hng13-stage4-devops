# Build Your Own VPC: A Beginner's Guide to Cloud Networking


## What You'll Build

We're creating a complete cloud networking setup with:
- **Two isolated Virtual Private Clouds (VPCs)**
- **Public subnets** that can access the internet
- **Private subnets** for secure backend services
- **VPC peering** to connect the two networks
- **Security rules** to control traffic flow
- **A real web server** running inside your VPC



## Understanding the Architecture

Here's what we're building:

```
┌─────────────────────────────────────────────────────────────┐
│                        YOUR HOST MACHINE                     │
│                                                              │
│  ┌────────────────────────────────────────────────────┐    │
│  │              VPC 1 (10.0.0.0/16)                    │    │
│  │                                                     │    │
│  │    ┌──────────────────────────────────────┐       │    │
│  │    │      Bridge (br-myvpc)               │       │    │
│  │    │      IP: 10.0.0.1/16                 │       │    │
│  │    └──────────┬────────────────┬──────────┘       │    │
│  │               │                │                   │    │
│  │      ┌────────▼──────┐  ┌──────▼────────┐        │    │
│  │      │ Public Subnet │  │ Private Subnet│        │    │
│  │      │  10.0.1.0/24  │  │  10.0.2.0/24  │        │    │
│  │      │  (Web Server) │  │  (Database)   │        │    │
│  │      └───────┬───────┘  └───────────────┘        │    │
│  │              │                                     │    │
│  │              │ NAT                                 │    │
│  │              ▼                                     │    │
│  │         [Internet]                                 │    │
│  └─────────────────────────────────────────────────────┘    │
│                           │                                  │
│                    [VPC Peering]                            │
│                           │                                  │
│  ┌─────────────────────────────────────────────────────┐    │
│  │              VPC 2 (10.1.0.0/16)                    │    │
│  │                                                     │    │
│  │    ┌──────────────────────────────────────┐       │    │
│  │    │      Bridge (br-vpc2)                │       │    │
│  │    │      IP: 10.1.0.1/16                 │       │    │
│  │    └──────────┬───────────────────────────┘       │    │
│  │               │                                     │    │
│  │      ┌────────▼──────┐                             │    │
│  │      │ Public Subnet │                             │    │
│  │      │  10.1.1.0/24  │                             │    │
│  │      │  (App Server) │                             │    │
│  │      └───────┬───────┘                             │    │
│  │              │ NAT                                  │    │
│  │              ▼                                      │    │
│  │         [Internet]                                  │    │
│  └─────────────────────────────────────────────────────┘    │
└─────────────────────────────────────────────────────────────┘
```

**Key Concepts:**
- **VPC**: Your isolated network space (like an apartment building)
- **Bridge**: The central router connecting everything (like the building's elevator system)
- **Subnets**: Separate network segments (like different floors)
- **Namespaces**: Isolated environments for each subnet (like separate apartments)
- **NAT**: Allows private IPs to access the internet (like a mail forwarding service)

---

## Step By Step Viusal Implementation
![samproject](images/1.png)
![samproject](images/2.png)
![samproject](images/3.png)
![samproject](images/4.png)
![samproject](images/4.5.png)
![samproject](images/5.png)
![samproject](images/6.png)
![samproject](images/7.png)
![samproject](images/27-connectivity-fails-before-vpc-peering.png)
![samproject](images/8.png)
![samproject](images/9.png)
![samproject](images/10.png)
![samproject](images/11.png)
![samproject](images/12.png)
![samproject](images/13.png)
![samproject](images/14.png)
![samproject](images/15.png)
![samproject](images/16.png)
![samproject](images/17.png)
![samproject](images/18.png)
![samproject](images/19.png)
![samproject](images/20.png)
![samproject](images/21.png)
![samproject](images/22.png)
![samproject](images/23.png)
![samproject](images/24.png)
![samproject](images/25.png)
![samproject](images/26.png)
