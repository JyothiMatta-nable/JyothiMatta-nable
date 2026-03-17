locals {
  docker_port = 2375
}

data "aws_vpc" "current" {
  id = var.vpc_id
}

resource "aws_security_group" "docker-remote-agent" {
  name        = "${var.name}-windows-docker-host"
  description = "SG for Docker Remote Agent"
  vpc_id      = var.vpc_id

  ingress {
    from_port   = local.docker_port
    to_port     = local.docker_port
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.current.cidr_block]
  }

  ingress {
    from_port   = 9100
    to_port     = 9100
    protocol    = "tcp"
    cidr_blocks = [data.aws_vpc.current.cidr_block]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = merge(var.tags, {
    Name = "${var.name}-windows-docker-host"
  })
}

resource "aws_instance" "windows_docker_host" {
  ami                    = var.ami_id
  instance_type          = var.instance_type
  subnet_id              = var.subnet_id
  vpc_security_group_ids = [aws_security_group.docker-remote-agent.id]
  key_name               = var.key_name != "" ? var.key_name : null
  iam_instance_profile   = var.iam_instance_profile != "" ? var.iam_instance_profile : null

  tags = merge(var.tags, {
    Name = "${var.name}-windows-docker-host"
  })
}
