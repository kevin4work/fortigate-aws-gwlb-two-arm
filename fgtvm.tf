// =====================================================================
// FortiGate-VM instances — three ENIs each (admin / traffic separated)
//   port1 (eth0) -> management subnet  : admin, root VDOM
//   port2 (eth1) -> private subnet     : GENEVE / GWLB, FG-traffic VDOM
//   port3 (eth2) -> public subnet      : egress SNAT -> IGW, FG-traffic VDOM
// =====================================================================

// ---------------- AZ1 ----------------
resource "aws_network_interface" "eth0" {
  description = "fgtvm-port1-admin"
  subnet_id   = aws_subnet.mgmtsubnetaz1.id
  private_ips       = [var.fgt1_port1_ip]
}

resource "aws_network_interface" "eth1" {
  description       = "fgtvm-port2-geneve"
  subnet_id         = aws_subnet.privatesubnetaz1.id
  private_ips       = [var.fgt1_port2_ip]
  source_dest_check = false
}

resource "aws_network_interface" "eth2" {
  description       = "fgtvm-port3-egress"
  subnet_id         = aws_subnet.publicsubnetaz1.id
  private_ips       = [var.fgt1_port3_ip]
  source_dest_check = false
}

// ---------------- AZ2 ----------------
resource "aws_network_interface" "eth0-1" {
  description = "fgtvm2-port1-admin"
  subnet_id   = aws_subnet.mgmtsubnetaz2.id
  private_ips       = [var.fgt2_port1_ip]
}

resource "aws_network_interface" "eth1-1" {
  description       = "fgtvm2-port2-geneve"
  subnet_id         = aws_subnet.privatesubnetaz2.id
  private_ips       = [var.fgt2_port2_ip]
  source_dest_check = false
}

resource "aws_network_interface" "eth2-1" {
  description       = "fgtvm2-port3-egress"
  subnet_id         = aws_subnet.publicsubnetaz2.id
  private_ips       = [var.fgt2_port3_ip]
  source_dest_check = false
}

// ---------------- AZ3 ----------------
resource "aws_network_interface" "eth0-2" {
  description = "fgtvm3-port1-admin"
  subnet_id   = aws_subnet.mgmtsubnetaz3.id
  private_ips       = [var.fgt3_port1_ip]
}

resource "aws_network_interface" "eth1-2" {
  description       = "fgtvm3-port2-geneve"
  subnet_id         = aws_subnet.privatesubnetaz3.id
  private_ips       = [var.fgt3_port2_ip]
  source_dest_check = false
}

resource "aws_network_interface" "eth2-2" {
  description       = "fgtvm3-port3-egress"
  subnet_id         = aws_subnet.publicsubnetaz3.id
  private_ips       = [var.fgt3_port3_ip]
  source_dest_check = false
}

// Port2 (GENEVE) IPs — used as GWLB target IDs
data "aws_network_interface" "eth1" {
  id = aws_network_interface.eth1.id
}

data "aws_network_interface" "eth1-1" {
  id = aws_network_interface.eth1-1.id
}

data "aws_network_interface" "eth1-2" {
  id = aws_network_interface.eth1-2.id
}

// GWLB node ENI IPs (one per AZ) — GENEVE remote-ip on the FortiGates.
// subnet-id filter keeps these distinct from the GWLB endpoint ENIs.
data "aws_network_interface" "vpcendpointip" {
  depends_on = [aws_vpc_endpoint_service.fgtgwlbservice]
  filter {
    name   = "vpc-id"
    values = ["${aws_vpc.fgtvm-vpc.id}"]
  }
  filter {
    name   = "status"
    values = ["in-use"]
  }
  filter {
    name   = "description"
    values = ["*ELB*"]
  }
  filter {
    name   = "subnet-id"
    values = [aws_subnet.privatesubnetaz1.id]
  }
  filter {
    name   = "availability-zone"
    values = ["${var.az1}"]
  }
}

data "aws_network_interface" "vpcendpointipaz2" {
  depends_on = [aws_vpc_endpoint_service.fgtgwlbservice]
  filter {
    name   = "vpc-id"
    values = ["${aws_vpc.fgtvm-vpc.id}"]
  }
  filter {
    name   = "status"
    values = ["in-use"]
  }
  filter {
    name   = "description"
    values = ["*ELB*"]
  }
  filter {
    name   = "subnet-id"
    values = [aws_subnet.privatesubnetaz2.id]
  }
  filter {
    name   = "availability-zone"
    values = ["${var.az2}"]
  }
}

