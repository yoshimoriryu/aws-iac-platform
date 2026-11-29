locals {
  name = "procal-${var.group}"
}

# The shared VPC and its IGW already exist in the account; this layer adopts them
# as the single source of truth and exports their ids to every env.
data "aws_internet_gateway" "shared" {
  filter {
    name   = "attachment.vpc-id"
    values = [var.vpc_id]
  }
}

# Public subnets (2 AZ) for internet-facing ALBs (prd maps) + the shared NAT.
module "public_3a" {
  source = "../modules/aws/networking/subnet"

  subnet_name             = "${local.name}-public-3a"
  vpc_id                  = var.vpc_id
  internet_gateway_id     = data.aws_internet_gateway.shared.id
  subnet_cidr             = var.public_subnet_cidr_3a
  availability_zone       = "${var.region}a"
  map_public_ip_on_launch = true
  create_igw_route        = true
}

module "public_3b" {
  source = "../modules/aws/networking/subnet"

  subnet_name             = "${local.name}-public-3b"
  vpc_id                  = var.vpc_id
  internet_gateway_id     = data.aws_internet_gateway.shared.id
  subnet_cidr             = var.public_subnet_cidr_3b
  availability_zone       = "${var.region}b"
  map_public_ip_on_launch = true
  create_igw_route        = true
}

# Private subnets (2 AZ) for the shared internal ALBs (dev/stg maps + dora).
module "alb_private_3a" {
  source = "../modules/aws/networking/subnet"

  subnet_name         = "${local.name}-alb-private-3a"
  vpc_id              = var.vpc_id
  internet_gateway_id = data.aws_internet_gateway.shared.id
  subnet_cidr         = var.alb_private_subnet_cidr_3a
  availability_zone   = "${var.region}a"
  create_igw_route    = false
}

module "alb_private_3b" {
  source = "../modules/aws/networking/subnet"

  subnet_name         = "${local.name}-alb-private-3b"
  vpc_id              = var.vpc_id
  internet_gateway_id = data.aws_internet_gateway.shared.id
  subnet_cidr         = var.alb_private_subnet_cidr_3b
  availability_zone   = "${var.region}b"
  create_igw_route    = false
}

# Single shared NAT for every environment (NAT in 3b; 3a's NAT quota is full).
resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = { Name = "${local.name}-nat" }
}

resource "aws_nat_gateway" "shared" {
  allocation_id = aws_eip.nat.id
  subnet_id     = module.public_3b.subnet_id
  tags          = { Name = "${local.name}-nat" }
}
