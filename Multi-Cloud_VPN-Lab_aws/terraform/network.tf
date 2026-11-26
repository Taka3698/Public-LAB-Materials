resource "aws_vpc" "main" {
  cidr_block           = var.vpc_cidr
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = { Name = "${var.prefix}-vpc" }
}

resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "${var.prefix}-igw" }
}

data "aws_availability_zones" "available" {
  state = "available"
}

resource "aws_subnet" "server" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = var.server_subnet_cidr
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true

  tags = { Name = "${var.prefix}-subnet-server" }
}

# ---------- Routing ----------
# Internet for management SSH / package updates. VPN routes (CML, OCI) are not
# written here: the VGW propagates what R2 advertises over BGP.
resource "aws_route_table" "server" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.igw.id
  }

  tags = { Name = "${var.prefix}-rt-server" }
}

resource "aws_vpn_gateway_route_propagation" "server" {
  vpn_gateway_id = aws_vpn_gateway.main.id
  route_table_id = aws_route_table.server.id
}

resource "aws_route_table_association" "server" {
  subnet_id      = aws_subnet.server.id
  route_table_id = aws_route_table.server.id
}

# ---------- Security ----------
resource "aws_security_group" "server" {
  name        = "${var.prefix}-sg-server"
  description = "Test server: all from VPN side, SSH from home"
  vpc_id      = aws_vpc.main.id

  tags = { Name = "${var.prefix}-sg-server" }
}

locals {
  # Everything the AWS server must permit from the VPN side, incl. the R2 SNAT range.
  vpn_side_cidrs = distinct(concat(
    var.vpn_allowed_cidrs,
    var.migration_nat_enabled ? [var.client_snat_cidr] : [],
  ))
}

resource "aws_vpc_security_group_ingress_rule" "from_vpn" {
  for_each = toset(local.vpn_side_cidrs)

  security_group_id = aws_security_group.server.id
  cidr_ipv4         = each.value
  ip_protocol       = "-1"
  description       = "All from VPN side"
}

resource "aws_vpc_security_group_ingress_rule" "ssh_home" {
  security_group_id = aws_security_group.server.id
  cidr_ipv4         = "${var.home_public_ip}/32"
  ip_protocol       = "tcp"
  from_port         = 22
  to_port           = 22
  description       = "Management SSH from home public IP"
}

resource "aws_vpc_security_group_ingress_rule" "pmtud" {
  security_group_id = aws_security_group.server.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "icmp"
  from_port         = 3 # type: destination unreachable
  to_port           = 4 # code: fragmentation needed
  description       = "Path MTU discovery"
}

resource "aws_vpc_security_group_egress_rule" "all" {
  security_group_id = aws_security_group.server.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}
