// =====================================================================
// AMI discovery by product version, scoped to the provider's region.
//
// Each lookup is bypassed when the corresponding *_ami override is set.
// The name-filter patterns below follow Fortinet's AWS Marketplace naming
// and may need adjustment for your region. To see the exact AMI names:
//
//   aws ec2 describe-images --profile fortinet-admin --region ap-east-1 \
//     --owners aws-marketplace \
//     --filters "Name=name,Values=*FortiGate*7.6.7*" \
//     --query "Images[].{Name:Name,Id:ImageId,Arch:Architecture}" --output table
//
// (swap FortiGate/FortiManager/FortiAnalyzer and the version as needed).
// If a pattern returns nothing, adjust the filter or pin the *_ami variable.
// =====================================================================

// ---------------- FortiGate ----------------
// Filtered by version + license_type (BYOL/PAYG) + architecture (arm/x86).
data "aws_ami" "fortigate" {
  count       = var.fgt_ami == "" ? 1 : 0
  most_recent = true
  owners      = ["aws-marketplace"]

  filter {
    name   = "name"
    values = ["*FortiGate*${var.fortigate_version}*"]
  }
  filter {
    name   = "name"
    values = [var.license_type == "payg" ? "*ONDEMAND*" : "*AWS build*"]
  }
  filter {
    name   = "architecture"
    values = [var.arch == "arm" ? "arm64" : "x86_64"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
}

// ---------------- FortiManager ----------------
data "aws_ami" "fortimanager" {
  count       = var.fmg_ami == "" ? 1 : 0
  most_recent = true
  owners      = ["aws-marketplace"]

  filter {
    name   = "name"
    values = ["*FortiManager*${var.fortimanager_version}*"]
  }
  filter {
    name   = "name"
    values = [var.license_type == "payg" ? "*ONDEMAND*" : "*AWS build*"]
  }
  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
}

// ---------------- FortiAnalyzer ----------------
data "aws_ami" "fortianalyzer" {
  count       = var.faz_ami == "" ? 1 : 0
  most_recent = true
  owners      = ["aws-marketplace"]

  filter {
    name   = "name"
    values = ["*FortiAnalyzer*${var.fortianalyzer_version}*"]
  }
  filter {
    name   = "name"
    values = [var.license_type == "payg" ? "*ONDEMAND*" : "*AWS build*"]
  }
  filter {
    name   = "architecture"
    values = ["x86_64"]
  }
  filter {
    name   = "state"
    values = ["available"]
  }
}

locals {
  fgt_ami_id = var.fgt_ami != "" ? var.fgt_ami : data.aws_ami.fortigate[0].id
  fmg_ami_id = var.fmg_ami != "" ? var.fmg_ami : data.aws_ami.fortimanager[0].id
  faz_ami_id = var.faz_ami != "" ? var.faz_ami : data.aws_ami.fortianalyzer[0].id
}
