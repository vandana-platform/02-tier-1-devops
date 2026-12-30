# outputs.tf
# Defines the outputs that Terraform displays after the resources are created

output "alb_arn" {
  description = "ARN of the load balancer. It holds the AWS account number"
  value       = aws_lb.main.arn
}

output "alb_dns_name" {
  description = "Public DNS name of the load balancer"
  value       = aws_lb.main.dns_name
}

output "target_group_arn" {
  description = "ARN of the target group. It holds the AWS account number"
  value       = aws_lb_target_group.main.arn
}

output "alb_security_group_id" {
  description = "ID of the security group of the load balancer"
  value       = aws_security_group.alb_sg.id
}
