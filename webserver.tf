# Apache Web Server in the testing spoke VPC for egress testing.
# Egress-only design: the server has no public IP. Reach it with SSM Session
# Manager (the SSM agent egresses through TGW -> FortiGate -> internet), then
# generate outbound traffic (curl) to verify centralized inspection.

# Wait for FortiGate VMs to be fully ready before creating the Apache server
resource "null_resource" "fgtvm_ready" {
  depends_on = [
    aws_instance.fgtvm,
    aws_instance.fgtvm2,
    aws_instance.fgtvm3
  ]
  count = var.deploy_customer_vpc ? 1 : 0

  provisioner "local-exec" {
    command = "sleep 180" # Wait 3 minutes for FortiGate VMs to fully boot and configure
  }
}

data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-*-x86_64"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  filter {
    name   = "root-device-type"
    values = ["ebs"]
  }
}

# IAM role for SSM Session Manager access (no inbound internet path needed)
resource "aws_iam_role" "apache_ssm" {
  count = var.deploy_customer_vpc ? 1 : 0
  name  = "apache-ssm-role"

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

  tags = {
    Name = "apache-ssm-role"
  }
}

resource "aws_iam_role_policy_attachment" "apache_ssm" {
  count      = var.deploy_customer_vpc ? 1 : 0
  role       = aws_iam_role.apache_ssm[0].name
  policy_arn = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
}

resource "aws_iam_instance_profile" "apache_ssm" {
  count = var.deploy_customer_vpc ? 1 : 0
  name  = "apache-ssm-profile"
  role  = aws_iam_role.apache_ssm[0].name
}

resource "aws_instance" "apache_server" {
  count         = var.deploy_customer_vpc ? 1 : 0
  ami           = data.aws_ami.amazon_linux.id
  instance_type = "t3.micro"
  key_name      = var.keyname

  depends_on = [null_resource.fgtvm_ready]

  subnet_id              = aws_subnet.csprivatesubnetaz1[0].id
  vpc_security_group_ids = [aws_security_group.apache_sg[0].id]
  iam_instance_profile   = aws_iam_instance_profile.apache_ssm[0].name

  user_data = <<-EOF
              #!/bin/bash
              yum update -y
              yum install -y httpd
              systemctl start httpd
              systemctl enable httpd
              echo "<h1>Apache Server - Testing Spoke VPC</h1><p>Egress inspected via TGW + FortiGate GWLB</p><p>Server: $(hostname)</p><p>Date: $(date)</p>" > /var/www/html/index.html
              EOF

  tags = {
    Name = "Apache-WebServer"
  }
}

resource "aws_security_group" "apache_sg" {
  count       = var.deploy_customer_vpc ? 1 : 0
  name        = "apache-sg"
  description = "Security group for Apache server"
  vpc_id      = aws_vpc.customer-vpc[0].id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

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
    Name = "Apache-SG"
  }
}

output "ApacheServerPrivateIP" {
  value       = var.deploy_customer_vpc ? aws_instance.apache_server[0].private_ip : null
  description = "Private IP of Apache server"
}

output "ApacheServerInstanceId" {
  value       = var.deploy_customer_vpc ? aws_instance.apache_server[0].id : null
  description = "Instance ID of Apache server (use with: aws ssm start-session --target <id>)"
}
