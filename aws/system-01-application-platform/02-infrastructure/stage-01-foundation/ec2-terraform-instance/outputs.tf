# outputs.tf
# Defines outputs that Terraform will display after resources are created

output "instance_id" {
  description = "ID of the EC2 instance"
  value       = aws_instance.ec2_instance.id
}

output "public_ip" {
  description = "Public IPv4 address of the EC2 instance, assigned by its default subnet"
  value       = aws_instance.ec2_instance.public_ip
}
