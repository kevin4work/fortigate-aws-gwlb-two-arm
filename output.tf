
// FortiGate management IPs (port1, private mgmt subnet). No public EIP:
// reach the GUI via FortiManager GUI-proxy (FMG public IP:8082) or bastion/SSM.
output "FGT1MgmtIP" {
  value = aws_network_interface.eth0.private_ip
}

output "FGT2MgmtIP" {
  value = aws_network_interface.eth0-1.private_ip
}

output "FGT3MgmtIP" {
  value = aws_network_interface.eth0-2.private_ip
}

// FortiGate egress IPs (port3, public subnet) — SNAT source seen on the internet
output "FGT1EgressIP" {
  value = aws_eip.FGTEgressIP.public_ip
}

output "FGT2EgressIP" {
  value = aws_eip.FGTEgressIP2.public_ip
}

output "FGT3EgressIP" {
  value = aws_eip.FGTEgressIP3.public_ip
}

output "Username" {
  value = "admin"
}

output "Password_for_FGT1" {
  value = aws_instance.fgtvm.id
}

output "Password_for_FGT2" {
  value = aws_instance.fgtvm2.id
}

output "Password_for_FGT3" {
  value = aws_instance.fgtvm3.id
}

output "LoadBalancerPrivateIPAZ1" {
  value = data.aws_network_interface.vpcendpointip.private_ip
}

output "LoadBalancerPrivateIPAZ2" {
  value = data.aws_network_interface.vpcendpointipaz2.private_ip
}

output "LoadBalancerPrivateIPAZ3" {
  value = data.aws_network_interface.vpcendpointipaz3.private_ip
}

output "TestingSpokeVPC" {
  value = var.testing_spoke_vpc ? aws_vpc.customer-vpc[0].id : null
}

output "FGTVPC" {
  value = aws_vpc.fgtvm-vpc.id
}

output "TransitGatewayId" {
  value       = local.tgw_id
  description = "Transit Gateway used for centralized inspection (created lab TGW, or existing_tgw_id in production)"
}

// FortiManager / FortiAnalyzer
output "FortiManagerPublicIP" {
  value       = aws_eip.FMGPublicIP.public_ip
  description = "FortiManager public edge (port2). Admin HTTPS + FGT GUI-proxy :8082. Authorize FortiGates here."
}

// FAZ has no public IP (private log receiver); use FortiAnalyzerPrivateIP via bastion/SSM.

output "Password_for_FMG" {
  value = aws_instance.fortimanager.id
}

output "Password_for_FAZ" {
  value = aws_instance.fortianalyzer.id
}

output "FortiManagerPrivateIP" {
  value = aws_instance.fortimanager.private_ip
}

output "FortiAnalyzerPrivateIP" {
  value = aws_instance.fortianalyzer.private_ip
}
