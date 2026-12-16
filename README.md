# Centralized egress inspection — three FortiGate-VMs on AWS with GWLB + Transit Gateway

## Introduction
A Terraform script that deploys three FortiGate-VMs in three different AZs
(`ap-east-1`, HK) behind a Gateway Load Balancer, and inspects **all egress traffic**
from a customer (spoke) VPC using a **centralized** architecture:

> Customer VPC → **Transit Gateway** → Security VPC → **GWLB → FortiGate (SNAT out port3)** → Internet

**Admin is separated from traffic.** Each FortiGate has three ENIs:
* **port1** → management subnet (admin, root VDOM) + admin EIP
* **port2** → private subnet (GENEVE / GWLB, FG-traffic VDOM)
* **port3** → public subnet (egress SNAT → IGW, FG-traffic VDOM) + egress EIP

**FortiManager** (central management) and **FortiAnalyzer** (central logging) run in
the management subnet. The spoke VPC has no internet edge of its own; there is no NAT
Gateway. See **[ARCHITECTURE.md](./ARCHITECTURE.md)** for full diagrams, route tables,
packet walks and testing.

## Requirements
* [Terraform](https://learn.hashicorp.com/terraform/getting-started/install.html) >= 1.0.0
* Terraform Provider AWS >= 3.63.0, Cloudinit >= 2.2.0, Null >= 3.2.0
* FOS Version >= 6.4.4
* An SSH key for the FortiGate VMs (`keyname` in `terraform.tfvars`)
* AWS CLI with an SSO profile (`aws sso login --profile fortinet-admin`), or access key / secret key in `provider.tf`
* FortiGate BYOL license files (`fgt1/2/3.lic`) or FortiFlex tokens
* **FortiManager / FortiAnalyzer:** accept their **AWS Marketplace** terms in this account,
  and provide BYOL license files (`fmg.lic`, `faz.lic`) or tokens. Optionally pin `fmg_ami` / `faz_ami`.

## Deployment overview
Terraform deploys:

* **Security VPC** (`10.1.0.0/16` by default) with, per AZ:
  - a **public** subnet (FortiGate **port3** egress SNAT, with EIP),
  - a **private** subnet (FortiGate **port2** GENEVE + GWLB nodes),
  - a **management** subnet (FortiGate **port1** admin, with EIP),
  - a GWLB endpoint subnet,
  - a Transit Gateway attachment subnet.
  - 1 Internet Gateway; public RT and management RT both `0.0.0.0/0 → IGW`.
  - GWLBe RT `customer CIDR → TGW` (return path).
  - Per-AZ TGW-subnet RTs `0.0.0.0/0 → same-AZ GWLBe` (egress path).
* **FortiManager + FortiAnalyzer** (x86_64), once, in the AZ1 management subnet, with EIPs.
* **Three FortiGate-VMs**, each with 3 NICs (port1 admin / port2 GENEVE / port3 egress):
  - port1 in the **root** VDOM; port2 + port3 in **FG-traffic**.
  - Three GENEVE interfaces on port2 (one per GWLB node / AZ) for cross-zone GWLB.
  - Firewall policy `GENEVE zone → port3` with `nat enable`.
  - Registers to FortiManager (FGFM/541); sends logs to FortiAnalyzer (OFTP/514).
* **One Gateway Load Balancer** (cross-zone) with three FortiGate **port2** targets,
  TCP health check on port 8008.
* **One Transit Gateway**, single route table: security attachment (**appliance mode ON**),
  customer attachment, `0.0.0.0/0 → security attachment`, customer CIDR propagated.
* **Customer VPC (spoke)** — optional via `deploy_customer_vpc`:
  - 3 private subnets + 3 TGW attachment subnets, private RT `0.0.0.0/0 → TGW`,
    **no IGW / public subnets / GWLBe**,
  - an Apache test server reachable via **SSM Session Manager** (no public IP).
* Security groups: admin (port1), internal allow-all (port2), egress (port3), FMG/FAZ.

### AWS SSO Authentication
1. `aws sso login --profile fortinet-admin`
2. `aws sts get-caller-identity --profile fortinet-admin`

To use a different profile, update `profile` in `provider.tf`.

## Topology overview
Customer VPC (spoke, `20.1.0.0/16`)
   * private-az1/2/3 (`20.1.1/3/5.0/24`), tgw-az1/2/3 (`20.1.10/11/12.0/28`)

Security VPC (`10.1.0.0/16`)
   * public-az1/2/3 (`10.1.0/2/4.0/24`) — FortiGate **port3** egress
   * private-az1/2/3 (`10.1.1/3/5.0/24`) — FortiGate **port2** GENEVE + GWLB
   * management-az1/2/3 (`10.1.30/31/32.0/24`) — FortiGate **port1** admin + FMG/FAZ
   * gwlbe-az1/2/3 (`10.1.10/11/12.0/28`), tgw-az1/2/3 (`10.1.20/21/22.0/28`)

📐 **Full diagrams, route tables and traffic flows: [ARCHITECTURE.md](./ARCHITECTURE.md).**

## Deployment
1. `aws sso login --profile fortinet-admin`
2. Clone the repository.
3. Customize `terraform.tfvars.example` → `terraform.tfvars` (or edit the existing one).
   > [!NOTE]
   > `license_format` accepts `token` (FortiFlex) or `file` (license file).
   > Provide FortiGate licenses and FortiManager/FortiAnalyzer licenses; accept the
   > FMG/FAZ AWS Marketplace terms (or set `fmg_ami` / `faz_ami`).

   **AMI selection by version:** `fortigate_version`, `fortimanager_version` and
   `fortianalyzer_version` drive `data.aws_ami` discovery in the deployment region
   (see [ami.tf](ami.tf)). FortiGate is further filtered by `arch` (arm/x86) and
   `license_type` (BYOL/PAYG). Pin `fgt_ami` / `fmg_ami` / `faz_ami` to bypass discovery.
   The name-filter patterns are best-effort — confirm them against your region:
   ```sh
   aws ec2 describe-images --profile fortinet-admin --region ap-east-1 \
     --owners aws-marketplace --filters "Name=name,Values=*FortiGate*7.6.7*" \
     --query "Images[].{Name:Name,Id:ImageId,Arch:Architecture}" --output table
   ```
   If a pattern returns nothing, adjust the filter in `ami.tf` or pin the AMI ID.
4. `terraform init`
5. `terraform plan`
6. `terraform apply`

### Customer VPC deployment control
* **`deploy_customer_vpc = true` (testing/dev):** security VPC + customer spoke + Apache
  server, to verify egress inspection end-to-end.
* **`false` (production):** security VPC only (FortiGates + GWLB + TGW + FMG/FAZ).
  Attach existing spoke VPCs to the TGW manually.

```sh
terraform apply -var="deploy_customer_vpc=false"
```

### Outputs
```sh
FGT1AdminIP / FGT2AdminIP / FGT3AdminIP       # port1 admin EIPs (SSH/HTTPS, root VDOM)
FGT1EgressIP / FGT2EgressIP / FGT3EgressIP    # port3 egress EIPs (SNAT source on internet)
Username = admin
Password_for_FGT1/2/3 = <instance id>
LoadBalancerPrivateIPAZ1/2/3 = <GWLB node IP>
FGTVPC = <Security VPC id>
CustomerVPC = <Customer VPC id>               # only when deploy_customer_vpc = true
TransitGatewayId = <TGW id>
FortiManagerPublicIP / FortiAnalyzerPublicIP  # admin HTTPS; authorize FortiGates here
FortiManagerPrivateIP / FortiAnalyzerPrivateIP
ApacheServerPrivateIP / ApacheServerInstanceId  # only when deploy_customer_vpc = true
```

> **FortiGate login:** use the **port1 admin EIP** (`FGTxAdminIP`) — port1 is in the
> **root** VDOM, so you log in normally. After first boot, **authorize the FortiGates**
> in FortiManager and FortiAnalyzer.

## Destroy
```sh
terraform destroy
```
