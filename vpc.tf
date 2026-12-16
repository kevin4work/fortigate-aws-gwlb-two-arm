// AWS VPC - FortiGate 
resource "aws_vpc" "fgtvm-vpc" {
  cidr_block           = var.vpccidr
  enable_dns_support   = true
  enable_dns_hostnames = true
  instance_tenancy     = "default"
  tags = {
    Name = "terraform fgt demo"
  }
}

resource "aws_subnet" "publicsubnetaz1" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.publiccidraz1
  availability_zone = var.az1
  tags = {
    Name = "public subnet az1"
  }
}

resource "aws_subnet" "privatesubnetaz1" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.privatecidraz1
  availability_zone = var.az1
  tags = {
    Name = "private subnet az1"
  }
}

resource "aws_subnet" "publicsubnetaz2" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.publiccidraz2
  availability_zone = var.az2
  tags = {
    Name = "public subnet az2"
  }
}

resource "aws_subnet" "privatesubnetaz2" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.privatecidraz2
  availability_zone = var.az2
  tags = {
    Name = "private subnet az2"
  }
}

resource "aws_subnet" "publicsubnetaz3" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.publiccidraz3
  availability_zone = var.az3
  tags = {
    Name = "public subnet az3"
  }
}

resource "aws_subnet" "privatesubnetaz3" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.privatecidraz3
  availability_zone = var.az3
  tags = {
    Name = "private subnet az3"
  }
}

// GWLB endpoint subnets (one per AZ). The GWLB endpoints live here in the
// security VPC for centralized inspection (instead of in the testing spoke VPC).
resource "aws_subnet" "gwlbesubnetaz1" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.secgwlbecidraz1
  availability_zone = var.az1
  tags = {
    Name = "gwlbe subnet az1"
  }
}

resource "aws_subnet" "gwlbesubnetaz2" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.secgwlbecidraz2
  availability_zone = var.az2
  tags = {
    Name = "gwlbe subnet az2"
  }
}

resource "aws_subnet" "gwlbesubnetaz3" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.secgwlbecidraz3
  availability_zone = var.az3
  tags = {
    Name = "gwlbe subnet az3"
  }
}

// Transit Gateway attachment subnets (one per AZ) in the security VPC.
resource "aws_subnet" "tgwsubnetaz1" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.sectgwcidraz1
  availability_zone = var.az1
  tags = {
    Name = "tgw subnet az1"
  }
}

resource "aws_subnet" "tgwsubnetaz2" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.sectgwcidraz2
  availability_zone = var.az2
  tags = {
    Name = "tgw subnet az2"
  }
}

resource "aws_subnet" "tgwsubnetaz3" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.sectgwcidraz3
  availability_zone = var.az3
  tags = {
    Name = "tgw subnet az3"
  }
}

// Management subnets (one per AZ): dedicated admin network for FortiGate port1
// (root/admin VDOM) and FortiManager / FortiAnalyzer. Separated from traffic.
resource "aws_subnet" "mgmtsubnetaz1" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.secmgmtcidraz1
  availability_zone = var.az1
  tags = {
    Name = "management subnet az1"
  }
}

resource "aws_subnet" "mgmtsubnetaz2" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.secmgmtcidraz2
  availability_zone = var.az2
  tags = {
    Name = "management subnet az2"
  }
}

resource "aws_subnet" "mgmtsubnetaz3" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.secmgmtcidraz3
  availability_zone = var.az3
  tags = {
    Name = "management subnet az3"
  }
}

// Public subnet (AZ1) for the FortiManager internet-facing ENI (port2).
// FMG is the single internet edge for the private management network.
resource "aws_subnet" "fmgpublicsubnetaz1" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  cidr_block        = var.fmgpubliccidraz1
  availability_zone = var.az1
  tags = {
    Name = "fmg public subnet az1"
  }
}
