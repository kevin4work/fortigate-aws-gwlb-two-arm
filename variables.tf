variable "region" {
  default = "ap-east-1"
}

// Availability zones for the region
variable "az1" {
  default = "ap-east-1a"
}

variable "az2" {
  default = "ap-east-1b"
}

variable "az3" {
  default = "ap-east-1c"
}

// VPC for FortiGate Security VPC
variable "vpccidr" {
  default = "10.255.32.0/20"
}

variable "publiccidraz1" {
  default = "10.255.32.0/24"
}

variable "privatecidraz1" {
  default = "10.255.33.0/24"
}

variable "publiccidraz2" {
  default = "10.255.34.0/24"
}

variable "privatecidraz2" {
  default = "10.255.35.0/24"
}

variable "publiccidraz3" {
  default = "10.255.36.0/24"
}

variable "privatecidraz3" {
  default = "10.255.37.0/24"
}

// Security VPC GWLB endpoint subnets (one per AZ). Return-to-spoke traffic
// from the FortiGates lands here and is routed to the Transit Gateway.
variable "secgwlbecidraz1" {
  default = "10.255.38.0/28"
}

variable "secgwlbecidraz2" {
  default = "10.255.38.16/28"
}

variable "secgwlbecidraz3" {
  default = "10.255.38.32/28"
}

// Security VPC Transit Gateway attachment subnets (one per AZ). Egress traffic
// arriving from the TGW is routed from here to the same-AZ GWLB endpoint.
variable "sectgwcidraz1" {
  default = "10.255.39.0/28"
}

variable "sectgwcidraz2" {
  default = "10.255.39.16/28"
}

variable "sectgwcidraz3" {
  default = "10.255.39.32/28"
}

// Security VPC management subnets (one per AZ). Dedicated admin network:
// FortiGate port1 (admin, root VDOM) plus FortiManager / FortiAnalyzer.
// PRIVATE (local VPC routes only, no IGW route); FortiGuard/license traffic is
// proxied by FortiManager via its public port2 ENI.
variable "secmgmtcidraz1" {
  default = "10.255.40.0/24"
}

variable "secmgmtcidraz2" {
  default = "10.255.41.0/24"
}

variable "secmgmtcidraz3" {
  default = "10.255.42.0/24"
}

// VPC for Testing Spoke VPC (spoke)
// Egress-only centralized inspection: the testing spoke VPC has no IGW, no public
// subnets and no GWLB endpoints. Private subnets route to the Transit Gateway.
variable "spokevpccidr" {
  default = "20.1.0.0/16"
}

variable "spokeprivatecidraz1" {
  default = "20.1.1.0/24"
}

variable "spokeprivatecidraz2" {
  default = "20.1.3.0/24"
}

variable "spokeprivatecidraz3" {
  default = "20.1.5.0/24"
}

// Testing Spoke VPC Transit Gateway attachment subnets (one per AZ)
variable "spoketgwcidraz1" {
  default = "20.1.10.0/28"
}

variable "spoketgwcidraz2" {
  default = "20.1.11.0/28"
}

variable "spoketgwcidraz3" {
  default = "20.1.12.0/28"
}

// License Type to create FortiGate-VM
// Provide the license type for FortiGate-VM Instances, either byol or payg.
variable "license_type" {
  default = "byol"
}

// BYOL License format to create FortiGate-VM
// Provide the license type for FortiGate-VM Instances, file.
variable "license_format" {
  default = "file"
}

// instance architect
// Either arm or x86
variable "arch" {
  default = "arm"
}

// instance type needs to match the architect
// c8i.xlarge is x86_64
// c8g.xlarge is arm
// For detail, refer to https://aws.amazon.com/ec2/instance-types/
variable "size" {
  default = "c8g.xlarge"
}

