output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.main.id
}

output "vpc_cidr" {
  description = "CIDR block of the VPC."
  value       = aws_vpc.main.cidr_block
}

output "availability_zones" {
  description = "AZs used by the subnets."
  value       = local.azs
}

output "public_subnet_ids" {
  description = "IDs of the public subnets."
  value       = aws_subnet.public[*].id
}

output "private_subnet_ids" {
  description = "IDs of the private subnets."
  value       = aws_subnet.private[*].id
}

output "nat_gateway_public_ip" {
  description = "Public IP of the NAT Gateway (null when disabled)."
  value       = try(aws_eip.nat[0].public_ip, null)
}

output "web_security_group_id" {
  description = "ID of the web tier security group."
  value       = aws_security_group.web.id
}

output "app_security_group_id" {
  description = "ID of the app tier security group."
  value       = aws_security_group.app.id
}
