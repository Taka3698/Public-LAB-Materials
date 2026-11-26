resource "oci_core_vcn" "main" {
  compartment_id = var.compartment_ocid
  cidr_blocks    = [var.vcn_cidr]
  display_name   = "${var.prefix}-vcn"
  dns_label      = "homelab"
}

resource "oci_core_internet_gateway" "igw" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}-igw"
  enabled        = true
}

# ---------- DRG (VPN termination) ----------
resource "oci_core_drg" "main" {
  compartment_id = var.compartment_ocid
  display_name   = "${var.prefix}-drg"
}

resource "oci_core_drg_attachment" "vcn" {
  drg_id       = oci_core_drg.main.id
  display_name = "${var.prefix}-drg-vcn-attach"

  network_details {
    id   = oci_core_vcn.main.id
    type = "VCN"
  }
}

# ---------- Routing ----------
resource "oci_core_route_table" "server" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}-rt-server"

  # Internet (for management SSH / package updates)
  route_rules {
    destination       = "0.0.0.0/0"
    destination_type  = "CIDR_BLOCK"
    network_entity_id = oci_core_internet_gateway.igw.id
  }

  # Home (CML) and future AWS via the DRG / IPsec
  dynamic "route_rules" {
    for_each = toset(local.vpn_side_cidrs)
    content {
      destination       = route_rules.value
      destination_type  = "CIDR_BLOCK"
      network_entity_id = oci_core_drg.main.id
    }
  }

  depends_on = [oci_core_drg_attachment.vcn]
}

# ---------- Security ----------
resource "oci_core_security_list" "server" {
  compartment_id = var.compartment_ocid
  vcn_id         = oci_core_vcn.main.id
  display_name   = "${var.prefix}-sl-server"

  egress_security_rules {
    destination = "0.0.0.0/0"
    protocol    = "all"
  }

  # Everything from the VPN side (home / AWS)
  dynamic "ingress_security_rules" {
    for_each = toset(local.vpn_side_cidrs)
    content {
      source   = ingress_security_rules.value
      protocol = "all"
    }
  }

  # Management SSH from the home public IP only
  ingress_security_rules {
    source   = "${var.home_public_ip}/32"
    protocol = "6"
    tcp_options {
      min = 22
      max = 22
    }
  }

  # Path MTU discovery
  ingress_security_rules {
    source   = "0.0.0.0/0"
    protocol = "1"
    icmp_options {
      type = 3
      code = 4
    }
  }
}

resource "oci_core_subnet" "server" {
  compartment_id    = var.compartment_ocid
  vcn_id            = oci_core_vcn.main.id
  cidr_block        = var.server_subnet_cidr
  display_name      = "${var.prefix}-subnet-server"
  dns_label         = "server"
  route_table_id    = oci_core_route_table.server.id
  security_list_ids = [oci_core_security_list.server.id]
}