data "aws_network_interface" "vpcendpointipaz3" {
  depends_on = [aws_vpc_endpoint_service.fgtgwlbservice]
  filter {
    name   = "vpc-id"
    values = ["${aws_vpc.fgtvm-vpc.id}"]
  }
  filter {
    name   = "status"
    values = ["in-use"]
  }
  filter {
    name   = "description"
    values = ["*ELB*"]
  }
  filter {
    name   = "subnet-id"
    values = [aws_subnet.privatesubnetaz3.id]
  }
  filter {
    name   = "availability-zone"
    values = ["${var.az3}"]
  }
}

// ---------------- Security group attachments ----------------
// port1 -> admin SG, port2 -> internal allow-all, port3 -> egress SG
resource "aws_network_interface_sg_attachment" "adminattachment" {
  depends_on           = [aws_network_interface.eth0]
  security_group_id    = aws_security_group.admin_allow.id
  network_interface_id = aws_network_interface.eth0.id
}

resource "aws_network_interface_sg_attachment" "internalattachment" {
  depends_on           = [aws_network_interface.eth1]
  security_group_id    = aws_security_group.allow_all.id
  network_interface_id = aws_network_interface.eth1.id
}

resource "aws_network_interface_sg_attachment" "egressattachment" {
  depends_on           = [aws_network_interface.eth2]
  security_group_id    = aws_security_group.egress_allow.id
  network_interface_id = aws_network_interface.eth2.id
}

resource "aws_network_interface_sg_attachment" "adminattachment2" {
  depends_on           = [aws_network_interface.eth0-1]
  security_group_id    = aws_security_group.admin_allow.id
  network_interface_id = aws_network_interface.eth0-1.id
}

resource "aws_network_interface_sg_attachment" "internalattachment2" {
  depends_on           = [aws_network_interface.eth1-1]
  security_group_id    = aws_security_group.allow_all.id
  network_interface_id = aws_network_interface.eth1-1.id
}

resource "aws_network_interface_sg_attachment" "egressattachment2" {
  depends_on           = [aws_network_interface.eth2-1]
  security_group_id    = aws_security_group.egress_allow.id
  network_interface_id = aws_network_interface.eth2-1.id
}

resource "aws_network_interface_sg_attachment" "adminattachment3" {
  depends_on           = [aws_network_interface.eth0-2]
  security_group_id    = aws_security_group.admin_allow.id
  network_interface_id = aws_network_interface.eth0-2.id
}

resource "aws_network_interface_sg_attachment" "internalattachment3" {
  depends_on           = [aws_network_interface.eth1-2]
  security_group_id    = aws_security_group.allow_all.id
  network_interface_id = aws_network_interface.eth1-2.id
}

resource "aws_network_interface_sg_attachment" "egressattachment3" {
  depends_on           = [aws_network_interface.eth2-2]
  security_group_id    = aws_security_group.egress_allow.id
  network_interface_id = aws_network_interface.eth2-2.id
}

// ---------------- Elastic IPs ----------------
// Admin EIP on port1 (management), egress EIP on port3 (SNAT source)
resource "aws_eip" "FGTEgressIP" {
  depends_on        = [aws_instance.fgtvm]
  domain            = "vpc"
  network_interface = aws_network_interface.eth2.id
}

resource "aws_eip" "FGTEgressIP2" {
  depends_on        = [aws_instance.fgtvm2]
  domain            = "vpc"
  network_interface = aws_network_interface.eth2-1.id
}

resource "aws_eip" "FGTEgressIP3" {
  depends_on        = [aws_instance.fgtvm3]
  domain            = "vpc"
  network_interface = aws_network_interface.eth2-2.id
}

// =====================================================================
// Cloud-init + instances
// =====================================================================

