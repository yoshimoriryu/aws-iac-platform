# Private subnet for the tooling boxes. Egress via our own group-managed NAT
# (aws_nat_gateway.tooling below) — we no longer read the shared bootstrap NAT
# (its output drifted to a deleted NAT id).

module "tooling_subnet" {
  source = "../../modules/aws/networking/subnet"

  subnet_name         = "${var.application}-${var.group_name}-${var.environment}-private-3b"
  vpc_id              = var.vpc_id
  internet_gateway_id = var.internet_gateway_id
  subnet_cidr         = var.tooling_subnet_cidr
  availability_zone   = var.availability_zone
  create_igw_route    = false
}

# Group-owned NAT for tooling egress. Adopt the already-live NAT via import
# (see below) so nothing is recreated:
#   terraform import aws_eip.nat          eipalloc-0123456789abcdef0
#   terraform import aws_nat_gateway.tooling nat-0123456789abcdef0
data "aws_subnet" "public_3b" {
  filter {
    name   = "tag:Name"
    values = ["${var.application}-${var.group_name}-public-3b"]
  }
}

resource "aws_eip" "nat" {
  domain = "vpc"
  tags   = merge(local.common_tags, { Name = "${var.application}-${var.group_name}-nat-eip" })
}

resource "aws_nat_gateway" "tooling" {
  allocation_id = aws_eip.nat.id
  subnet_id     = data.aws_subnet.public_3b.id
  tags          = merge(local.common_tags, { Name = "${var.application}-${var.group_name}-nat" })
}

resource "aws_route" "tooling_nat" {
  route_table_id         = module.tooling_subnet.route_table_id
  destination_cidr_block = "0.0.0.0/0"
  nat_gateway_id         = aws_nat_gateway.tooling.id
}
