resource "oci_core_cpe" "home" {
  compartment_id = var.compartment_ocid
  ip_address     = var.home_public_ip
  display_name   = "${var.prefix}-cpe-r2"
}

resource "oci_core_ipsec" "home" {
  compartment_id = var.compartment_ocid
  cpe_id         = oci_core_cpe.home.id
  drg_id         = oci_core_drg.main.id
  display_name   = "${var.prefix}-ipsec-home"

  # Required by the API; ignored once tunnels use BGP.
  static_routes = var.home_cidrs

  # R2 sits behind NAT and identifies itself with the public IP
  # (`identity local address <public ip>` on R2).
  cpe_local_identifier      = var.home_public_ip
  cpe_local_identifier_type = "IP_ADDRESS"

  depends_on = [oci_core_drg_attachment.vcn]
}

data "oci_core_ipsec_connection_tunnels" "home" {
  ipsec_id = oci_core_ipsec.home.id
}

locals {
  tunnels = data.oci_core_ipsec_connection_tunnels.home.ip_sec_connection_tunnels
}

resource "random_password" "psk" {
  count   = 2
  length  = 32
  special = false # OCI shared secrets: letters, digits, spaces only
}

resource "oci_core_ipsec_connection_tunnel_management" "tunnel" {
  count = 2

  ipsec_id     = oci_core_ipsec.home.id
  tunnel_id    = local.tunnels[count.index].id
  display_name = "${var.prefix}-tunnel-${count.index + 1}"

  routing       = "BGP"
  ike_version   = "V2"
  shared_secret = random_password.psk[count.index].result

  bgp_session_info {
    customer_bgp_asn      = var.home_bgp_asn
    customer_interface_ip = var.tunnel_inside[count.index].customer_ip
    oracle_interface_ip   = var.tunnel_inside[count.index].oracle_ip
  }

  # CPE is behind 3 layers of NAT: OCI can only respond, R2 must initiate.
  oracle_can_initiate     = "RESPONDER_ONLY"
  nat_translation_enabled = "ENABLED"

  dpd_config {
    dpd_mode           = "RESPOND_ONLY"
    dpd_timeout_in_sec = 30
  }

  # Pin proposals so R2's config matches exactly.
  phase_one_details {
    is_custom_phase_one_config      = true
    custom_encryption_algorithm     = "AES_256_CBC"
    custom_authentication_algorithm = "SHA2_384"
    custom_dh_group                 = "GROUP20"
    lifetime                        = 28800
  }

  phase_two_details {
    is_custom_phase_two_config  = true
    custom_encryption_algorithm = "AES_256_GCM"
    is_pfs_enabled              = true
    dh_group                    = "GROUP20"
    lifetime                    = 3600
  }
}
