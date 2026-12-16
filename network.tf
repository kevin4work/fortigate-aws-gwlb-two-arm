// =====================================================================
// Security VPC networking for centralized egress inspection
//
// Egress path (per AZ):
//   TGW attachment subnet  --0.0.0.0/0-->  GWLB endpoint (same AZ)
//   GWLB endpoint --> GWLB --> FortiGate (GENEVE) --> SNAT out port3 --> IGW
// Return path:
//   Internet --> IGW --> FortiGate port3 (un-SNAT via session) --> GENEVE
//   --> GWLB --> GWLB endpoint subnet  --spoke CIDR-->  TGW --> spoke
// =====================================================================

// Internet Gateway (security VPC internet edge: FortiGate port3 SNAT egress
// and the FortiManager public port2 ENI). The management subnet is PRIVATE
// (no IGW route); FGT port1 / FMG port1 / FAZ reach FortiGuard via FMG.
resource "aws_internet_gateway" "fgtvmigw" {
  vpc_id = aws_vpc.fgtvm-vpc.id
  tags = {
    Name = "fgtvm-igw"
  }
}

// Public subnet route table: FortiGate port3 (SNAT egress) -> IGW
resource "aws_route_table" "fgtvmpublicrt" {
  vpc_id = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "fgtvm-public-rt"
  }
}

resource "aws_route" "externalroute" {
  route_table_id         = aws_route_table.fgtvmpublicrt.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.fgtvmigw.id
}

resource "aws_route_table_association" "public1associate" {
  subnet_id      = aws_subnet.publicsubnetaz1.id
  route_table_id = aws_route_table.fgtvmpublicrt.id
}

resource "aws_route_table_association" "public2associate" {
  subnet_id      = aws_subnet.publicsubnetaz2.id
  route_table_id = aws_route_table.fgtvmpublicrt.id
}

resource "aws_route_table_association" "public3associate" {
  subnet_id      = aws_subnet.publicsubnetaz3.id
  route_table_id = aws_route_table.fgtvmpublicrt.id
}

// ---------------------------------------------------------------------
// Management subnet route table: PRIVATE (local VPC routes only). FGT port1,
// FMG port1 and FAZ live here with no direct internet; FortiGuard/license and
// update traffic is proxied by FortiManager via its public port2 ENI.
// ---------------------------------------------------------------------
resource "aws_route_table" "mgmtrt" {
  vpc_id = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "management-rt"
  }
}

resource "aws_route_table_association" "mgmt1associate" {
  subnet_id      = aws_subnet.mgmtsubnetaz1.id
  route_table_id = aws_route_table.mgmtrt.id
}

resource "aws_route_table_association" "mgmt2associate" {
  subnet_id      = aws_subnet.mgmtsubnetaz2.id
  route_table_id = aws_route_table.mgmtrt.id
}

resource "aws_route_table_association" "mgmt3associate" {
  subnet_id      = aws_subnet.mgmtsubnetaz3.id
  route_table_id = aws_route_table.mgmtrt.id
}

// ---------------------------------------------------------------------
// FMG public subnet route table: FMG port2 (internet edge) -> IGW.
// ---------------------------------------------------------------------
resource "aws_route_table" "fmgpublicrt" {
  vpc_id = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "fmg-public-rt"
  }
}

resource "aws_route" "fmg_to_igw" {
  route_table_id         = aws_route_table.fmgpublicrt.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.fgtvmigw.id
}

resource "aws_route_table_association" "fmgpublic1associate" {
  subnet_id      = aws_subnet.fmgpublicsubnetaz1.id
  route_table_id = aws_route_table.fmgpublicrt.id
}

// NOTE: the private (appliance) subnets that host FortiGate port2 and the GWLB
// nodes use the VPC main route table (local route only). GENEVE traffic to the
// GWLB nodes stays inside the VPC; cross-AZ reachability is handled by static
// routes on the FortiGate itself. No 0.0.0.0/0 -> FortiGate route is needed in
// the centralized SNAT design.

// ---------------------------------------------------------------------
// GWLB endpoint subnets route table: return-to-spoke traffic -> TGW
// ---------------------------------------------------------------------
resource "aws_route_table" "gwlbert" {
  vpc_id = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "gwlbe-rt"
  }
}

