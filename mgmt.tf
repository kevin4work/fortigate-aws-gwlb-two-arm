// =====================================================================
// FortiManager + FortiAnalyzer — central management & logging
// Deployed once, in the AZ1 management subnet (x86_64 appliances).
// FortiGates register to FortiManager (FGFM/541) and send logs to
// FortiAnalyzer (OFTP/514) over the management network via port1.
//
// NOTE: FortiManager/FortiAnalyzer are AWS Marketplace products. You must
// accept the marketplace terms in this account before launching. AMIs are
// discovered by fortimanager_version / fortianalyzer_version in ami.tf;
// set fmg_ami / faz_ami to pin exact AMI IDs.
// =====================================================================

// Management SG for FortiManager / FortiAnalyzer
resource "aws_security_group" "mgmt_allow" {
  name        = "FMG FAZ Allow"
  description = "Admin + FortiGate management/logging to FortiManager/FortiAnalyzer"
  vpc_id      = aws_vpc.fgtvm-vpc.id

  // Admin SSH/HTTPS
  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "6"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "6"
    cidr_blocks = ["0.0.0.0/0"]
  }
  // FGFM (FortiGate -> FortiManager) and OFTP/syslog (FortiGate -> FortiAnalyzer)
  ingress {
    from_port   = 541
    to_port     = 541
    protocol    = "6"
    cidr_blocks = [var.vpccidr]
  }
  // FortiGuard update distribution (FortiGate -> FortiManager built-in FDS)
  ingress {
    from_port   = 8890
    to_port     = 8890
    protocol    = "6"
    cidr_blocks = [var.vpccidr]
  }
  ingress {
    from_port   = 514
    to_port     = 514
    protocol    = "6"
    cidr_blocks = [var.vpccidr]
  }
  ingress {
    from_port   = 514
    to_port     = 514
    protocol    = "17"
    cidr_blocks = [var.vpccidr]
  }
  ingress {
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = [var.vpccidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "FMG FAZ Allow"
  }
}

// FMG public-edge SG (port2): admin + FortiGate GUI-proxy from internet, egress all.
resource "aws_security_group" "fmg_public_allow" {
  name        = "FMG Public Allow"
  description = "Admin + FGT GUI-proxy to FortiManager public port2; internet egress"
  vpc_id      = aws_vpc.fgtvm-vpc.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "6"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    from_port   = 443
    to_port     = 443
    protocol    = "6"
    cidr_blocks = ["0.0.0.0/0"]
  }
  // FortiManager GUI proxy to managed FortiGates (fgt-gui-proxy-port)
  ingress {
    from_port   = 8082
    to_port     = 8082
    protocol    = "6"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "FMG Public Allow"
  }
}

// ---------------- FortiManager ----------------
data "cloudinit_config" "fmg" {
  gzip          = false
  base64_encode = false

  part {
    filename     = "config"
    content_type = "text/x-shellscript"
    content      = <<-EOF
      config system global
      set hostname FortiManager
      set management-port 443
      set fgfm-allow-vm enable
      end
      config system admin setting
      set allow-register enable
      set unreg_dev_opt add_allow_service
      end
      config system interface
      edit port1
      set mode dhcp
      set defaultgw disable
      set allowaccess ping https ssh fabric
      set serviceaccess fgtupdates webfilter-antispam
      next
      end
      config system interface
      edit port2
      set mode dhcp
      set allowaccess ping https ssh
      next
      end
      config system route
      edit 1
      set device port1
      set dst ${split("/", var.vpccidr)[0]} ${cidrnetmask(var.vpccidr)}
      set gateway ${cidrhost(var.secmgmtcidraz1, 1)}
      next
      end
    EOF
  }

  part {
    filename     = "license"
    content_type = "text/plain"
    content      = var.license_format == "token" ? "LICENSE-TOKEN:${chomp(file("${var.fmg_license}"))} INTERVAL:4 COUNT:4" : "${file("${var.fmg_license}")}"
  }
}

