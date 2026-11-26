output "aws_tunnel_endpoints" {
  description = "AWS VPN endpoint public IPs (tunnel 1, tunnel 2)"
  value       = var.vpn_enabled ? [aws_vpn_connection.home[0].tunnel1_address, aws_vpn_connection.home[0].tunnel2_address] : null
}

output "aws_tunnel_inside" {
  description = "Inside addresses: AWS (VGW) side / R2 side"
  value = var.vpn_enabled ? [
    "${aws_vpn_connection.home[0].tunnel1_vgw_inside_address} / ${aws_vpn_connection.home[0].tunnel1_cgw_inside_address}",
    "${aws_vpn_connection.home[0].tunnel2_vgw_inside_address} / ${aws_vpn_connection.home[0].tunnel2_cgw_inside_address}",
  ] : null
}

output "aws_server_instance_type" {
  description = "Instance type actually used (auto-selected from this account's Free Tier eligible types unless instance_type is set)"
  value       = var.server_enabled ? local.instance_type : null
}

output "aws_server_private_ip" {
  value = var.server_enabled ? aws_instance.server[0].private_ip : null
}

output "aws_server_public_ip" {
  value = var.server_enabled ? aws_instance.server[0].public_ip : null
}

# `terraform output -raw r2_aws_config` -> paste into R2 (configure terminal)
# null while vpn_enabled = false.
output "r2_aws_config" {
  sensitive = true
  value = !var.vpn_enabled ? null : templatefile("${path.module}/r2-aws-config.tftpl", {
    home_public_ip        = var.home_public_ip
    home_bgp_asn          = var.home_bgp_asn
    amazon_side_asn       = var.amazon_side_asn
    wan_interface         = var.r2_wan_interface
    wan_gateway           = var.r2_wan_gateway
    oci_snat_cidr         = var.oci_snat_cidr
    oci_peer_ips          = var.oci_peer_ips
    r1_peer_ip            = var.r1_peer_ip
    migration_nat_enabled = var.migration_nat_enabled
    onprem_alias_ip       = var.onprem_alias_ip
    server_private_ip     = var.server_private_ip
    server_nat_ip         = var.server_nat_ip
    client_cidr           = var.client_cidr
    client_net            = cidrhost(var.client_cidr, 0)
    client_wildcard       = join(".", [for o in split(".", cidrnetmask(var.client_cidr)) : 255 - tonumber(o)])
    snat_cidr             = var.client_snat_cidr
    snat_net              = cidrhost(var.client_snat_cidr, 0)
    snat_mask             = cidrnetmask(var.client_snat_cidr)
    snat_prefix_len       = split("/", var.client_snat_cidr)[1]
    peers = [
      {
        vpn_ip      = aws_vpn_connection.home[0].tunnel1_address
        psk         = aws_vpn_connection.home[0].tunnel1_preshared_key
        customer_ip = aws_vpn_connection.home[0].tunnel1_cgw_inside_address
        aws_ip      = aws_vpn_connection.home[0].tunnel1_vgw_inside_address
      },
      {
        vpn_ip      = aws_vpn_connection.home[0].tunnel2_address
        psk         = aws_vpn_connection.home[0].tunnel2_preshared_key
        customer_ip = aws_vpn_connection.home[0].tunnel2_cgw_inside_address
        aws_ip      = aws_vpn_connection.home[0].tunnel2_vgw_inside_address
      },
    ]
  })
}
