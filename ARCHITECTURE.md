# Centralized Egress Inspection — FortiGate + AWS GWLB + Transit Gateway

Three FortiGate-VMs (one per AZ, `ap-east-1` HK) inspect **all egress traffic** from a
testing spoke VPC. Traffic leaves the spoke through a **Transit Gateway (TGW)**, is
steered into the **security VPC** through a **Gateway Load Balancer (GWLB)** to a
FortiGate, which **SNATs out port3 to the internet**. There is no NAT Gateway and the
spoke VPC has no internet edge of its own.

**Admin is separated from traffic.** Each FortiGate has three ENIs:

| ENI | Subnet | Role | FGT port | VDOM | Public IP |
|---|---|---|---|---|---|
| eni0 | **management** | admin (SSH/HTTPS), FMG/FAZ | **port1** | **root** (admin) | **none** (private) |
| eni1 | **private** | GENEVE → GWLB | **port2** | FG-traffic | none |
| eni2 | **public** | egress SNAT → IGW | **port3** | FG-traffic | **egress EIP** |

**FortiManager** (central management) and **FortiAnalyzer** (central logging) run once
in the AZ1 management subnet. The management network is **private**: FMG is dual-homed
with a public **port2** internet edge, FAZ has no internet, and a **GUI jump host**
(noVNC) reaches the private device GUIs/SSH.

---

## 1. Logical topology

```mermaid
flowchart TB
    subgraph SPOKE["Testing Spoke VPC — 20.1.0.0/16 — no IGW, no GWLBe"]
        AP["Apache test server<br/>private-az1 20.1.1.0/24<br/>0.0.0.0/0 → TGW"]
        CT["TGW attachment subnets<br/>(local route only)"]
        AP --> CT
    end

    subgraph TGW["Transit Gateway — appliance mode ON (security attachment)"]
        TR["TGW RT: 0/0 → security att<br/>20.1.0.0/16 → spoke att"]
    end

    subgraph SEC["Security VPC — 10.255.32.0/20"]
        ST["TGW subnets<br/>0/0 → same-AZ GWLBe"]
        GE["GWLB endpoints (per AZ)<br/>20.1.0.0/16 → TGW"]
        LB["GWLB — cross-zone, 3 targets"]
        subgraph FG["FortiGate 1 / 2 / 3"]
            P2["port2 GENEVE (private)<br/>FG-traffic VDOM"]
            P3["port3 egress (public)<br/>FG-traffic VDOM<br/>policy awszone → port3, NAT"]
            P1["port1 admin (management)<br/>root VDOM — private, no EIP"]
            P2 --> P3
        end
        MGMT["management subnet (PRIVATE)<br/>FMG port1 + FAZ + FGT port1 (AZ1)"]
        FMGP["FMG public subnet<br/>FMG port2 edge + EIP + jump host"]
        IGW["Internet Gateway"]
        S3["S3 gateway endpoint<br/>FGT bootstrap fetch"]
        ST --> GE --> LB --> P2
        P3 --> IGW
        P1 ---|"FGFM 541 / OFTP 514"| MGMT
        FMGP -->|"FortiGuard / license / admin"| IGW
        P1 -.->|"bootstrap config + license"| S3
    end

    NET["Internet"]
    CT --> TR --> ST
    IGW --> NET
    GE -.->|"return 20.1.0.0/16"| TR
    TR -.->|"return"| CT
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
                          │  FGT port3   │  PUBLIC subnet 10.255.32.0/24 (egress EIP)
                          │ FG-traffic   │  ⑥ SNAT 20.1.1.x → port3 IP
                          └──────▲───────┘
                                 │  firewall policy: awszone → port3 (NAT)
                          ┌──────┴───────┐
                          │  FGT port2   │  PRIVATE subnet 10.255.33.0/24
                          │  GENEVE ×3   │  ⑤ inspect
                          └──────▲───────┘
                                 │  GENEVE
                          ┌──────┴───────┐
                          │     GWLB     │  cross-zone, 3 FortiGate targets
                          └──────▲───────┘
                                 │
                          ┌──────┴───────┐
                          │  GWLBe-az1   │  gwlbe subnet 10.255.38.0/28
                          └──────▲───────┘  RT: 20.1.0.0/16 → TGW  (return ④)
                                 │  ③ 0.0.0.0/0 → GWLBe-az1
                          ┌──────┴───────┐
                          │  TGWsub-az1  │  tgw subnet 10.255.39.0/28
                          └──────▲───────┘  RT: 0.0.0.0/0 → GWLBe-az1
                                 │
                          ┌──────┴───────┐
                          │ TRANSIT GW   │  RT: 0/0 → security att (appliance mode)
                          └──────▲───────┘      20.1.0.0/16 → spoke att
                                 │  ② 0.0.0.0/0 → TGW
                          ┌──────┴───────┐
                          │ private-az1  │  testing spoke VPC 20.1.1.0/24
                          │  [Apache]    │  RT: 0.0.0.0/0 → TGW
                          └──────────────┘  ① packet dst = internet
```