// ============================================
// Product versions — drive AMI discovery in the deployment region.
// The AWS provider's region scopes the data.aws_ami lookups (see ami.tf).
// Set these to versions available in your region; pin *_ami to bypass discovery.
// ============================================
variable "fortigate_version" {
  description = "FortiGate FOS version to deploy (e.g. 7.6.7). Matched against the AMI name."
  type        = string
  default     = "7.6.9"
}

variable "fortimanager_version" {
  description = "FortiManager version to deploy (e.g. 7.4.5). Matched against the AMI name."
  type        = string
  default     = "7.6.9"
}

variable "fortianalyzer_version" {
  description = "FortiAnalyzer version to deploy (e.g. 7.4.5). Matched against the AMI name."
  type        = string
  default     = "7.6.9"
}

// Optional explicit FortiGate AMI ID override. Empty = discover by
// fortigate_version + arch + license_type (see ami.tf).
variable "fgt_ami" {
  description = "FortiGate AMI ID override. Empty = discover by version/arch/license_type."
  type        = string
  default     = ""
}

//  Existing SSH Key on the AWS
variable "keyname" {
  default = "aws-demo-hk"
}

//  Admin HTTPS access port
variable "adminsport" {
  default = "443"
}

// Deploy the testing spoke VPC AND the lab Transit Gateway.
//   true  = full testing lab: create the spoke VPC, a new TGW, and manage the
//           TGW route table (0/0 -> security attachment, spoke CIDR propagated).
//   false = production: do NOT create the spoke VPC or a TGW. Attach the security
//           VPC to an EXISTING TGW (set existing_tgw_id) and manage that TGW's
//           route table yourself. Set spoke_cidrs to your real spoke CIDRs.
variable "testing_spoke_vpc" {
  type    = bool
  default = true
}

// Existing Transit Gateway to attach the security VPC to when
// testing_spoke_vpc = false (production). Required in that case; ignored when
// testing_spoke_vpc = true (a lab TGW is created instead).
variable "existing_tgw_id" {
  description = "Existing TGW ID used when testing_spoke_vpc = false. Must be set for production."
  type        = string
  default     = ""
}

// Spoke CIDRs whose return traffic must be routed back through the GENEVE
// tunnels after un-SNAT. Independent of testing_spoke_vpc: in production the
// spoke VPCs are external, so list their real CIDRs here (lab default matches
// the optional testing spoke VPC). Empty list = no spoke return routes.
variable "spoke_cidrs" {
  description = "Spoke CIDRs for the FortiGate un-SNAT return routes and the GWLBe return-to-spoke routes."
  type        = list(string)
  default     = ["20.1.0.0/16"]
}

variable "bootstrap-fgtvm" {
  // Change to your own path
  type    = string
  default = "fgtvm.conf"
}

//license files for the three fgts
variable "licenses" {
  // Change to your own byol license files
  type    = list(string)
  default = ["licenses/fgt1.lic", "licenses/fgt2.lic", "licenses/fgt3.lic"]
}

// ============================================
// FortiManager / FortiAnalyzer (central management + logging)
// Deployed once, in the AZ1 management subnet. x86_64 appliances.
// ============================================

// Optional explicit AMI ID overrides. Empty = discover by version (see ami.tf).
variable "fmg_ami" {
  description = "FortiManager AMI ID override. Empty = discover by fortimanager_version."
  type        = string
  default     = ""
}

variable "faz_ami" {
  description = "FortiAnalyzer AMI ID override. Empty = discover by fortianalyzer_version."
  type        = string
  default     = ""
}

// Instance types (x86_64; FortiManager/FortiAnalyzer have no ARM AMIs)
variable "fmg_size" {
  default = "m7i.xlarge"
}

variable "faz_size" {
  default = "m7i.xlarge"
}

// BYOL license files (license_format = "file"), or FortiFlex tokens ("token")
variable "fmg_license" {
  default = "licenses/fmg.lic"
}

variable "faz_license" {
  default = "licenses/faz.lic"
}