resource "aws_instance" "fgtvm" {
  ami               = local.fgt_ami_id
  instance_type     = var.size
  availability_zone = var.az1
  key_name          = var.keyname

  # Boot only after the S3 config + license objects exist, so the FortiOS S3
  # bootstrap fetch succeeds (config objects depend on the GWLB node IPs and
  # are otherwise created after the instance has already booted).
  depends_on = [aws_s3_object.fgtconf1, aws_s3_object.fgtlic1]

  // S3 bootstrap (official Fortinet pattern): licenses exceed the 16KB
  // user-data limit, so FortiOS fetches config + license from S3 at boot.
  // FortiFlex token mode passes the token inline (license-token) instead.
  user_data = var.license_format == "token" ? jsonencode({
    bucket        = aws_s3_bucket.fgtboot.id
    region        = var.region
    license-token = file(var.licenses[0])
    config        = var.bootstrap-fgtvm
  }) : jsonencode({
    bucket  = aws_s3_bucket.fgtboot.id
    region  = var.region
    license = var.licenses[0]
    config  = var.bootstrap-fgtvm
  })
  user_data_replace_on_change = true

  iam_instance_profile = aws_iam_instance_profile.fgtboot.name

  root_block_device {
    volume_type = "gp2"
    volume_size = "2"
  }

  ebs_block_device {
    device_name = "/dev/sdb"
    volume_size = "30"
    volume_type = "gp2"
  }

  primary_network_interface {
    network_interface_id = aws_network_interface.eth0.id
  }

  tags = {
    Name = "FortiGateVM-az1"
  }
}

resource "aws_network_interface_attachment" "eth1-attach" {
  instance_id          = aws_instance.fgtvm.id
  network_interface_id = aws_network_interface.eth1.id
  device_index         = 1
}

resource "aws_network_interface_attachment" "eth2-attach" {
  instance_id          = aws_instance.fgtvm.id
  network_interface_id = aws_network_interface.eth2.id
  device_index         = 2
}

resource "aws_instance" "fgtvm2" {
  ami               = local.fgt_ami_id
  instance_type     = var.size
  availability_zone = var.az2
  key_name          = var.keyname

  depends_on = [aws_s3_object.fgtconf2, aws_s3_object.fgtlic2]

  user_data = var.license_format == "token" ? jsonencode({
    bucket        = aws_s3_bucket.fgtboot.id
    region        = var.region
    license-token = file(var.licenses[1])
    config        = "${var.bootstrap-fgtvm}2"
  }) : jsonencode({
    bucket  = aws_s3_bucket.fgtboot.id
    region  = var.region
    license = var.licenses[1]
    config  = "${var.bootstrap-fgtvm}2"
  })
  user_data_replace_on_change = true

  iam_instance_profile = aws_iam_instance_profile.fgtboot.name

  root_block_device {
    volume_type = "gp2"
    volume_size = "2"
  }

  ebs_block_device {
    device_name = "/dev/sdb"
    volume_size = "30"
    volume_type = "gp2"
  }

  primary_network_interface {
    network_interface_id = aws_network_interface.eth0-1.id
  }

  tags = {
    Name = "FortiGateVM-az2"
  }
}

resource "aws_network_interface_attachment" "eth1-1-attach" {
  instance_id          = aws_instance.fgtvm2.id
  network_interface_id = aws_network_interface.eth1-1.id
  device_index         = 1
}

resource "aws_network_interface_attachment" "eth2-1-attach" {
  instance_id          = aws_instance.fgtvm2.id
  network_interface_id = aws_network_interface.eth2-1.id
  device_index         = 2
}

resource "aws_instance" "fgtvm3" {
  ami               = local.fgt_ami_id
  instance_type     = var.size
  availability_zone = var.az3
  key_name          = var.keyname

  depends_on = [aws_s3_object.fgtconf3, aws_s3_object.fgtlic3]

  user_data = var.license_format == "token" ? jsonencode({
    bucket        = aws_s3_bucket.fgtboot.id
    region        = var.region
    license-token = file(var.licenses[2])
    config        = "${var.bootstrap-fgtvm}3"
  }) : jsonencode({
    bucket  = aws_s3_bucket.fgtboot.id
    region  = var.region
    license = var.licenses[2]
    config  = "${var.bootstrap-fgtvm}3"
  })
  user_data_replace_on_change = true

  iam_instance_profile = aws_iam_instance_profile.fgtboot.name

  root_block_device {
    volume_type = "gp2"
    volume_size = "2"
  }

  ebs_block_device {
    device_name = "/dev/sdb"
    volume_size = "30"
    volume_type = "gp2"
  }

  primary_network_interface {
    network_interface_id = aws_network_interface.eth0-2.id
  }

  tags = {
    Name = "FortiGateVM-az3"
  }
}

resource "aws_network_interface_attachment" "eth1-2-attach" {
  instance_id          = aws_instance.fgtvm3.id
  network_interface_id = aws_network_interface.eth1-2.id
  device_index         = 1
}

resource "aws_network_interface_attachment" "eth2-2-attach" {
  instance_id          = aws_instance.fgtvm3.id
  network_interface_id = aws_network_interface.eth2-2.id
  device_index         = 2
}
