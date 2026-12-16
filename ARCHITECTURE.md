# Centralized Egress Inspection — FortiGate + AWS GWLB + Transit Gateway

Three FortiGate-VMs (one per AZ, `ap-east-1` HK) inspect **all egress traffic** from a
customer (spoke) VPC. Traffic leaves the spoke through a **Transit Gateway (TGW)**,
is steered into the **security VPC** ("egress-vpc") through a **Gateway Load Balancer
(GWLB)** to a FortiGate, which **SNATs out port3 to the internet**. There is no NAT
Gateway and the spoke VPC has no internet edge of its own.

**Admin is separated from traffic.** Each FortiGate has three ENIs:

| ENI | Subnet | Role | FGT port | VDOM |
|---|---|---|---|---|
| eni0 | **management** | admin (SSH/HTTPS), FortiManager/FortiAnalyzer | **port1** | **root** (management) |
| eni1 | **private** | GENEVE → GWLB | **port2** | FG-traffic |
| eni2 | **public** | egress SNAT → IGW | **port3** | FG-traffic |

**FortiManager** (central management) and **FortiAnalyzer** (central logging) run once
in the AZ1 management subnet, replacing the old syslog proxy.

---

## 1. Logical topology

```mermaid
flowchart TB
    subgraph CUST["Customer VPC (spoke) — 20.1.0.0/16 — no IGW, no GWLBe"]
        AP["Apache test server<br/>private-az1 20.1.1.0/24"]
        CT["TGW attachment subnets<br/>0.0.0.0/0 → TGW"]
        AP --> CT
    end

    subgraph TGW["Transit Gateway — appliance mode ON (security attachment)"]
        TR["TGW RT: 0/0 → security att<br/>20.1.0.0/16 → customer att"]
    end

    subgraph SEC["Security VPC (egress-vpc) — 10.1.0.0/16"]
        ST["TGW subnets<br/>0/0 → same-AZ GWLBe"]
        GE["GWLB endpoints (per AZ)<br/>20.1.0.0/16 → TGW"]
        LB["GWLB — cross-zone, 3 targets"]
        subgraph FG["FortiGate 1 / 2 / 3"]
            P2["port2 GENEVE (private)<br/>FG-traffic VDOM"]
            P3["port3 egress (public)<br/>FG-traffic VDOM<br/>policy GENEVE → port3, NAT"]
            P1["port1 admin (management)<br/>root VDOM"]
            P2 --> P3
        end
        MGMT["management subnet<br/>FortiManager + FortiAnalyzer (AZ1)"]
        IGW["Internet Gateway"]
        ST --> GE --> LB --> P2
        P3 --> IGW
        P1 ---|"FGFM 541 / OFTP 514"| MGMT
    end

    NET["Internet"]
    CT --> TR --> ST
    IGW --> NET
    GE -.->|"return 20.1.0.0/16"| TR
    TR -.->|"return"| CT
    MGMT -->|"license / updates / admin"| IGW
```

---

## 2. Per-AZ packet walk (data plane)

Egress flows **up** to the internet; return flows back **down** to the spoke.
Admin/management is a separate lane (§6).

```
                          ┌──────────────┐
                          │   INTERNET   │
                          └──────▲───────┘
                                 │  ⑦ egress (SNAT) / ① return
                          ┌──────┴───────┐
                          │     IGW      │  security VPC
                          └──────▲───────┘
                                 │
                          ┌──────┴───────┐
                          │  FGT port3   │  PUBLIC subnet 10.1.0.0/24 (egress EIP)
                          │ FG-traffic   │  ⑥ SNAT 20.1.1.x → port3 IP
                          └──────▲───────┘
                                 │  firewall policy: awszone → port3 (NAT)
                          ┌──────┴───────┐
                          │  FGT port2   │  PRIVATE subnet 10.1.1.0/24
                          │  GENEVE ×3   │  ⑤ inspect
                          └──────▲───────┘
                                 │  GENEVE
                          ┌──────┴───────┐
                          │     GWLB     │  cross-zone, 3 FortiGate targets
                          └──────▲───────┘
                                 │
                          ┌──────┴───────┐
                          │  GWLBe-az1   │  gwlbe subnet 10.1.10.0/28
                          └──────▲───────┘  RT: 20.1.0.0/16 → TGW  (return ④)
                                 │  ③ 0.0.0.0/0 → GWLBe-az1
                          ┌──────┴───────┐
                          │  TGWsub-az1  │  tgw subnet 10.1.20.0/28
                          └──────▲───────┘  RT: 0.0.0.0/0 → GWLBe-az1
                                 │
                          ┌──────┴───────┐
                          │ TRANSIT GW   │  RT: 0/0 → security att (appliance mode)
                          └──────▲───────┘      20.1.0.0/16 → customer att
                                 │  ② 0.0.0.0/0 → TGW
                          ┌──────┴───────┐
                          │ private-az1  │  customer VPC 20.1.1.0/24
                          │  [Apache]    │  RT: 0.0.0.0/0 → TGW
                          └──────────────┘  ① packet dst = internet
```