// Static management IPs for FortiManager / FortiAnalyzer (AZ1 mgmt subnet).
// Pinned so license registration and the FortiGate central-management /
// FortiAnalyzer log settings always reference the same admin-port private IPs.
variable "fmg_ip" {
  description = "FortiManager port1 private IP (must be inside secmgmtcidraz1)."
  type        = string
  default     = "10.255.40.156"
}

variable "faz_ip" {
  description = "FortiAnalyzer port1 private IP (must be inside secmgmtcidraz1)."
  type        = string
  default     = "10.255.40.47"
}

// FortiManager serial (from its BYOL license). Pre-trusted on the FortiGates via
// central-management "set serial-number" so the FGFM accept-serial/certificate
// prompt is skipped and the fabric is up on first login.
variable "fmg_serial" {
  description = "FortiManager serial number (matches its license / server certificate)."
  type        = string
  default     = "FMGVMSTM26009275"
}

// =====================================================================
// Private-management design: FMG is dual-homed. port1 stays in the (now
// private) mgmt subnet for fabric/update distribution; a NEW public subnet
// carries FMG port2 + EIP as the single internet edge (FortiGuard/license).
// FGT port1 and FAZ lose their EIPs; FGT port3 keeps its egress EIP.
// =====================================================================

// New public subnet for the FMG internet-facing ENI (port2).
variable "fmgpubliccidraz1" {
  description = "Public subnet (AZ1) for FortiManager port2 internet edge."
  type        = string
  default     = "10.255.43.0/24"
}

// Static private IP per ENI. Each must fall inside its subnet and avoid the
// AWS-reserved addresses (.0-.3, .255) and other pinned IPs in that subnet.
variable "fmg_port2_ip" {
  description = "FortiManager port2 private IP (inside fmgpubliccidraz1)."
  type        = string
  default     = "10.255.43.10"
}

variable "fgt1_port1_ip" {
  description = "FGT az1 port1 (mgmt) private IP."
  type        = string
  default     = "10.255.40.11"
}
variable "fgt1_port2_ip" {
  description = "FGT az1 port2 (GENEVE) private IP."
  type        = string
  default     = "10.255.33.11"
}
variable "fgt1_port3_ip" {
  description = "FGT az1 port3 (egress) private IP."
  type        = string
  default     = "10.255.32.11"
}
variable "fgt2_port1_ip" {
  description = "FGT az2 port1 (mgmt) private IP."
  type        = string
  default     = "10.255.41.11"
}
variable "fgt2_port2_ip" {
  description = "FGT az2 port2 (GENEVE) private IP."
  type        = string
  default     = "10.255.35.11"
}
variable "fgt2_port3_ip" {
  description = "FGT az2 port3 (egress) private IP."
  type        = string
  default     = "10.255.34.11"
}
variable "fgt3_port1_ip" {
  description = "FGT az3 port1 (mgmt) private IP."
  type        = string
  default     = "10.255.42.11"
}
variable "fgt3_port2_ip" {
  description = "FGT az3 port2 (GENEVE) private IP."
  type        = string
  default     = "10.255.37.11"
}
variable "fgt3_port3_ip" {
  description = "FGT az3 port3 (egress) private IP."
  type        = string
  default     = "10.255.36.11"
}

// Optional SSH bastion on the public subnet for troubleshooting. Reaches all
// Fortinet devices (mgmt/private/public ENIs) via VPC-local routes and the
// spoke web server via TGW (requires testing_spoke_vpc = true).
variable "deploy_jumphost" {
  description = "Create an SSH jump host on the FMG public subnet."
  type        = bool
  default     = true
}

variable "jumphost_instance_type" {
  description = "EC2 type for the GUI jump host (desktop + browser needs CPU/RAM)."
  type        = string
  default     = "t3.xlarge"
}

variable "jumphost_vnc_password" {
  description = "VNC/noVNC password for the jump-host desktop (max 8 chars). Required — set it in terraform.tfvars; no default is shipped."
  type        = string
}
