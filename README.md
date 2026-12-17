# Centralized Egress Inspection — Three FortiGate-VMs on AWS with GWLB + Transit Gateway

## Introduction
A Terraform lab that deploys three FortiGate-VMs in three AZs (`ap-east-1`, HK) behind
a Gateway Load Balancer and inspects **all egress traffic** from a testing spoke VPC
using a **centralized** architecture:

> Spoke VPC → **Transit Gateway** → Security VPC → **GWLB → FortiGate (SNAT out port3)** → Internet

**Admin is separated from traffic.** Each FortiGate has three ENIs:
* **port1** → management subnet (admin, root VDOM) — **private, no EIP**
* **port2** → private subnet (GENEVE / GWLB, FG-traffic VDOM)
* **port3** → public subnet (egress SNAT → IGW, FG-traffic VDOM) + egress EIP

**FortiManager** (central management) and **FortiAnalyzer** (central logging) run in
the AZ1 management subnet. The management network is **private**: FMG is dual-homed
with a public **port2** edge for FortiGuard/license/internet, and a **GUI jump host**
(noVNC) provides access to the private device GUIs/SSH. The spoke VPC has no internet
edge of its own and there is no NAT Gateway.

📐 **Full diagrams, route tables and packet walks: [ARCHITECTURE.md](./ARCHITECTURE.md).**
🚀 **Step-by-step from-scratch deployment: [DEPLOYMENT.md](./DEPLOYMENT.md).**

## Requirements
* Terraform ≥ 1.0; **AWS provider ≥ 5.0** (the EIPs use the `domain` argument), plus the
  Cloudinit, Null and Random providers (versions pinned in `.terraform.lock.hcl`)
* FOS ≥ 6.4.4 (reference lab uses **7.6.9**)
* AWS CLI with an SSO profile (`aws sso login --profile fortinet-admin`). The provider is
  wired for SSO; to use access keys instead, edit `provider.tf` yourself.
* An EC2 SSH key pair (`keyname` in tfvars)
* Accept the **AWS Marketplace** terms for **FortiGate, FortiManager and FortiAnalyzer**
  in this account/region — all three are Marketplace products (pinning an AMI ID does
  not bypass terms acceptance)
* FortiGate BYOL licenses (`licenses/fgt1/2/3.lic`) or FortiFlex tokens
* FortiManager / FortiAnalyzer BYOL licenses (`licenses/fmg.lic`, `licenses/faz.lic`) or tokens

## What is deployed
* **Security VPC** (`10.255.32.0/20` in the reference lab) with, per AZ: a **public** subnet
  (FGT port3 egress + EIP), a **private** subnet (FGT port2 GENEVE + GWLB nodes), a
  **management** subnet (FGT port1 admin + FMG/FAZ, **private**), a GWLB endpoint
  subnet, and a TGW attachment subnet. Plus an AZ1 **FMG public** subnet (port2 edge).
  One IGW; public RT and FMG-public RT route `0/0 → IGW`; the **management RT is
  private** (local only). GWLBe RT routes `spoke CIDR → TGW`; per-AZ TGW-subnet RTs
  route `0/0 → same-AZ GWLBe`.
* **FortiManager + FortiAnalyzer** (x86_64), once, in AZ1. FMG port2 carries the EIP.
* **Three FortiGate-VMs**, 3 NICs each; port1 in **root**, port2+port3 in **FG-traffic**;
  three GENEVE interfaces on port2 (cross-zone GWLB); policy `awszone → port3` with NAT;
  register to FMG (FGFM/541) and log to FAZ (OFTP/514).
* **One GWLB** (cross-zone) with three FGT port2 targets, TCP health check on **8008**.
* **Transit Gateway** — *lab mode only* (`testing_spoke_vpc = true`): one TGW, single
  RT, security attachment (**appliance mode ON**) + spoke attachment, `0/0 → security
  attachment`, spoke CIDR propagated. In production the security VPC attaches to your
  existing TGW (`existing_tgw_id`) instead — see [DEPLOYMENT.md §1](./DEPLOYMENT.md).
* **GUI jump host** (Ubuntu + noVNC) on the FMG public subnet, with an EIP.
* **S3 bootstrap** (bucket + IAM role/profile + S3 gateway endpoint) delivering FGT
  config + license — see [DEPLOYMENT.md §6](./DEPLOYMENT.md).
* **Testing spoke VPC** — optional via `testing_spoke_vpc`: 3 private subnets + 3 TGW
  attachment subnets, `0/0 → TGW`, **no IGW/public subnets/GWLBe**, and an Apache test
  server reachable via **SSM Session Manager** (no public IP).

## Deployment (summary)
```sh
aws sso login --profile fortinet-admin
cp terraform.tfvars.example terraform.tfvars   # edit: keyname, licenses, fmg_serial, VNC password
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```
**Full instructions, first-boot password/EULA setup, access and verification:
[DEPLOYMENT.md](./DEPLOYMENT.md).**

> [!NOTE]
> `license_format` accepts `token` (FortiFlex) or `file`. `fortigate_version` /
> `fortimanager_version` / `fortianalyzer_version` drive AMI discovery (`ami.tf`);
> pin `fgt_ami` / `fmg_ami` / `faz_ami` to bypass. Accept FMG/FAZ Marketplace terms.

### Testing spoke VPC + TGW control
* `testing_spoke_vpc = true` (testing/dev): security VPC + spoke + Apache server **and a
  new Transit Gateway** (managed route table) to verify egress inspection end-to-end.
* `false` (production): security VPC only — **no spoke VPC and no new TGW**. The security
  VPC attaches to an **existing TGW** (`existing_tgw_id`, required). You manage that TGW's
  route table (associate the security attachment, `0/0 → security attachment`, spoke
  return routes/propagation) and set `spoke_cidrs` to your real spoke CIDRs.

## Outputs
```sh
FGT1MgmtIP / FGT2MgmtIP / FGT3MgmtIP          # port1 admin PRIVATE IPs (via jump host)
FGT1EgressIP / FGT2EgressIP / FGT3EgressIP    # port3 egress EIPs (SNAT source on internet)
LoadBalancerPrivateIPAZ1/2/3                  # per-AZ GWLB node ENI IPs (GENEVE remote-ips)
FortiManagerPublicIP / FortiManagerPrivateIP  # FMG public edge (admin + GUI-proxy :8082) / port1
FortiAnalyzerPrivateIP                        # FAZ private (no EIP); via jump host
JumpHostPublicIP / JumpHostPrivateIP          # noVNC bastion
ApacheServerPrivateIP / ApacheServerInstanceId # only when testing_spoke_vpc = true
TransitGatewayId / FGTVPC / TestingSpokeVPC
Username = admin ; Password_for_FGT1/2/3/FMG/FAZ = <instance id> (initial)
```

> **Device login:** FGT port1 and FAZ have **no public EIP**. Reach them via the jump
> host (`ssh -J ubuntu@<JumpHostPublicIP> admin@<FGTxMgmtIP>`, or noVNC). FMG is also
> reachable at `https://<FortiManagerPublicIP>`. After first boot, complete the
> password change (and FMG EULA), then **authorize the FortiGates** in FMG and FAZ.

## Destroy
```sh
terraform destroy
```