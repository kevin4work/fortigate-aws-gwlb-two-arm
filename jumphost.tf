// =====================================================================
// GUI jump host (bastion) on the FMG public subnet.
// Ubuntu desktop (XFCE + Firefox) exposed via noVNC (browser) over an SSH
// tunnel, so device GUIs (FGT/FMG/FAZ) are reachable by private IP.
// Also reaches the spoke web server via TGW (when deploy_customer_vpc).
// Toggle with var.deploy_jumphost.
//
// Access:
//   ssh -i <key> -L 6080:localhost:6080 ubuntu@<JumpHostPublicIP>
//   then open http://localhost:6080/vnc.html  (VNC password = var.jumphost_vnc_password)
//   inside the desktop browser: https://10.255.40.11 (FGT), :443 FMG/FAZ etc.
// =====================================================================

data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"] # Canonical

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

resource "aws_security_group" "jumphost_sg" {
  count       = var.deploy_jumphost ? 1 : 0
  name        = "jumphost-sg"
  description = "SSH bastion: inbound SSH (tunnel carries noVNC), outbound to all mgmt/spoke targets"
  vpc_id      = aws_vpc.fgtvm-vpc.id

  ingress {
    from_port   = 22
    to_port     = 22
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
    Name = "jumphost-sg"
  }
}

resource "aws_instance" "jumphost" {
  count         = var.deploy_jumphost ? 1 : 0
  ami           = data.aws_ami.ubuntu.id
  instance_type = var.jumphost_instance_type
  key_name      = var.keyname

  subnet_id              = aws_subnet.fmgpublicsubnetaz1.id
  vpc_security_group_ids = [aws_security_group.jumphost_sg[0].id]

  root_block_device {
    volume_size = 30
    volume_type = "gp3"
  }

  user_data = <<-EOF
    #!/bin/bash
    set -x
    exec > /var/log/jumphost-userdata.log 2>&1
    export DEBIAN_FRONTEND=noninteractive
    apt-get update -y
    apt-get install -y xfce4 xfce4-goodies dbus-x11 tigervnc-standalone-server novnc websockify wget autocutsel
    # Chrome via .deb (the Firefox snap fails to launch on EC2/VNC)
    wget -q -O /tmp/chrome.deb https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb
    apt-get install -y /tmp/chrome.deb
    mkdir -p /home/ubuntu/.config/xfce4
    printf '[DefaultApplications]\nWebBrowser=google-chrome\nTerminalEmulator=xfce4-terminal\n' > /home/ubuntu/.config/xfce4/helpers.rc
    chown -R ubuntu:ubuntu /home/ubuntu/.config
    # VNC password + XFCE startup for the ubuntu user
    mkdir -p /home/ubuntu/.vnc
    echo "${var.jumphost_vnc_password}" | vncpasswd -f > /home/ubuntu/.vnc/passwd
    chmod 600 /home/ubuntu/.vnc/passwd
    cat > /home/ubuntu/.vnc/xstartup <<'XSTART'
    #!/bin/sh
    unset SESSION_MANAGER
    unset DBUS_SESSION_BUS_ADDRESS
    autocutsel -fork
    autocutsel -selection PRIMARY -fork
    exec startxfce4
    XSTART
    chmod +x /home/ubuntu/.vnc/xstartup
    chown -R ubuntu:ubuntu /home/ubuntu/.vnc
    # VNC server (localhost only) + noVNC websocket bridge
    cat > /etc/systemd/system/vncserver.service <<'VNCUNIT'
    [Unit]
    Description=TigerVNC server (localhost)
    After=network.target
    [Service]
    Type=forking
    User=ubuntu
    Group=ubuntu
    WorkingDirectory=/home/ubuntu
    ExecStart=/usr/bin/vncserver :1 -geometry 1600x900 -depth 24 -localhost yes
    ExecStop=/usr/bin/vncserver -kill :1
    RemainAfterExit=yes
    [Install]
    WantedBy=multi-user.target
    VNCUNIT
    cat > /etc/systemd/system/novnc.service <<'NOVNCUNIT'
    [Unit]
    Description=noVNC websocket bridge
    After=vncserver.service
    Requires=vncserver.service
    [Service]
    User=ubuntu
    ExecStart=/usr/bin/websockify --web=/usr/share/novnc 6080 localhost:5901
    Restart=always
    [Install]
    WantedBy=multi-user.target
    NOVNCUNIT
    systemctl daemon-reload
    systemctl enable --now vncserver.service novnc.service
  EOF

  tags = {
    Name = "jumphost-gui"
  }
}

resource "aws_eip" "jumphost" {
  count    = var.deploy_jumphost ? 1 : 0
  domain   = "vpc"
  instance = aws_instance.jumphost[0].id

  tags = {
    Name = "jumphost-eip"
  }
}

// Reach the spoke (testing spoke VPC) web server by private IP via TGW.
resource "aws_route" "jumphost_to_customer" {
  count                  = (var.deploy_jumphost && var.deploy_customer_vpc) ? 1 : 0
  route_table_id         = aws_route_table.fmgpublicrt.id
  destination_cidr_block = var.csvpccidr
  transit_gateway_id     = aws_ec2_transit_gateway.tgw.id
}

output "JumpHostPublicIP" {
  value       = var.deploy_jumphost ? aws_eip.jumphost[0].public_ip : null
  description = "GUI bastion: ssh -i <key> -L 6080:localhost:6080 ubuntu@<ip>, then http://localhost:6080/vnc.html"
}

output "JumpHostPrivateIP" {
  value       = var.deploy_jumphost ? aws_instance.jumphost[0].private_ip : null
  description = "Bastion private IP (inside fmgpubliccidraz1)."
}