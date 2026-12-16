// =====================================================================
// AWS Transit Gateway for centralized egress inspection
//
// Single route table (egress-only, one spoke):
//   - customer attachment associated + propagates its CIDR
//   - security attachment associated (appliance mode ON), no propagation
//   - static 0.0.0.0/0 -> security attachment
//
// Appliance mode on the security VPC attachment guarantees that both
// directions of a flow use the same AZ, preserving stateful inspection.
// =====================================================================

resource "aws_ec2_transit_gateway" "tgw" {
  description                     = "centralized-inspection-tgw"
  default_route_table_association = "disable"
  default_route_table_propagation = "disable"

  tags = {
    Name = "inspection-tgw"
  }
}

// Security VPC attachment (inspection). Appliance mode enabled for flow symmetry.
resource "aws_ec2_transit_gateway_vpc_attachment" "security" {
  subnet_ids         = [aws_subnet.tgwsubnetaz1.id, aws_subnet.tgwsubnetaz2.id, aws_subnet.tgwsubnetaz3.id]
  transit_gateway_id = aws_ec2_transit_gateway.tgw.id
  vpc_id             = aws_vpc.fgtvm-vpc.id

  appliance_mode_support                          = "enable"
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false

  tags = {
    Name = "security-vpc-attachment"
  }
}

// Testing Spoke VPC attachment (spoke). Optional via deploy_customer_vpc.
resource "aws_ec2_transit_gateway_vpc_attachment" "customer" {
  count              = var.deploy_customer_vpc ? 1 : 0
  subnet_ids         = [aws_subnet.cstgwsubnetaz1[0].id, aws_subnet.cstgwsubnetaz2[0].id, aws_subnet.cstgwsubnetaz3[0].id]
  transit_gateway_id = aws_ec2_transit_gateway.tgw.id
  vpc_id             = aws_vpc.customer-vpc[0].id

  appliance_mode_support                          = "disable"
  transit_gateway_default_route_table_association = false
  transit_gateway_default_route_table_propagation = false

  tags = {
    Name = "testing-spoke-vpc-attachment"
  }
}

resource "aws_ec2_transit_gateway_route_table" "rt" {
  transit_gateway_id = aws_ec2_transit_gateway.tgw.id

  tags = {
    Name = "inspection-tgw-rt"
  }
}

// Associate both attachments with the single route table.
resource "aws_ec2_transit_gateway_route_table_association" "security" {
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.security.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt.id
}

resource "aws_ec2_transit_gateway_route_table_association" "customer" {
  count                          = var.deploy_customer_vpc ? 1 : 0
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.customer[0].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt.id
}

// Propagate the testing spoke VPC CIDR so return traffic can find the spoke.
resource "aws_ec2_transit_gateway_route_table_propagation" "customer" {
  count                          = var.deploy_customer_vpc ? 1 : 0
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.customer[0].id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt.id
}

// Default route: all egress traffic goes to the security VPC for inspection.
resource "aws_ec2_transit_gateway_route" "default" {
  destination_cidr_block         = "0.0.0.0/0"
  transit_gateway_attachment_id  = aws_ec2_transit_gateway_vpc_attachment.security.id
  transit_gateway_route_table_id = aws_ec2_transit_gateway_route_table.rt.id
}
