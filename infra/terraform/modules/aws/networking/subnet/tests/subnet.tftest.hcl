mock_provider "aws" {
  mock_data "aws_vpc" {
    defaults = {
      id         = "vpc-0123456789abcdef0"
      cidr_block = "10.0.0.0/16"
    }
  }
}

variables {
  subnet_name         = "test-subnet"
  vpc_id              = "vpc-0123456789abcdef0"
  internet_gateway_id = "igw-0123456789abcdef0"
  subnet_cidr         = "10.0.1.0/24"
  availability_zone   = "ap-southeast-3a"
}

run "subnet_tagged_with_name" {
  command = plan

  assert {
    condition     = aws_subnet.main.tags["Name"] == "test-subnet"
    error_message = "Subnet Name tag must equal var.subnet_name"
  }
}

run "route_table_named_with_suffix" {
  command = plan

  assert {
    condition     = aws_route_table.main.tags["Name"] == "test-subnet-rt"
    error_message = "Route table Name tag must equal '<subnet_name>-rt'"
  }
}

run "igw_route_skipped_when_private" {
  command = plan

  variables {
    create_igw_route = false
  }

  assert {
    condition     = length(aws_route.igw) == 0
    error_message = "IGW route must not be created when create_igw_route=false"
  }
}

run "igw_route_created_when_public" {
  command = plan

  variables {
    create_igw_route = true
  }

  assert {
    condition     = length(aws_route.igw) == 1
    error_message = "IGW route must be created when create_igw_route=true"
  }

  assert {
    condition     = aws_route.igw[0].destination_cidr_block == "0.0.0.0/0"
    error_message = "IGW route must target 0.0.0.0/0"
  }
}

run "map_public_ip_defaults_false" {
  command = plan

  assert {
    condition     = aws_subnet.main.map_public_ip_on_launch == false
    error_message = "map_public_ip_on_launch must default to false (private-by-default)"
  }
}
