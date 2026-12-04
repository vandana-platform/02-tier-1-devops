output "vpc_id" {
  description = "ID of the VPC."
  value       = aws_vpc.main.id
}
output "public_subnet_ids" {
  description = "IDs of the public subnets, in the order of public_subnet_cidrs."
  value       = aws_subnet.public[*].id
}
output "private_subnet_ids" {
  description = "IDs of the private subnets, in the order of private_subnet_cidrs."
  value       = aws_subnet.private[*].id
}
output "nat_gateway_id" {
  description = "ID of the NAT gateway that serves both private subnets."
  value       = aws_nat_gateway.main.id
}
output "internet_gateway_id" {
  description = "ID of the internet gateway attached to the VPC."
  value       = aws_internet_gateway.main.id
}