// Return-to-spoke routes: one per spoke CIDR (testing spoke or real production
// spokes), via the lab TGW or the existing production TGW.
resource "aws_route" "gwlbe_to_tgw" {
  for_each               = toset(var.spoke_cidrs)
  route_table_id         = aws_route_table.gwlbert.id
  destination_cidr_block = each.value
  transit_gateway_id     = local.tgw_id
}

resource "aws_route_table_association" "gwlbe1associate" {
  subnet_id      = aws_subnet.gwlbesubnetaz1.id
  route_table_id = aws_route_table.gwlbert.id
}

resource "aws_route_table_association" "gwlbe2associate" {
  subnet_id      = aws_subnet.gwlbesubnetaz2.id
  route_table_id = aws_route_table.gwlbert.id
}

resource "aws_route_table_association" "gwlbe3associate" {
  subnet_id      = aws_subnet.gwlbesubnetaz3.id
  route_table_id = aws_route_table.gwlbert.id
}

// ---------------------------------------------------------------------
// TGW attachment subnet route tables: egress from TGW -> same-AZ GWLB endpoint
// One route table per AZ so each AZ's TGW ENI forwards to its local GWLBe,
// preserving flow symmetry together with TGW appliance mode.
// ---------------------------------------------------------------------
resource "aws_route_table" "tgwrtaz1" {
  vpc_id = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "tgw-rt-az1"
  }
}

resource "aws_route_table" "tgwrtaz2" {
  vpc_id = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "tgw-rt-az2"
  }
}

resource "aws_route_table" "tgwrtaz3" {
  vpc_id = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "tgw-rt-az3"
  }
}

resource "aws_route" "tgw_to_gwlbe_az1" {
  route_table_id         = aws_route_table.tgwrtaz1.id
  destination_cidr_block = "0.0.0.0/0"
  vpc_endpoint_id        = aws_vpc_endpoint.gwlbeaz1.id
}

resource "aws_route" "tgw_to_gwlbe_az2" {
  route_table_id         = aws_route_table.tgwrtaz2.id
  destination_cidr_block = "0.0.0.0/0"
  vpc_endpoint_id        = aws_vpc_endpoint.gwlbeaz2.id
}

resource "aws_route" "tgw_to_gwlbe_az3" {
  route_table_id         = aws_route_table.tgwrtaz3.id
  destination_cidr_block = "0.0.0.0/0"
  vpc_endpoint_id        = aws_vpc_endpoint.gwlbeaz3.id
}

resource "aws_route_table_association" "tgwsubnetaz1associate" {
  subnet_id      = aws_subnet.tgwsubnetaz1.id
  route_table_id = aws_route_table.tgwrtaz1.id
}

resource "aws_route_table_association" "tgwsubnetaz2associate" {
  subnet_id      = aws_subnet.tgwsubnetaz2.id
  route_table_id = aws_route_table.tgwrtaz2.id
}

resource "aws_route_table_association" "tgwsubnetaz3associate" {
  subnet_id      = aws_subnet.tgwsubnetaz3.id
  route_table_id = aws_route_table.tgwrtaz3.id
}

// ---------------------------------------------------------------------
// Security Groups
// (FortiGate egress EIPs on port3 live in fgtvm.tf; port1 has no EIP —
//  admin access to FGT/FMG/FAZ is via the jump host or FMG public edge.)
// ---------------------------------------------------------------------

// Admin SG: FortiGate port1 (management subnet). SSH/HTTPS/FGFM.
resource "aws_security_group" "admin_allow" {
  name        = "Admin Allow"
  description = "Admin access to FortiGate port1 (management)"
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

  ingress {
    from_port   = 541
    to_port     = 541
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
    Name = "Admin Allow"
  }
}

// Egress SG: FortiGate port3 (public subnet). SNAT egress to internet;
// return traffic is allowed statefully. ICMP open for testing.
resource "aws_security_group" "egress_allow" {
  name        = "Egress Allow"
  description = "FortiGate port3 SNAT egress to internet"
  vpc_id      = aws_vpc.fgtvm-vpc.id

  ingress {
    from_port   = -1
    to_port     = -1
    protocol    = "icmp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "Egress Allow"
  }
}

