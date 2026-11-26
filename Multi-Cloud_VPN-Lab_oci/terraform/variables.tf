variable "region" {
  description = "OCI region"
  type        = string
  default     = "ap-tokyo-1"
}

variable "oci_profile" {
  description = "Profile name in ~/.oci/config (local runs only; leave null in Resource Manager)"
  type        = string
  default     = null
}

variable "tenancy_ocid" {
  description = "Tenancy OCID (used to look up availability domains)"
  type        = string
}

variable "compartment_ocid" {
  description = "Compartment OCID where all resources are created"
  type        = string
}

variable "prefix" {
  description = "Prefix for display names"
  type        = string
  default     = "homelab"
}

# ---------- Network ----------
variable "vcn_cidr" {
  type    = string
  default = "10.10.0.0/16"
}

variable "server_subnet_cidr" {
  type    = string
  default = "10.10.1.0/24"
}

variable "server_private_ip" {
  type    = string
  default = "10.10.1.10"
}

# CIDRs on the CML (home) side reachable through the VPN.
variable "home_cidrs" {
  type    = list(string)
  default = ["192.168.1.0/24", "192.168.2.0/24"]
}

# CIDRs allowed to reach the OCI server over the VPN (home + future AWS VPC).
variable "vpn_allowed_cidrs" {
  type    = list(string)
  default = ["192.168.0.0/16", "10.20.0.0/16"]
}

# ---------- VPN / CPE ----------
variable "home_public_ip" {
  description = "Public IPv4 seen from the internet (NAT outside address of the home network)"
  type        = string
  # No default: set it in terraform.tfvars (or the Resource Manager variable).
}

variable "home_bgp_asn" {
  description = "BGP ASN of R2 (CPE)"
  type        = string
  default     = "65002"
}

# Inside-tunnel /30s: index 0 = tunnel 1, index 1 = tunnel 2.
# OCI rejects 169.254.10-19.x, 169.254.100-109.x and 169.254.192-201.x.
variable "tunnel_inside" {
  type = list(object({
    oracle_ip   = string # with prefix length
    customer_ip = string # with prefix length
  }))
  default = [
    { oracle_ip = "169.254.20.1/30", customer_ip = "169.254.20.2/30" },
    { oracle_ip = "169.254.20.5/30", customer_ip = "169.254.20.6/30" },
  ]
}

# ---------- Compute ----------
variable "instance_shape" {
  description = "VM.Standard.E2.1.Micro is Always Free (home region only)"
  type        = string
  default     = "VM.Standard.E2.1.Micro"
}

variable "instance_ocpus" {
  description = "Only used for Flex shapes"
  type        = number
  default     = 1
}

variable "instance_memory_gbs" {
  description = "Only used for Flex shapes"
  type        = number
  default     = 6
}

variable "ssh_public_key" {
  description = "SSH public key text (ssh-ed25519 AAAA...) for the opc user. Used in Resource Manager."
  type        = string
  default     = ""
}

variable "ssh_public_key_path" {
  description = "Local runs only: path to the SSH public key, used when ssh_public_key is empty"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}

# ---------- Migration NAT (NAT on DRG, IPsec tunnel attachments) ----------
# Scenario: ubuntu1 (on-prem) is migrated to the OCI server. desktop1 keeps using
# ubuntu1's address; the DRG translates it to the server's real IP.
variable "migration_nat_enabled" {
  description = "true: desktop1 reaching onprem_alias_ip is sent to the OCI server (cut over). false: back to the real ubuntu1."
  type        = bool
  default     = true
}

variable "onprem_alias_ip" {
  description = "On-prem address the OCI server is presented as (ubuntu1)"
  type        = string
  default     = "192.168.1.10"
}

variable "client_cidr" {
  description = "Client LAN on the CML side (desktop1) whose traffic to the OCI server is source-NATed"
  type        = string
  default     = "192.168.2.0/24"
}

variable "client_snat_cidr" {
  description = "What client_cidr becomes as seen by the OCI server. Must have the same prefix length as client_cidr (1:1 NAT)."
  type        = string
  default     = "172.16.2.0/24"
}

variable "r1_peer_ip" {
  description = "R1 address on the R1-R2 link (R2's eBGP neighbor), used in the generated R2 config"
  type        = string
  default     = "10.0.12.1"
}

# ---------- Logging ----------
variable "flow_logs_enabled" {
  description = "Create the VCN flow log (log group, capture filter, log)"
  type        = bool
  default     = true
}

variable "flow_log_retention_days" {
  description = "Flow log retention in days (30-180, multiple of 30)"
  type        = number
  default     = 30

  validation {
    condition     = var.flow_log_retention_days >= 30 && var.flow_log_retention_days <= 180 && var.flow_log_retention_days % 30 == 0
    error_message = "flow_log_retention_days must be 30, 60, 90, 120, 150 or 180."
  }
}
