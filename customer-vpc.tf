// =====================================================================
// Testing Spoke VPC (spoke) for centralized egress inspection
//
// Egress-only: no Internet Gateway, no public subnets, no GWLB endpoints.
// Workloads in the private subnets send 0.0.0.0/0 to the Transit Gateway,
// which forwards to the security VPC for FortiGate inspection.
// =====================================================================

resource "aws_vpc" "customer-vpc" {
  count                = var.deploy_customer_vpc ? 1 : 0
  cidr_block           = var.csvpccidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  instance_tenancy     = "default"
  tags = {
    Name = "terraform testing spoke demo"
  }
}

// Private workload subnets (one per AZ)
resource "aws_subnet" "csprivatesubnetaz1" {
  count             = var.deploy_customer_vpc ? 1 : 0
  vpc_id            = aws_vpc.customer-vpc[0].id
  cidr_block        = var.csprivatecidraz1
  availability_zone = var.az1
  tags = {
    Name = "spoke private subnet az1"
  }
}

resource "aws_subnet" "csprivatesubnetaz2" {
  count             = var.deploy_customer_vpc ? 1 : 0
  vpc_id            = aws_vpc.customer-vpc[0].id
  cidr_block        = var.csprivatecidraz2
  availability_zone = var.az2
  tags = {
    Name = "spoke private subnet az2"
  }
}

resource "aws_subnet" "csprivatesubnetaz3" {
  count             = var.deploy_customer_vpc ? 1 : 0
  vpc_id            = aws_vpc.customer-vpc[0].id
  cidr_block        = var.csprivatecidraz3
  availability_zone = var.az3
  tags = {
    Name = "spoke private subnet az3"
  }
}

// Transit Gateway attachment subnets (one per AZ)
resource "aws_subnet" "cstgwsubnetaz1" {
  count             = var.deploy_customer_vpc ? 1 : 0
  vpc_id            = aws_vpc.customer-vpc[0].id
  cidr_block        = var.cstgwcidraz1
  availability_zone = var.az1
  tags = {
    Name = "spoke tgw subnet az1"
  }
}

resource "aws_subnet" "cstgwsubnetaz2" {
  count             = var.deploy_customer_vpc ? 1 : 0
  vpc_id            = aws_vpc.customer-vpc[0].id
  cidr_block        = var.cstgwcidraz2
  availability_zone = var.az2
  tags = {
    Name = "spoke tgw subnet az2"
  }
}

resource "aws_subnet" "cstgwsubnetaz3" {
  count             = var.deploy_customer_vpc ? 1 : 0
  vpc_id            = aws_vpc.customer-vpc[0].id
  cidr_block        = var.cstgwcidraz3
  availability_zone = var.az3
  tags = {
    Name = "spoke tgw subnet az3"
  }
}

// Private subnet route table: default route to the Transit Gateway.
// A single shared route table is sufficient because all AZs egress through
// the same TGW (appliance mode on the security attachment keeps flows symmetric).
resource "aws_route_table" "csprivatert" {
  count      = var.deploy_customer_vpc ? 1 : 0
  depends_on = [aws_ec2_transit_gateway_vpc_attachment.customer]
  vpc_id     = aws_vpc.customer-vpc[0].id

  tags = {
    Name = "spoke-private-rt"
  }
}

resource "aws_route" "csinternalroute" {
  count                  = var.deploy_customer_vpc ? 1 : 0
  route_table_id         = aws_route_table.csprivatert[0].id
  destination_cidr_block = "0.0.0.0/0"
  transit_gateway_id     = aws_ec2_transit_gateway.tgw.id
}

resource "aws_route_table_association" "csinternalassociateaz1" {
  count          = var.deploy_customer_vpc ? 1 : 0
  subnet_id      = aws_subnet.csprivatesubnetaz1[0].id
  route_table_id = aws_route_table.csprivatert[0].id
}

resource "aws_route_table_association" "csinternalassociateaz2" {
  count          = var.deploy_customer_vpc ? 1 : 0
  subnet_id      = aws_subnet.csprivatesubnetaz2[0].id
  route_table_id = aws_route_table.csprivatert[0].id
}

resource "aws_route_table_association" "csinternalassociateaz3" {
  count          = var.deploy_customer_vpc ? 1 : 0
  subnet_id      = aws_subnet.csprivatesubnetaz3[0].id
  route_table_id = aws_route_table.csprivatert[0].id
}

// The TGW attachment subnets use the VPC main route table (local route only);
// return traffic from the TGW reaches the workload subnets via the local route.