---

## 3. Subnet layout (reference lab values)

### Security VPC — `10.255.32.0/20` (`vpccidr`)

| Purpose | AZ1 | AZ2 | AZ3 | Variable |
|---|---|---|---|---|
| Public — FGT **port3** egress (SNAT → IGW) | `10.255.32.0/24` | `10.255.34.0/24` | `10.255.36.0/24` | `publiccidrazN` |
| Private — FGT **port2** GENEVE + GWLB nodes | `10.255.33.0/24` | `10.255.35.0/24` | `10.255.37.0/24` | `privatecidrazN` |
| **Management** (private) — FGT **port1** + FMG/FAZ | `10.255.40.0/24` | `10.255.41.0/24` | `10.255.42.0/24` | `secmgmtcidrazN` |
| GWLB endpoint | `10.255.38.0/28` | `10.255.38.16/28` | `10.255.38.32/28` | `secgwlbecidrazN` |
| TGW attachment | `10.255.39.0/28` | `10.255.39.16/28` | `10.255.39.32/28` | `sectgwcidrazN` |
| **FMG public** — FMG **port2** edge + jump host | `10.255.43.0/24` | — | — | `fmgpubliccidraz1` |

> FMG + FAZ are deployed once, in **AZ1**. Pinned IPs: FMG port1 `10.255.40.156`,
> FMG port2 `10.255.43.10`, FAZ `10.255.40.47`; FGT*N* port1/2/3 =
> `10.255.4{0,1,2}.11` / `10.255.3{3,5,7}.11` / `10.255.3{2,4,6}.11`.

### Testing Spoke VPC — `20.1.0.0/16` (`spokevpccidr`)

| Purpose | AZ1 | AZ2 | AZ3 | Variable |
|---|---|---|---|---|
| Private workloads | `20.1.1.0/24` | `20.1.3.0/24` | `20.1.5.0/24` | `spokeprivatecidrazN` |
| TGW attachment | `20.1.10.0/28` | `20.1.11.0/28` | `20.1.12.0/28` | `spoketgwcidrazN` |

---

## 4. Route tables

### Testing Spoke VPC
| Route table | Subnets | Routes |
|---|---|---|
| `spoke-private-rt` | private-az1/2/3 | `0.0.0.0/0 → TGW` |
| main (local) | TGW attachment subnets | local only |

### Transit Gateway (single RT `inspection-tgw-rt`)
| Destination | Target | Source |
|---|---|---|
| `0.0.0.0/0` | security VPC attachment | static |
| `20.1.0.0/16` | spoke VPC attachment | propagated |

Spoke attachment: associated + propagates. Security attachment: associated,
propagation off, **appliance mode ON**.