resource "aws_security_group" "allow_all" {
  name        = "Allow VPC"
  description = "Allow all traffic within the Security VPC"
  vpc_id      = aws_vpc.fgtvm-vpc.id

  ingress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = [var.vpccidr]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = {
    Name = "Allow VPC"
  }
}

// ---------------------------------------------------------------------
// Gateway Load Balancer on the security VPC private subnets -> three FGTs
// ---------------------------------------------------------------------
resource "aws_lb" "gateway_lb" {
  name                             = "gatewaylb${random_string.random_name_post.result}"
  load_balancer_type               = "gateway"
  enable_cross_zone_load_balancing = "true"

  subnet_mapping {
    subnet_id = aws_subnet.privatesubnetaz1.id
  }

  subnet_mapping {
    subnet_id = aws_subnet.privatesubnetaz2.id
  }

  subnet_mapping {
    subnet_id = aws_subnet.privatesubnetaz3.id
  }

  tags = {
    Environment = "terraform sample"
  }
}

resource "aws_lb_target_group" "fgt_target" {
  name        = "fgttarget${random_string.random_name_post.result}"
  port        = 6081
  protocol    = "GENEVE"
  target_type = "ip"
  vpc_id      = aws_vpc.fgtvm-vpc.id

  health_check {
    port                = 8008
    protocol            = "TCP"
    healthy_threshold   = 2
    unhealthy_threshold = 2
    interval            = 5
  }
}

resource "aws_lb_listener" "fgt_listener" {
  load_balancer_arn = aws_lb.gateway_lb.id

  default_action {
    target_group_arn = aws_lb_target_group.fgt_target.id
    type             = "forward"
  }
}

resource "aws_lb_target_group_attachment" "fgtattach" {
  depends_on       = [aws_instance.fgtvm]
  target_group_arn = aws_lb_target_group.fgt_target.arn
  target_id        = data.aws_network_interface.eth1.private_ip
  port             = 6081
}

resource "aws_lb_target_group_attachment" "fgtattach2" {
  depends_on       = [aws_instance.fgtvm2]
  target_group_arn = aws_lb_target_group.fgt_target.arn
  target_id        = data.aws_network_interface.eth1-1.private_ip
  port             = 6081
}

resource "aws_lb_target_group_attachment" "fgtattach3" {
  depends_on       = [aws_instance.fgtvm3]
  target_group_arn = aws_lb_target_group.fgt_target.arn
  target_id        = data.aws_network_interface.eth1-2.private_ip
  port             = 6081
}

resource "aws_vpc_endpoint_service" "fgtgwlbservice" {
  acceptance_required        = false
  gateway_load_balancer_arns = [aws_lb.gateway_lb.arn]
}

// ---------------------------------------------------------------------
// GWLB endpoints in the SECURITY VPC (one per AZ). These are the inspection
// entry/exit points for centralized traffic, replacing the per-spoke endpoints
// used by the distributed design.
// ---------------------------------------------------------------------
resource "aws_vpc_endpoint" "gwlbeaz1" {
  service_name      = aws_vpc_endpoint_service.fgtgwlbservice.service_name
  subnet_ids        = [aws_subnet.gwlbesubnetaz1.id]
  vpc_endpoint_type = aws_vpc_endpoint_service.fgtgwlbservice.service_type
  vpc_id            = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "gwlbe-az1"
  }
}

resource "aws_vpc_endpoint" "gwlbeaz2" {
  service_name      = aws_vpc_endpoint_service.fgtgwlbservice.service_name
  subnet_ids        = [aws_subnet.gwlbesubnetaz2.id]
  vpc_endpoint_type = aws_vpc_endpoint_service.fgtgwlbservice.service_type
  vpc_id            = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "gwlbe-az2"
  }
}

resource "aws_vpc_endpoint" "gwlbeaz3" {
  service_name      = aws_vpc_endpoint_service.fgtgwlbservice.service_name
  subnet_ids        = [aws_subnet.gwlbesubnetaz3.id]
  vpc_endpoint_type = aws_vpc_endpoint_service.fgtgwlbservice.service_type
  vpc_id            = aws_vpc.fgtvm-vpc.id

  tags = {
    Name = "gwlbe-az3"
  }
}
