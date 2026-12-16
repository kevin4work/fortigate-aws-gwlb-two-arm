// =====================================================================
// AWS Transit Gateway for centralized egress inspection
//
// testing_spoke_vpc = true (lab): create a TGW + single route table:
//   - spoke attachment associated + propagates its CIDR
//   - security attachment associated (appliance mode ON), no propagation
//   - static 0.0.0.0/0 -> security attachment
//
// testing_spoke_vpc = false (production): use an EXISTING TGW (existing_tgw_id).
//   Only the security VPC attachment is created here; you manage the existing
//   TGW's route table yourself (associate the security attachment, add
//   0/0 -> security attachment, and the spoke return routes/propagation).
//
// Appliance mode on the security VPC attachment guarantees that both
// directions of a flow use the same AZ, preserving stateful inspection.
// =====================================================================

locals {
  // The created lab TGW, or the user-supplied existing TGW in production.
  tgw_id = var.testing_spoke_vpc ? one(aws_ec2_transit_gateway.tgw[*].id) : var.existing_tgw_id
}

resource "aws_ec2_transit_gateway" "tgw" {
  count = var.testing_spoke_vpc ? 1 : 0

  description                     = "centralized-inspection-tgw"
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"

  tags = {
    Name = "inspection-tgw"
  }
}

// Security VPC attachment (inspection). Appliance mode enabled for flow symmetry.
// Created in BOTH modes: against the lab TGW or the existing production TGW.
resource "aws_ec2_transit_gateway_vpc_attachment" "security" {
  subnet_ids         = [aws_subnet.tgwsubnetaz1.id, aws_subnet.tgwsubnetaz2.id, aws_subnet.tgwsubnetaz3.id]
  transit_gateway_id = local.tgw_id
  vpc_id             = aws_vpc.fgtvm-vpc.id

  appliance_mode_support                          = "enable"
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false

  tags = {
    Name = "security-vpc-attachment"
  }

  lifecycle {
    precondition {
      condition     = var.testing_spoke_vpc || var.existing_tgw_id != ""
      error_message = "existing_tgw_id must be set when testing_spoke_vpc = false (production attaches to an existing TGW)."
    }
  }
}

// ---- Lab-only resources (testing_spoke_vpc = true) -----------------------
// In production these are skipped: the existing TGW's routing is managed by the
// user, not by this template.

// Testing Spoke VPC attachment.
resource "aws_ec2_transit_gateway_vpc_attachment" "customer" {
  count              = var.testing_spoke_vpc ? 1 : 0
  subnet_ids         = [aws_subnet.cstgwsubnetaz1[0].id, aws_subnet.cstgwsubnetaz2[0].id, aws_subnet.cstgwsubnetaz3[0].id]
  transit_gateway_id = local.tgw_id
  vpc_id             = aws_vpc.customer-vpc[0].id

  appliance_mode_support                          = "disable"
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false

  tags = {
    Name = "testing-spoke-vpc-attachment"
  }
}

resource "aws_ec2_transit_gateway_route_table" "rt" {
  count              = var.testing_spoke_vpc ? 1 : 0
  transit_gateway_id = local.tgw_id

  tags = {
    Name = "inspection-tgw-rt"
  }
}

// Associate both attachments with the single lab route table.
resource "aws_ec2_transit_gateway_route_table_association" "security" {
  count                          = var.testing_spoke_vpc ? 1 : 0
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.security.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt[0].id
}

resource "aws_ec2_transit_gateway_route_table_association" "customer" {
  count                          = var.testing_spoke_vpc ? 1 : 0
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.customer[0].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt[0].id
}

// Propagate the testing spoke VPC CIDR so return traffic can find the spoke.
resource "aws_ec2_transit_gateway_route_table_propagation" "customer" {
  count                          = var.testing_spoke_vpc ? 1 : 0
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.customer[0].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt[0].id
}

// Default route: all egress traffic goes to the security VPC for inspection.
resource "aws_ec2_transit_gateway_route" "default" {
  count                          = var.testing_spoke_vpc ? 1 : 0
  destination_cidr_block         = "0.0.0.0/0"
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.security.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt[0].id
}