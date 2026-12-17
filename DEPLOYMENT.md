# Deployment Guide — From Scratch

Step-by-step instructions to deploy the centralized egress-inspection lab from an
empty AWS account to a verified, working state.

> **Architecture reference:** [ARCHITECTURE.md](./ARCHITECTURE.md) · **Overview:** [README.md](./README.md)

---

## 1. What gets deployed

| Component | Count | Notes |
|---|---|---|
| FortiGate-VM (arm, `c8g.xlarge`, FOS 7.6.9) | 3 | one per AZ; port1 admin / port2 GENEVE / port3 egress |
| FortiManager (`m7i.xlarge`, 7.6.9) | 1 | dual-homed: port1 private fabric + port2 public edge (EIP) |
| FortiAnalyzer (`m7i.xlarge`, 7.6.9) | 1 | private only (no EIP, no internet) |
| Gateway Load Balancer + 3 GWLB endpoints | 1 + 3 | cross-zone; GENEVE 6081; TCP health check 8008 |
| Transit Gateway | 0 or 1 | created only when `testing_spoke_vpc = true`; else the security VPC attaches to `existing_tgw_id` (appliance mode ON) |
| GUI jump host (Ubuntu 24.04 + noVNC, `t3.xlarge`) | 1 | bastion to reach private device GUIs/SSH |
| Testing spoke VPC + Apache test server | optional | `testing_spoke_vpc = true`; SSM-managed, no public IP |
| S3 bootstrap bucket + IAM role + S3 gateway endpoint | 1 each | delivers FGT config + license (see §6) |

> **Production mode (`testing_spoke_vpc = false`):** no spoke VPC, Apache server, or
> new TGW is created. The security VPC attaches to your **existing** TGW
> (`existing_tgw_id`, required). You own that TGW's routing and the spoke routing:
> - **Spoke → internet:** in the TGW route table used by the **spoke** attachment(s),
>   add `0.0.0.0/0 → security attachment` (associate the security attachment with that
>   RT if needed). Each real spoke VPC's subnet route tables need `0.0.0.0/0 → TGW`.
> - **Return → spoke:** in the TGW route table associated with the **security**
>   attachment, ensure the spoke CIDRs route back to the spoke attachment(s)
>   (propagation or static). With one shared RT both directions live in it; with
>   separate RTs the `0/0` and the spoke-return routes belong to different RTs.
> - Set `spoke_cidrs` to your real spoke CIDRs (used for the FGT un-SNAT and GWLBe
>   return routes).

---

## 2. Prerequisites

1. **Tools**
   - Terraform ≥ 1.0 (`terraform version`)
   - AWS CLI v2 (`aws --version`)
   - An SSH client (`ssh`, `scp`); `expect` is helpful for first-login automation.
     `sshpass` is needed **on the jump host** for the scripted password change — it is
     not preinstalled; §5b installs it.
2. **AWS account & authentication**
   - An AWS account with permission to create VPCs, EC2, GWLB, TGW, S3, IAM.
   - An SSO profile (default `fortinet-admin`) or access keys. Log in:
     ```sh
     aws sso login --profile fortinet-admin
     aws sts get-caller-identity --profile fortinet-admin   # verify
     ```
   - To use a different profile, edit `provider.tf`.
3. **AWS Marketplace terms** — accept the **FortiGate**, **FortiManager** and
   **FortiAnalyzer** BYOL product terms in this account/region before launching.
   Pinning `fgt_ami` / `fmg_ami` / `faz_ami` only bypasses AMI *discovery* — you must
   still accept the Marketplace terms to launch any of these AMIs.
4. **SSH key pair** — create/import an EC2 key pair in the deployment region; note
   its name for `keyname` in tfvars. Keep the private `.pem` locally (it is gitignored).
5. **BYOL license files** — place your licenses under `licenses/`:
   ```
   licenses/fgt1.lic  licenses/fgt2.lic  licenses/fgt3.lic
   licenses/fmg.lic   licenses/faz.lic
   ```
   (FortiFlex tokens are also supported via `license_format = "token"`.)
6. **Region/AZs** — the reference lab uses `ap-east-1` (HK) with `ap-east-1a/b/c`.
   Confirm the Fortinet AMI versions exist in your region (see `ami.tf`):
   ```sh
   aws ec2 describe-images --profile fortinet-admin --region ap-east-1 \
     --owners aws-marketplace --filters "Name=name,Values=*FortiGate*7.6.9*" \
     --query "Images[].{Name:Name,Id:ImageId,Arch:Architecture}" --output table
   ```

---

## 3. Configure variables

```sh
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars`. Key settings:

| Variable | Purpose |
|---|---|
| `region`, `az1/2/3` | deployment region and AZs |
| `keyname` | your EC2 SSH key pair name |
| `license_type`, `license_format`, `arch`, `size` | `byol` / `file` / `arm` / `c8g.xlarge` |
| `fortigate_version`, `fortimanager_version`, `fortianalyzer_version` | drive AMI discovery |
| `licenses`, `fmg_license`, `faz_license` | paths to your `.lic` files |
| `fmg_serial` | **must match your FortiManager license serial** (FGTs pre-trust it) |
| `testing_spoke_vpc` | `true` = lab (spoke + Apache + **new TGW**); `false` = production (**no** spoke/TGW) |
| `existing_tgw_id` | existing TGW to attach the security VPC to when `testing_spoke_vpc = false` (required for production) |
| `spoke_cidrs` | spoke CIDRs for the FGT un-SNAT **and GWLBe return** routes (real spokes in production) |
| `deploy_jumphost`, `jumphost_instance_type` | GUI bastion |
| `jumphost_vnc_password` | **required** — set your own (max 8 chars); no default shipped |
| `vpccidr`, `*cidraz*`, `fmg_ip`, `faz_ip`, `fgtN_portM_ip` | network/IP plan (defaults match the example — a consistent `10.255.x` set) |

> The variable defaults in `variables.tf` form a consistent `10.255.x` plan (each
> pinned IP falls inside its subnet), matching `terraform.tfvars.example`. Still start
> from the example and set your own `keyname`, license paths, `fmg_serial` and
> `jumphost_vnc_password`. If you change the IP plan, keep it coherent (pinned IPs
> inside their subnets, subnets inside `vpccidr`).

---

## 4. Deploy

```sh
terraform init
terraform plan -out=tfplan        # lab mode ~138 resources; production ~112
terraform apply tfplan
```

Apply takes ~10–15 min (TGW/GWLB provisioning). In **lab mode** there is also a
built-in 3-minute FortiGate readiness wait before the Apache server is created
(skipped in production). When it finishes, note the outputs:

```sh
terraform output
```

Useful outputs: `JumpHostPublicIP`, `FortiManagerPublicIP`, `FGT{1,2,3}MgmtIP`
(private), `FGT{1,2,3}EgressIP`, `FortiAnalyzerPrivateIP`, `ApacheServerInstanceId`,
and `Password_for_FGT1/2/3/FMG/FAZ` (the initial admin passwords = instance IDs).

---

## 5. First-boot appliance setup (manual)

Fortinet appliances boot with **admin password = the instance ID** and require a
password change at first login. FortiManager additionally stops at a **EULA prompt**.

### 5a. FortiManager EULA (do this first)
On first boot FMG waits at a console prompt: `Please login... (Press 'a' to accept)`.
**SSH/HTTPS stay down until the EULA is accepted.** Accept it via the **EC2 serial
console** (enable serial-console access for the account if needed) or the console,
press `a`, then set the admin password.

### 5b. Set admin passwords
For each appliance (FGT1/2/3, FMG, FAZ), log in with `admin` / `<instance-id>` and
set a new password. The enforced policy is: **≥12 chars, 1 upper, 1 lower, 1 digit,
1 non-alphanumeric, not reused** (e.g. `ChangeMe123!`).

> **Gotcha:** FortiGate forces the password change only on **non-interactive
> (stdin-piped) SSH sessions**. An interactive/`expect` (pty) session skips straight
> to the CLI but **blocks config commands** (`Unknown action`) until the change is
> done. The reliable scripted path is to pipe the new password twice into a
> non-pty login:
> ```sh
> # one-time: sshpass is NOT preinstalled on the jump host — install it first
> ssh -i <key> ubuntu@<JumpHostPublicIP> 'sudo apt-get update && sudo apt-get install -y sshpass'
> # then, via the jump host; answers "New Password:" + "Confirm Password:"
> # (use a policy-compliant password: >=12 chars, upper/lower/digit/symbol)
> ssh -i <key> ubuntu@<JumpHostPublicIP> \
>   "sshpass -p '<instance-id>' ssh -o StrictHostKeyChecking=no admin@<FGT-MgmtIP>" \
>   <<< $'ChangeMe123!\nChangeMe123!'
> ```
> FMG/FAZ request the change at the SSH auth layer; an interactive `expect` session
> (or the GUI) answers those prompts.

---

## 6. How bootstrap is delivered (important)

- **FortiGate:** the BYOL license (~13.7 KB) pushes config+license past the EC2
  user-data limit, and FortiOS **ignores gzip-compressed user-data**. So FGT
  config+license are delivered via **S3** (Fortinet's official pattern,
  `s3bootstrap.tf`): a tiny JSON user-data `{bucket,region,license,config}` + an IAM
  instance profile (`s3:GetObject`/`ListBucket`) + an **S3 gateway VPC endpoint**
  (FGT port1 has no internet). FortiOS fetches and applies them at boot.
- **FortiManager / FortiAnalyzer:** plain-text MIME cloud-init (fits the limit).
  The **FAZ license validates offline** (local validation of a purchased license) —
  no internet needed.

**Re-injecting the FAZ license manually** (only if it shows evaluation/invalid; it is
normally applied at boot). Through the jump host, on the FAZ CLI:
```
execute add-vm-license "<full contents of licenses/faz.lic on ONE line, in double quotes>"
```
The argument must be the **whole file** (the `-----BEGIN/END FAZ VM LICENSE-----`
markers + base64) collapsed to a single line and **double-quoted**. The bare base64
key is rejected (`License was not valid`), and an unquoted value fails with
`command parse error before 'license'` (the markers contain spaces). FAZ accepts it
and reboots to validate. Equivalent GUI path: **System Settings → Dashboard → License
Information → Upload**. Verify with `get system status` (`License Status: Valid`).