---

## 3. Subnet layout (defaults)

### Security VPC — `10.1.0.0/16` (`vpccidr`)

| Purpose | AZ1 | AZ2 | AZ3 | Variable |
|---|---|---|---|---|
| Public — FGT **port3** egress (SNAT → IGW) | `10.1.0.0/24` | `10.1.2.0/24` | `10.1.4.0/24` | `publiccidrazN` |
| Private — FGT **port2** GENEVE + GWLB nodes | `10.1.1.0/24` | `10.1.3.0/24` | `10.1.5.0/24` | `privatecidrazN` |
| **Management** — FGT **port1** admin + FMG/FAZ | `10.1.30.0/24` | `10.1.31.0/24` | `10.1.32.0/24` | `secmgmtcidrazN` |
| GWLB endpoint | `10.1.10.0/28` | `10.1.11.0/28` | `10.1.12.0/28` | `secgwlbecidrazN` |
| TGW attachment | `10.1.20.0/28` | `10.1.21.0/28` | `10.1.22.0/28` | `sectgwcidrazN` |

> FortiManager + FortiAnalyzer are deployed once, in the **AZ1** management subnet.
> The live `terraform.tfvars` uses `10.255.32.0/20`; management subnets there are
> `10.255.40/41/42.0/24`.

### Customer VPC (spoke) — `20.1.0.0/16` (`csvpccidr`)

| Purpose | AZ1 | AZ2 | AZ3 | Variable |
|---|---|---|---|---|
| Private workloads | `20.1.1.0/24` | `20.1.3.0/24` | `20.1.5.0/24` | `csprivatecidrazN` |
| TGW attachment | `20.1.10.0/28` | `20.1.11.0/28` | `20.1.12.0/28` | `cstgwcidrazN` |

---

## 4. Route tables

### Customer VPC
| Route table | Subnets | Routes |
|---|---|---|
| `cs-private-rt` | private-az1/2/3 | `0.0.0.0/0 → TGW` |
| main (local) | TGW attachment subnets | local only |

### Transit Gateway (single RT `inspection-tgw-rt`)
| Destination | Target | Source |
|---|---|---|
| `0.0.0.0/0` | security VPC attachment | static |
| `20.1.0.0/16` | customer VPC attachment | propagated |

Customer attachment: associated + propagates. Security attachment: associated,
propagation off, **appliance mode ON**.

### Security VPC
| Route table | Subnets | Routes |
|---|---|---|
| `fgtvm-public-rt` | public-az1/2/3 (port3) | `0.0.0.0/0 → IGW` |
| `management-rt` | management-az1/2/3 (port1, FMG/FAZ) | `0.0.0.0/0 → IGW` |
| main (local) | private-az1/2/3 (port2 + GWLB) | local only |
| `gwlbe-rt` | gwlbe-az1/2/3 | `20.1.0.0/16 → TGW` |
| `tgw-rt-azN` | tgw-azN | `0.0.0.0/0 → GWLBe-azN` |

---

## 5. Data-plane traffic flow

### Egress (spoke → internet)
1. Apache (`20.1.1.x`) → internet destination.
2. Customer `cs-private-rt`: `0/0 → TGW`.
3. TGW RT: `0/0 → security attachment` → security TGW subnet → `0/0 → GWLBe` (same AZ).
4. GWLBe → GWLB → GENEVE → FortiGate **port2**.
5. FortiGate inspects (policy `awszone → port3`).
6. **SNAT** source → **port3** IP; egress port3 → public RT `0/0 → IGW` (AWS maps port3 private IP ↔ egress EIP).
7. Internet.

### Return (internet → spoke)
1. Reply → FortiGate **port3 egress EIP** → IGW → port3.
2. Matches the **SNAT session**; FortiGate un-SNATs and forwards out the **original GENEVE interface** (no re-inspection).
3. GENEVE → GWLB → originating **GWLBe** (flow symmetry).
4. GWLBe RT `20.1.0.0/16 → TGW` (same AZ via appliance mode).
5. TGW RT `20.1.0.0/16 → customer attachment` → spoke → Apache.

**Stateful-safe:** the FortiGate owns both directions in one SNAT session, so the
reverse packet always returns to the same FortiGate (its port3 EIP). TGW appliance
mode + GWLB per-flow stickiness keep the AZ consistent.

---

## 6. Management plane (admin separated from traffic)

- **port1** lives in the **root** VDOM, in the management subnet, with an **admin EIP**.
  Admin SSH/HTTPS hits port1 — you log in to the **root** VDOM normally (no traffic-VDOM workaround).
