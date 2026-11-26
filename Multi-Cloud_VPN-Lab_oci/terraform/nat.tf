# ---------- Migration NAT on the DRG ----------
# desktop1 192.168.2.100 -> 192.168.1.10 (alias) --IPsec--> DRG
#   src 192.168.2.0/24 -> 172.16.2.0/24   (SNAT, client_snat_cidr)
#   dst 192.168.1.10   -> 10.10.1.10      (DNAT, the real OCI server)
# Replies are translated back automatically when they leave through the tunnels.
#
# NAT rules are written from the point of view of traffic ENTERING the DRG through
# the attachment that holds the policy (here: the IPsec tunnels, i.e. from CML).
# Because the rule matches source AND destination, other traffic is not touched:
# ubuntu1 (192.168.1.10) can still talk to 10.10.1.10 directly, e.g. for data copy.
#
# Which server desktop1 reaches is decided on R2, not here: a static /32 for the
# alias, tracked by an IP SLA probe to the OCI server (see r2-config.tftpl). When
# the probe fails, the /32 is withdrawn and 192.168.1.0/24 via R1 (= the real
# on-prem server) takes over automatically.

locals {
  # Everything the OCI server must route/permit back to over the VPN.
  vpn_side_cidrs = distinct(concat(
    var.vpn_allowed_cidrs,
    var.migration_nat_enabled ? [var.client_snat_cidr] : [],
  ))
}

# The policy always exists and stays attached; migration_nat_enabled only adds or
# removes the rule and the route, so toggling never has to detach the policy.
resource "oci_core_drg_nat_policy" "migration" {
  compartment_id = var.compartment_ocid
  display_name   = "${var.prefix}-natpol-migration"
}

resource "oci_core_drg_nat_policy_drg_nat_rule" "server_alias" {
  count = var.migration_nat_enabled ? 1 : 0

  drg_nat_policy_id      = oci_core_drg_nat_policy.migration.id
  drg_nat_rule_priority  = 10
  original_source        = var.client_cidr
  translated_source      = var.client_snat_cidr
  original_destination   = "${var.onprem_alias_ip}/32"
  translated_destination = "${var.server_private_ip}/32"
}

# The IPsec tunnel attachments are created by OCI together with the tunnels;
# this only takes them over to set the NAT policy.
resource "oci_core_drg_attachment_management" "ipsec_tunnel" {
  count = 2

  attachment_type   = "IPSEC_TUNNEL"
  compartment_id    = var.compartment_ocid
  drg_id            = oci_core_drg.main.id
  network_id        = local.tunnels[count.index].id
  display_name      = "${var.prefix}-drg-ipsec-attach-${count.index + 1}"
  drg_nat_policy_id = oci_core_drg_nat_policy.migration.id

  depends_on = [oci_core_ipsec_connection_tunnel_management.tunnel]
}

# Static route for the alias in the IPsec DRG route table. Oracle's tutorial uses it
# to advertise the shadow address; R2 ignores that /32 (prefix-list FROM-OCI) so
# that only its tracked static route decides. Kept so forwarding inside the DRG
# also works if translation happens after the route lookup.
resource "oci_core_drg_route_table_route_rule" "server_alias" {
  count = var.migration_nat_enabled ? 1 : 0

  drg_route_table_id         = oci_core_drg.main.default_drg_route_tables[0].ipsec_tunnel
  destination                = "${var.onprem_alias_ip}/32"
  destination_type           = "CIDR_BLOCK"
  next_hop_drg_attachment_id = oci_core_drg_attachment.vcn.id
}