If a FortiGate comes up **factory-fresh** (hostname `FortiGate-ARM64-AWS`, evaluation
serial `FGVMEV…`, GWLB target unhealthy), the bootstrap did not apply — check the S3
objects, the IAM instance profile, and that user-data is the JSON pointer (not gzip).
See §9.

---

## 7. Access the devices

There is **no admin EIP on FGT port1 or FAZ** (private management design). Reach them
through the jump host or the FMG public edge.

> **Production:** the jump host has no route to real spoke CIDRs by default
> (`jumphost_to_customer` is lab-only). To reach real spokes from the jump host, add a
> route `<spoke CIDR> → existing TGW` in the FMG-public route table.

### GUI via the jump host (noVNC)
```sh
ssh -i <key> -L 6080:localhost:6080 ubuntu@<JumpHostPublicIP>
# open http://localhost:6080/vnc.html  (VNC password = jumphost_vnc_password)
```
In the desktop browser: `https://10.255.40.11` (FGT1), `https://10.255.40.156` (FMG),
`https://10.255.40.47` (FAZ), etc.

### SSH via the jump host (ProxyJump)
```sh
ssh -i <key> -J ubuntu@<JumpHostPublicIP> admin@<FGT1MgmtIP>
```

### FortiManager public edge
`https://<FortiManagerPublicIP>` (admin) and `:8082` (FGT GUI-proxy).

---

## 8. Authorize FortiGates & verify

1. **Authorize** the three FortiGates in **FortiManager** (Device Manager) and
   **FortiAnalyzer** so config push and logs are accepted. (FGTs register via FGFM
   to `fmg_ip` and send OFTP logs to `faz_ip`.)
2. **GWLB target health** — all three should be `healthy`:
   ```sh
   # the target-group name has a random suffix — discover it by the security VPC
   # (use the FGTVPC output for <FGTVPC>)
   TG=$(aws elbv2 describe-target-groups --profile fortinet-admin --region ap-east-1 \
        --query "TargetGroups[?VpcId=='<FGTVPC>'].TargetGroupArn | [0]" --output text)
   aws elbv2 describe-target-health --target-group-arn "$TG" \
        --profile fortinet-admin --region ap-east-1 --output table
   ```
3. **End-to-end egress test** from the spoke Apache server (egress is inspected):
   ```sh
   ssh -i <key> -J ubuntu@<JumpHostPublicIP> ec2-user@<ApacheServerPrivateIP> \
     'curl -s https://checkip.amazonaws.com'
   ```
   The returned IP **must be one of `FGT{1,2,3}EgressIP`** — proving the path
   spoke → TGW → GWLB → FortiGate SNAT → internet.
   **Production:** run the same `curl -s https://checkip.amazonaws.com` from an
   instance in a real spoke VPC; the returned IP must likewise be an FGT egress EIP.
4. On a FortiGate (FG-traffic VDOM): `get router info routing-table all`
   (`0/0 via port3`), `diagnose sys session list`, and confirm logs arrive in FAZ.

---

## 9. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| FGT factory-fresh, eval serial, GWLB target `Target.Timeout` | Bootstrap not applied. Verify S3 objects + IAM profile + JSON user-data (§6). Never use `gzip=true` cloud-init for Fortinet. |
| `terraform apply` rejects FGT user-data length | Licenses exceed the user-data cap — use the S3 bootstrap (already wired in `s3bootstrap.tf`). |
| FMG SSH/HTTPS down after boot | EULA not accepted (§5a). Accept via serial console. |
| `Unknown action` on FGT config commands | First-login password change still pending (§5b). Complete it on a non-pty session. |
| FGT license stuck `Pending` | License validation path — FMG must be licensed/authorized; check `central-management` and FortiGuard reachability via FMG. |
| FGT port1 SSH/HTTPS closed, but its GWLB target is healthy | FortiGate hung after the license-install reboot (console lacks the `License registration … VALID` line). Stop/start the instance to re-apply the bootstrap config; get FMG fully up so registration completes. |
| `-J` SSH gives `Permission denied (publickey)` on the jump hop | `-J` doesn't pass `-i` to the jump hop. Run `ssh-add <key>` once, or use `-o ProxyCommand="ssh -i <key> -W %h:%p ubuntu@<JUMP>"`. |
| Spoke egress returns no IP / wrong IP | GWLB targets unhealthy, or spoke route/TGW appliance mode mis-set. Check §8.2 and route tables. |
| Apache `httpd` missing / SSM offline | The spoke has no internet until inspection works; once egress is up, install/start `httpd` and the SSM agent. |

---

## 10. Destroy

```sh
terraform destroy
```

The S3 bootstrap bucket has `force_destroy = true`, so it is removed even with the
license/config objects inside.