### Security VPC
| Route table | Subnets | Routes |
|---|---|---|
| `fgtvm-public-rt` | public-az1/2/3 (port3) | `0.0.0.0/0 → IGW` |
| `fmg-public-rt` | fmg-public-az1 (FMG port2, jump host) | `0.0.0.0/0 → IGW` (+ `spoke CIDR → TGW` when jump host + spoke deployed) |
| **`management-rt`** | management-az1/2/3 (port1, FMG port1, FAZ) | **PRIVATE — local only, NO internet route** |
| main (local) | private-az1/2/3 (port2 + GWLB) | local only |
| `gwlbe-rt` | gwlbe-az1/2/3 | `20.1.0.0/16 → TGW` |
| `tgw-rt-azN` | tgw-azN | `0.0.0.0/0 → GWLBe-azN` |

> An **S3 gateway VPC endpoint** is attached to the management/public RTs so FGTs can
> fetch their bootstrap config + license from S3 without internet on port1.

---

## 5. Data-plane traffic flow

### Egress (spoke → internet)
1. Apache (`20.1.1.x`) → internet destination.
2. Spoke `spoke-private-rt`: `0/0 → TGW`.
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
5. TGW RT `20.1.0.0/16 → spoke attachment` → spoke → Apache.

**Stateful-safe:** the FortiGate owns both directions in one SNAT session, so the
reverse packet always returns to the same FortiGate (its port3 EIP). TGW appliance
mode + GWLB per-flow stickiness keep the AZ consistent.

---

## 6. Management plane (private; admin separated from traffic)

- **port1** lives in the **root** (admin) VDOM, in the **private** management subnet —
  **no EIP, no internet route**. You reach FGT/FMG/FAZ admin via the **jump host**
  (SSH ProxyJump or noVNC) or the **FMG public edge**.
- **FortiManager is dual-homed:** **port1** (`10.255.40.156`, private fabric) for
  FGFM/update distribution to FGT/FAZ; **port2** (`10.255.43.10`, public subnet + EIP)
  is the **single internet edge** for FortiGuard, license validation and admin.
- **FortiAnalyzer** (`10.255.40.47`) is **private only** (no EIP, no internet). Its
  purchased BYOL license **validates offline** (local validation) via cloud-init.
- **FortiGuard for FGTs** is proxied through FMG (`central-management` server-list →
  FMG; `include-default-servers disable`), since port1 has no direct internet.
- **FortiManager registration:** each FGT registers via `config system central-management`
  (`type fortimanager`, `fmg <FMG-port1-IP>`, `serial-number <FMG-serial>`) over **FGFM/541**.
- **FortiAnalyzer logging:** `config log fortianalyzer setting` (`server <FAZ-IP>`,
  `reliable enable`, OFTP/514). FG-traffic has a static route to the management subnet
  via port2 so it can reach FAZ.
- **Jump host:** Ubuntu + noVNC on the FMG public subnet (EIP). Tunnel
  `ssh -L 6080:localhost:6080 ubuntu@<JumpHostPublicIP>`, open
  `http://localhost:6080/vnc.html`, browse private device GUIs.

> **Manual steps after first boot:** complete the admin **password change** on every
> appliance, accept the **FMG EULA** (console), then **authorize the three FortiGates**
> in FortiManager and FortiAnalyzer. See [DEPLOYMENT.md §5–§8](./DEPLOYMENT.md).

---

## 7. FortiGate bootstrap

**Delivery (S3):** FGT config + BYOL license exceed the EC2 user-data limit, and FortiOS
ignores gzip user-data, so they are delivered via **S3** (`s3bootstrap.tf`, Fortinet's
official pattern): JSON user-data `{bucket,region,license,config}` + IAM instance
profile + S3 gateway endpoint. FMG/FAZ use plain-text MIME cloud-init.

**Config (`fgtvm.conf`):**
- **VDOMs:** `root` = admin/management (port1), with **`set vdom-type admin`** so
  `FG-traffic` (port2 + port3) is created automatically on a fresh deploy.
