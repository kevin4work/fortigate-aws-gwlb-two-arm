// =====================================================================
// S3 bootstrap for the FortiGate-VMs (official Fortinet pattern).
// The FGT BYOL licenses (~13.7KB each) push the plain MIME user-data past
// the EC2 16KB limit, and FortiOS does not decompress gzip user-data.
// Fortinet's supported solution: a tiny JSON user-data pointing at the
// config + license files in S3, fetched at boot via an IAM instance
// profile. An S3 gateway endpoint keeps the fetch on private routes
// (FGT port1 has no internet path in this design).
// =====================================================================

resource "aws_s3_bucket" "fgtboot" {
  bucket        = "ftnts3boot${random_string.random_name_post.result}"
  force_destroy = true // lab: allow terraform destroy with objects inside
}

// License files (keys match var.licenses paths, as in the official template)
resource "aws_s3_object" "fgtlic1" {
  bucket = aws_s3_bucket.fgtboot.id
  key    = var.licenses[0]
  source = var.licenses[0]
  etag   = filemd5(var.licenses[0])
}

resource "aws_s3_object" "fgtlic2" {
  bucket = aws_s3_bucket.fgtboot.id
  key    = var.licenses[1]
  source = var.licenses[1]
  etag   = filemd5(var.licenses[1])
}

resource "aws_s3_object" "fgtlic3" {
  bucket = aws_s3_bucket.fgtboot.id
  key    = var.licenses[2]
  source = var.licenses[2]
  etag   = filemd5(var.licenses[2])
}

// Rendered bootstrap configs — same template variables as the former
// cloudinit_config parts, one per AZ (keys: fgtvm.conf, fgtvm.conf2, fgtvm.conf3)
resource "aws_s3_object" "fgtconf1" {
  bucket  = aws_s3_bucket.fgtboot.id
  key     = var.bootstrap-fgtvm
  content = templatefile("${var.bootstrap-fgtvm}", {
    adminsport   = "${var.adminsport}"
    dst1         = var.privatecidraz2
    dst2         = var.privatecidraz3
    gateway      = cidrhost(var.privatecidraz1, 1)
    port3gateway = cidrhost(var.publiccidraz1, 1)
    mgmtdst      = var.secmgmtcidraz1
    spoke_cidrs  = var.spoke_cidrs
    endpointip   = "${data.aws_network_interface.vpcendpointip.private_ip}"
    endpointip2  = "${data.aws_network_interface.vpcendpointipaz2.private_ip}"
    endpointip3  = "${data.aws_network_interface.vpcendpointipaz3.private_ip}"
    fmg_ip       = var.fmg_ip
    faz_ip       = var.faz_ip
    fmg_serial   = var.fmg_serial
  })
}

resource "aws_s3_object" "fgtconf2" {
  bucket  = aws_s3_bucket.fgtboot.id
  key     = "${var.bootstrap-fgtvm}2"
  content = templatefile("${var.bootstrap-fgtvm}", {
    adminsport   = "${var.adminsport}"
    dst1         = var.privatecidraz1
    dst2         = var.privatecidraz3
    gateway      = cidrhost(var.privatecidraz2, 1)
    port3gateway = cidrhost(var.publiccidraz2, 1)
    mgmtdst      = var.secmgmtcidraz1
    spoke_cidrs  = var.spoke_cidrs
    endpointip   = "${data.aws_network_interface.vpcendpointip.private_ip}"
    endpointip2  = "${data.aws_network_interface.vpcendpointipaz2.private_ip}"
    endpointip3  = "${data.aws_network_interface.vpcendpointipaz3.private_ip}"
    fmg_ip       = var.fmg_ip
    faz_ip       = var.faz_ip
    fmg_serial   = var.fmg_serial
  })
}

resource "aws_s3_object" "fgtconf3" {
  bucket  = aws_s3_bucket.fgtboot.id
  key     = "${var.bootstrap-fgtvm}3"
  content = templatefile("${var.bootstrap-fgtvm}", {
    adminsport   = "${var.adminsport}"
    dst1         = var.privatecidraz1
    dst2         = var.privatecidraz2
    gateway      = cidrhost(var.privatecidraz3, 1)
    port3gateway = cidrhost(var.publiccidraz3, 1)
    mgmtdst      = var.secmgmtcidraz1
    spoke_cidrs  = var.spoke_cidrs
    endpointip   = "${data.aws_network_interface.vpcendpointip.private_ip}"
    endpointip2  = "${data.aws_network_interface.vpcendpointipaz2.private_ip}"
    endpointip3  = "${data.aws_network_interface.vpcendpointipaz3.private_ip}"
    fmg_ip       = var.fmg_ip
    faz_ip       = var.faz_ip
    fmg_serial   = var.fmg_serial
  })
}

// IAM role / policy / instance profile so FortiOS can read the bucket
resource "aws_iam_role" "fgtboot" {
  name = "fgtiamrole${random_string.random_name_post.result}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ec2.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "fgtboot" {
  name = "fgtiamrolepolicy${random_string.random_name_post.result}"
  role = aws_iam_role.fgtboot.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["s3:ListBucket"]
        Resource = ["arn:aws:s3:::${aws_s3_bucket.fgtboot.id}"]
      },
      {
        Effect   = "Allow"
        Action   = ["s3:GetObject"]
        Resource = ["arn:aws:s3:::${aws_s3_bucket.fgtboot.id}/*"]
      }
    ]
  })
}

resource "aws_iam_instance_profile" "fgtboot" {
  name = "fgtiamprofile${random_string.random_name_post.result}"
  role = aws_iam_role.fgtboot.name
}

// S3 gateway endpoint: private S3 reachability from the mgmt/public subnets
// (free; keeps the bootstrap fetch working without internet on port1).
resource "aws_vpc_endpoint" "s3boot" {
  vpc_id            = aws_vpc.fgtvm-vpc.id
  service_name      = "com.amazonaws.${var.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = [
    aws_route_table.mgmtrt.id,
    aws_route_table.fgtvmpublicrt.id,
    aws_route_table.fmgpublicrt.id,
  ]

  tags = {
    Name = "fgt-bootstrap-s3"
  }
}