resource "aws_vpn_gateway" "main" {
  vpc_id          = aws_vpc.main.id
  amazon_side_asn = var.amazon_side_asn

  tags = { Name = "${var.prefix}-vgw" }
}

# R2 sits behind 3 layers of NAT. The customer gateway is the outermost public IP;
# R2 identifies itself with it (`identity local address <public ip>`) and uses NAT-T.
resource "aws_customer_gateway" "r2" {
  bgp_asn    = var.home_bgp_asn
  ip_address = var.home_public_ip
  type       = "ipsec.1"

  tags = { Name = "${var.prefix}-cgw-r2" }
}

# Fixed pre-shared keys: they live in the state independently of the VPN connection,
# so toggling vpn_enabled keeps the same PSKs. AWS rules: 8-64 chars of
# [A-Za-z0-9._], must not start with 0 -> "k" + 31 alphanumerics.
resource "random_password" "psk" {
  count   = 2
  length  = 31
  special = false
}

locals {
  vpn_psks = [for p in random_password.psk : "k${p.result}"]
}

resource "aws_vpn_connection" "home" {
  count = var.vpn_enabled ? 1 : 0

  vpn_gateway_id      = aws_vpn_gateway.main.id
  customer_gateway_id = aws_customer_gateway.r2.id
  type                = "ipsec.1"
  static_routes_only  = false # BGP

  tunnel1_inside_cidr = var.tunnel_inside_cidrs[0]
  tunnel2_inside_cidr = var.tunnel_inside_cidrs[1]

  tunnel1_preshared_key = local.vpn_psks[0]
  tunnel2_preshared_key = local.vpn_psks[1]

  # Same proposals as the OCI tunnels so R2 can share one IKEv2 proposal.
  # IKEv2: AES-256-CBC / SHA-384 / DH20, IPsec: AES-256-GCM / PFS DH20
  tunnel1_ike_versions                 = ["ikev2"]
  tunnel1_phase1_encryption_algorithms = ["AES256"]
  tunnel1_phase1_integrity_algorithms  = ["SHA2-384"]
  tunnel1_phase1_dh_group_numbers      = [20]
  tunnel1_phase1_lifetime_seconds      = 28800
  tunnel1_phase2_encryption_algorithms = ["AES256-GCM-16"]
  tunnel1_phase2_dh_group_numbers      = [20]
  tunnel1_phase2_lifetime_seconds      = 3600
  tunnel1_dpd_timeout_seconds          = 30
  tunnel1_dpd_timeout_action           = "clear"
  tunnel1_startup_action               = "add" # behind NAT: R2 must initiate

  tunnel2_ike_versions                 = ["ikev2"]
  tunnel2_phase1_encryption_algorithms = ["AES256"]
  tunnel2_phase1_integrity_algorithms  = ["SHA2-384"]
  tunnel2_phase1_dh_group_numbers      = [20]
  tunnel2_phase1_lifetime_seconds      = 28800
  tunnel2_phase2_encryption_algorithms = ["AES256-GCM-16"]
  tunnel2_phase2_dh_group_numbers      = [20]
  tunnel2_phase2_lifetime_seconds      = 3600
  tunnel2_dpd_timeout_seconds          = 30
  tunnel2_dpd_timeout_action           = "clear"
  tunnel2_startup_action               = "add"

  tags = { Name = "${var.prefix}-vpn-home" }
}