- The management subnet routes `0/0 → IGW`, so port1 (and FMG/FAZ) reach the internet
  for **license fetch, FortiGuard updates and admin access**.
- **FortiManager:** each FortiGate registers via `config system central-management`
  (`type fortimanager`, `fmg <FMG-private-IP>`) over **FGFM/541** from port1.
- **FortiAnalyzer:** logging via `config log fortianalyzer setting` (`server <FAZ-private-IP>`,
  `reliable enable`, OFTP/514):
  - **root** VDOM sends device/event logs via port1.
  - **FG-traffic** VDOM sends traffic logs; it has a static route to the management
    subnet via port2 so it can reach FortiAnalyzer.
- Intra-VPC reachability (port1 → FMG/FAZ in AZ1) uses the VPC **local route**; no
  extra FortiGate route is needed in root because its default next-hop is the
  management subnet router, which has the local VPC route.

> **Manual step:** after first boot, **authorize the three FortiGates** in FortiManager
> (Device Manager) and FortiAnalyzer (Device Manager) so config push and logs are accepted.

---

## 7. FortiGate bootstrap (`fgtvm.conf`)

- **VDOMs:** `root` = management (port1); `FG-traffic` = data (port2 + port3).
- **GENEVE:** three interfaces on port2 (one per GWLB node / AZ) → zone `awszone`
  (supports GWLB cross-zone).
- **Firewall policy:** `awszone → port3`, `nat enable`, `logtraffic all`.
- **Static routes (FG-traffic):** default `0/0 via port3` (egress); other-AZ private
  subnets via port2 (cross-zone GENEVE); management subnet via port2 (FortiAnalyzer).
- **port1** DHCP default gateway → management IGW (management plane).
- **Health check:** GWLB TCP probe to port `8008` (`probe-response` on port2).

---

## 8. Testing

```sh
aws sso login --profile fortinet-admin
terraform apply                       # deploy_customer_vpc = true

# Egress test from the spoke (SSM egresses through the inspected path):
aws ssm start-session --target <ApacheServerInstanceId> --profile fortinet-admin
curl -s https://checkip.amazonaws.com   # source = a FortiGate port3 EGRESS EIP

# Admin login (root VDOM) via the port1 ADMIN EIP:
ssh admin@<FGT1AdminIP>
```

On the FortiGate:
```
diagnose sniffer packet any 'host 20.1.1.x' 4
get router info routing-table all          # FG-traffic: 0/0 via port3
diagnose sys session list
```
`checkip.amazonaws.com` should show a **port3 egress EIP** (`FGTxEgressIP`), proving
SNAT through the security VPC. Verify logs arrive in FortiAnalyzer and the devices
appear in FortiManager after authorization.

---

## 9. What changed from the distributed design

| Aspect | Distributed (before) | Centralized (now) |
|---|---|---|
| GWLB endpoints | In the **customer** VPC | In the **security** VPC |
| Spoke internet edge | Customer IGW + public subnets | **None** — spoke → TGW |
| Inter-VPC transport | Direct GWLBe steering | **Transit Gateway** (appliance mode) |
| FortiGate ports | 2 (port1 admin+egress, port2 GENEVE) | **3** (port1 admin, port2 GENEVE, port3 egress) |
| Admin vs traffic | Combined on port1 | **Separated** (management subnet, root VDOM) |
| FortiGate egress | Transparent GENEVE in/out | **SNAT out port3 → IGW** |
| NAT Gateway | n/a | **None** |
| Management/logging | Optional syslog proxy → S3 | **FortiManager + FortiAnalyzer** |
| Test server access | Public EIP (ingress) | **SSM Session Manager** (egress-only) |

---

## 10. References

- AWS Networking Blog — *Centralized inspection architecture with AWS GWLB and AWS Transit Gateway*:
  https://aws.amazon.com/blogs/networking-and-content-delivery/centralized-inspection-architecture-with-aws-gateway-load-balancer-and-aws-transit-gateway/
- AWS Whitepaper — *Using GWLB with Transit Gateway for centralized network security* (appliance mode):
  https://docs.aws.amazon.com/whitepapers/latest/building-scalable-secure-multi-vpc-network-infrastructure/using-gwlb-with-tg-for-cns.html
- AWS Reference Architecture — *GWLB Centralized Egress Inspection*:
  https://docs.aws.amazon.com/reference-architecture-diagrams/latest/gwlb-centralized-egress-inspection/gwlb-centralized-egress-inspection.html
- Fortinet — *Transit gateway configuration (FortiGate Public Cloud on AWS)*:
  https://docs.fortinet.com/document/fortigate-public-cloud/8.0.0/aws-administration-guide/623749/transit-gateway-configuration
- Design source: `multizone-fortigate-aws-poc.svg` (egress-vpc: public / management / private, FortiGate eni0/1/2, FortiManager/FortiAnalyzer).
