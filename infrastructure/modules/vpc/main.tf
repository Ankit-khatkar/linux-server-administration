provider "aws" {
  region = "ap-south-1"
}

data "aws_ami" "amazon_linux" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

module "vpc" {
  source  = "terraform-aws-modules/vpc/aws"
  version = "~> 5.0"

  name = "my-vpc"
  cidr = "10.0.0.0/16"

  azs             = ["ap-south-1a"]
  private_subnets = ["10.0.1.0/24"]
  public_subnets  = ["10.0.101.0/24"]

  enable_nat_gateway = false
  enable_vpn_gateway = false

  tags = {
    Terraform   = "true"
    Environment = "dev"
  }
}

variable "admin_cidr" {
  type        = string
  description = "Your public IPv4 in /32 CIDR for SSH"
}

resource "aws_security_group" "public_sg" {
  name   = "public-sg"
  vpc_id = module.vpc.vpc_id
}

resource "aws_security_group" "private_sg" {
  name   = "private-sg"
  vpc_id = module.vpc.vpc_id
}

resource "aws_vpc_security_group_ingress_rule" "public_ssh" {
  security_group_id = aws_security_group.public_sg.id
  cidr_ipv4         = var.admin_cidr
  from_port         = 22
  to_port           = 22
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "private_from_public_app" {
  security_group_id            = aws_security_group.private_sg.id
  referenced_security_group_id = aws_security_group.public_sg.id
  from_port                    = 3000
  to_port                      = 3000
  ip_protocol                  = "tcp"
}


locals {
  public_web_ports = {
    http  = 80
    https = 443
  }
}

resource "aws_vpc_security_group_ingress_rule" "public_web_ipv4" {
  for_each = local.public_web_ports

  security_group_id = aws_security_group.public_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = each.value
  to_port           = each.value
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "public_all_out" {
  security_group_id = aws_security_group.public_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

resource "aws_vpc_security_group_egress_rule" "private_all_out" {
  security_group_id = aws_security_group.private_sg.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}



variable "instances" {
  type = map(object({
    subnet_key       = string
    assign_public_ip = bool
    instance_type    = string
  }))
  default = {
    public_instance = {
      subnet_key       = "public"
      assign_public_ip = true
      instance_type    = "t3.micro"
    }
    private_instance = {
      subnet_key       = "private"
      assign_public_ip = false
      instance_type    = "t3.micro"
    }
  }
}


resource "aws_instance" "servers" {
  for_each = var.instances

  ami                         = data.aws_ami.amazon_linux.id
  instance_type               = each.value.instance_type
  subnet_id                   = each.value.subnet_key == "public" ? module.vpc.public_subnets[0] : module.vpc.private_subnets[0]
  associate_public_ip_address = each.value.assign_public_ip
  vpc_security_group_ids      = [each.key == "public_instance" ? aws_security_group.public_sg.id : aws_security_group.private_sg.id]

  tags = {
    Name = each.key
  }
}

