# Dedicated Atlantis networking: 2 public subnets (ALB) + 1 private (box) + NAT,
# in free CIDR space 10.1.1.0-95 of the shared VPC.
variable "atlantis_vpc_id" { default = "vpc-0123456789abcdef0" }

data "aws_internet_gateway" "atlantis" {
  filter {
    name   = "attachment.vpc-id"
    values = [var.atlantis_vpc_id]
  }
}

locals {
  atlantis_net_tags = { Project = "procal", Group = var.group, ManagedBy = "terraform" }
}

resource "aws_subnet" "atlantis_public_3a" {
  vpc_id            = var.atlantis_vpc_id
  cidr_block        = "10.1.1.0/27"
  availability_zone = "ap-southeast-3a"
  tags              = merge(local.atlantis_net_tags, { Name = "${local.name}-atlantis-public-3a", Tier = "public" })
}

resource "aws_subnet" "atlantis_public_3b" {
  vpc_id            = var.atlantis_vpc_id
  cidr_block        = "10.1.1.32/27"
  availability_zone = "ap-southeast-3b"
  tags              = merge(local.atlantis_net_tags, { Name = "${local.name}-atlantis-public-3b", Tier = "public" })
}

resource "aws_subnet" "atlantis_private_3b" {
  vpc_id            = var.atlantis_vpc_id
  cidr_block        = "10.1.1.64/27"
  availability_zone = "ap-southeast-3b"
  tags              = merge(local.atlantis_net_tags, { Name = "${local.name}-atlantis-private-3b", Tier = "private" })
}

resource "aws_route_table" "atlantis_public" {
  vpc_id = var.atlantis_vpc_id
  tags   = merge(local.atlantis_net_tags, { Name = "${local.name}-atlantis-public" })
}

resource "aws_route" "atlantis_public_igw" {
  route_table_id         = aws_route_table.atlantis_public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = data.aws_internet_gateway.atlantis.id
}

resource "aws_route_table_association" "atlantis_public_3a" {
  subnet_id      = aws_subnet.atlantis_public_3a.id
  route_table_id = aws_route_table.atlantis_public.id
}

resource "aws_route_table_association" "atlantis_public_3b" {
  subnet_id      = aws_subnet.atlantis_public_3b.id
  route_table_id = aws_route_table.atlantis_public.id
}

# Egress for the Atlantis box uses the single shared NAT owned by terraform/shared.
data "terraform_remote_state" "shared" {
  backend = "s3"
  config = {
    bucket = "procal-g1-dev-tfstate"
    key    = "shared/terraform.tfstate"
    region = var.region
  }
}

resource "aws_route_table" "atlantis_private" {
  vpc_id = var.atlantis_vpc_id
  tags   = merge(local.atlantis_net_tags, { Name = "${local.name}-atlantis-private" })
}

resource "aws_route" "atlantis_private_nat" {
  route_table_id         = aws_route_table.atlantis_private.id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = data.terraform_remote_state.shared.outputs.nat_gateway_id
}

resource "aws_route_table_association" "atlantis_private_3b" {
  subnet_id      = aws_subnet.atlantis_private_3b.id
  route_table_id = aws_route_table.atlantis_private.id
}
