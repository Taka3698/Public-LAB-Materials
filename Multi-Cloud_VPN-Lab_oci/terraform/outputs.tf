output "oci_tunnel_endpoints" {
  description = "OCI VPN headend public IPs (tunnel 1, tunnel 2)"
  value       = [for t in local.tunnels : t.vpn_ip]
}

output "oci_server_private_ip" {
  value = oci_core_instance.server.private_ip
}

output "oci_server_public_ip" {
  value = oci_core_instance.server.public_ip
}

# `terraform output -raw r2_config` -> paste into R2 (configure terminal)
output "r2_config" {
  sensitive = true
  value = templatefile("${path.module}/r2-config.tftpl", {
    home_public_ip        = var.home_public_ip
    home_bgp_asn          = var.home_bgp_asn
    r1_peer_ip            = var.r1_peer_ip
    onprem_alias_ip       = var.onprem_alias_ip
    server_private_ip     = var.server_private_ip
    client_cidr           = var.client_cidr
    snat_cidr             = var.client_snat_cidr
    snat_net              = cidrhost(var.client_snat_cidr, 0)
    snat_mask             = cidrnetmask(var.client_snat_cidr)
    migration_nat_enabled = var.migration_nat_enabled
    peers = [for i in range(2) : {
      vpn_ip      = local.tunnels[i].vpn_ip
      psk         = random_password.psk[i].result
      customer_ip = split("/", var.tunnel_inside[i].customer_ip)[0]
      oracle_ip   = split("/", var.tunnel_inside[i].oracle_ip)[0]
    }]
  })
}

output "oci_client_snat_cidr" {
  description = "Source range the OCI server sees for desktop1's LAN, null when migration NAT is off"
  value       = var.migration_nat_enabled ? var.client_snat_cidr : null
}

output "oci_server_alias_ip" {
  description = "Address desktop1 uses to reach the OCI server (DRG NAT), null when migration NAT is off"
  value       = var.migration_nat_enabled ? var.onprem_alias_ip : null
}