- **GENEVE:** three interfaces on port2 (one per GWLB node / AZ) → zone `awszone`
  (supports GWLB cross-zone).
- **Firewall policy:** `awszone → port3`, `nat enable`, `logtraffic all`.
- **Static routes (FG-traffic):** default `0/0 via port3` (egress); spoke CIDR via the
  GENEVE tunnels (un-SNAT return); other-AZ private subnets + management subnet via port2.
- **Health check:** GWLB TCP probe to port **8008** (`probe-response http-probe` on port2).
- **Logging / management:** FAZ server + FMG central-management (FortiGuard via FMG).

---

## 8. Testing

```sh
aws sso login --profile fortinet-admin
terraform apply                       # testing_spoke_vpc = true

# Egress test from the spoke (via the jump host; egress is inspected):
ssh -i <key> -J ubuntu@<JumpHostPublicIP> ec2-user@<ApacheServerPrivateIP> \
  'curl -s https://checkip.amazonaws.com'   # source = a FortiGate port3 EGRESS EIP

# Admin login (root VDOM) via the jump host (port1 has no EIP):
ssh -i <key> -J ubuntu@<JumpHostPublicIP> admin@<FGT1MgmtIP>
```

On the FortiGate (FG-traffic VDOM):
```
diagnose sniffer packet any 'host 20.1.1.x' 4
get router info routing-table all          # FG-traffic: 0/0 via port3
diagnose sys session list
```
`checkip.amazonaws.com` should show a **port3 egress EIP** (`FGTxEgressIP`), proving
SNAT through the security VPC. Verify all 3 GWLB targets are `healthy`, logs arrive in
FortiAnalyzer, and the devices appear in FortiManager after authorization.

---

## 9. What changed from the distributed design

| Aspect | Distributed (before) | Centralized (now) |
|---|---|---|
| GWLB endpoints | In the **spoke** VPC | In the **security** VPC |
| Spoke internet edge | Spoke IGW + public subnets | **None** — spoke → TGW |
| Inter-VPC transport | Direct GWLBe steering | **Transit Gateway** (appliance mode) |
| FortiGate ports | 2 (port1 admin+egress, port2 GENEVE) | **3** (port1 admin, port2 GENEVE, port3 egress) |
| Admin vs traffic | Combined on port1 | **Separated** (private management subnet, root VDOM) |
| FortiGate egress | Transparent GENEVE in/out | **SNAT out port3 → IGW** |
| NAT Gateway | n/a | **None** |
| Management/logging | Optional syslog proxy → S3 | **FortiManager + FortiAnalyzer** (private mgmt, FMG public edge) |
| Admin access | port1 admin EIP | **Jump host (noVNC/SSH) + FMG public edge** (no port1 EIP) |
| FGT bootstrap | cloud-init user-data | **S3** (license exceeds user-data limit) |
| Test server access | Public EIP (ingress) | **SSM Session Manager** (egress-only) |

---

## 10. References

- AWS Networking Blog — *Centralized inspection architecture with AWS GWLB and AWS Transit Gateway*:
  https://aws.amazon.com/blogs/networking-and-content-delivery/centralized-inspection-architecture-with-aws-gateway-load-balancer-and-aws-transit-gateway/
- AWS Whitepaper — *Using GWLB with Transit Gateway for centralized network security* (appliance mode):
  https://docs.aws.amazon.com/whitepapers/latest/building-scalable-secure-multi-vpc-network-infrastructure/using-gwlb-with-tg-for-cns.html
- Fortinet — *fortigate-terraform-deploy* (S3 bootstrap reference, aws/7.6/gwlb-crossaz):
  https://github.com/fortinet/fortigate-terraform-deploy
- Fortinet — *Transit gateway configuration (FortiGate Public Cloud on AWS)*:
  https://docs.fortinet.com/document/fortigate-public-cloud/8.0.0/aws-administration-guide/623749/transit-gateway-configuration
- Design source: `multizone-fortigate-aws-poc.svg`.