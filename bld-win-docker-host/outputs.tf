output "security_group_id" {
  description = "ID of the Docker remote agent security group"
  value       = aws_security_group.docker-remote-agent.id
}

output "security_group_name" {
  description = "Name of the Docker remote agent security group"
  value       = aws_security_group.docker-remote-agent.name
}

output "instance_id" {
  description = "ID of the Windows Docker host instance"
  value       = aws_instance.windows_docker_host.id
}

output "instance_private_ip" {
  description = "Private IP address of the Windows Docker host"
  value       = aws_instance.windows_docker_host.private_ip
}

output "vpc_cidr_block" {
  description = "CIDR block of the VPC used for ingress rules"
  value       = data.aws_vpc.current.cidr_block
}