// FMG port1 (private mgmt): fabric + FortiGuard update distribution to FGT/FAZ.
resource "aws_network_interface" "fmg_eth0" {
  description = "fmg-port1-fabric"
  subnet_id   = aws_subnet.mgmtsubnetaz1.id
  private_ips = [var.fmg_ip]
}

// FMG port2 (public): single internet edge (FortiGuard / license) + admin.
resource "aws_network_interface" "fmg_eth1" {
  description = "fmg-port2-public"
  subnet_id   = aws_subnet.fmgpublicsubnetaz1.id
  private_ips = [var.fmg_port2_ip]
}

resource "aws_network_interface_sg_attachment" "fmg_eth0_sg" {
  security_group_id    = aws_security_group.mgmt_allow.id
  network_interface_id = aws_network_interface.fmg_eth0.id
}

resource "aws_network_interface_sg_attachment" "fmg_eth1_sg" {
  security_group_id    = aws_security_group.fmg_public_allow.id
  network_interface_id = aws_network_interface.fmg_eth1.id
}

resource "aws_instance" "fortimanager" {
  ami               = local.fmg_ami_id
  instance_type     = var.fmg_size
  availability_zone = var.az1
  key_name          = var.keyname

  user_data                   = data.cloudinit_config.fmg.rendered
  user_data_replace_on_change = false

  // Both ENIs present at first boot so the bootstrap can configure port1+port2.
  network_interface {
    network_interface_id = aws_network_interface.fmg_eth0.id
    device_index         = 0
  }
  network_interface {
    network_interface_id = aws_network_interface.fmg_eth1.id
    device_index         = 1
  }

  ebs_block_device {
    device_name = "/dev/sdb"
    volume_size = 500
    volume_type = "gp3"
  }

  tags = {
    Name = "FortiManager"
  }
}

// EIP lives on port2 (public edge), not port1.
resource "aws_eip" "FMGPublicIP" {
  depends_on        = [aws_instance.fortimanager]
  domain            = "vpc"
  network_interface = aws_network_interface.fmg_eth1.id

  tags = {
    Name = "FortiManager-EIP"
  }
}

// ---------------- FortiAnalyzer ----------------
data "cloudinit_config" "faz" {
  gzip          = false
  base64_encode = false

  part {
    filename     = "config"
    content_type = "text/x-shellscript"
    content      = <<-EOF
      config system global
      set hostname FortiAnalyzer
      set management-port 443
      end
      config system admin setting
      set allow-register enable
      set unreg_dev_opt add_allow_service
      end
      config system interface
      edit "port1"
      set allowaccess ping https ssh fabric soc-fabric
      next
      end
    EOF
  }

  part {
    filename     = "license"
    content_type = "text/plain"
    content      = var.license_format == "token" ? "LICENSE-TOKEN:${chomp(file("${var.faz_license}"))} INTERVAL:4 COUNT:4" : "${file("${var.faz_license}")}"
  }
}

resource "aws_instance" "fortianalyzer" {
  ami                    = local.faz_ami_id
  instance_type          = var.faz_size
  availability_zone      = var.az1
  key_name               = var.keyname
  subnet_id              = aws_subnet.mgmtsubnetaz1.id
  private_ip             = var.faz_ip
  vpc_security_group_ids = [aws_security_group.mgmt_allow.id]

  user_data = data.cloudinit_config.faz.rendered
  user_data_replace_on_change = false

  // FortiAnalyzer log storage
  ebs_block_device {
    device_name = "/dev/sdb"
    volume_size = 500
    volume_type = "gp3"
  }

  tags = {
    Name = "FortiAnalyzer"
  }
}

// FAZ has no EIP: private log receiver. Admin access via bastion/SSM/VPN.
// (Offline license validation per Fortinet KB 165483 is done at first login.)
