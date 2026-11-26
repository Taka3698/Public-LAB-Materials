variable "region" {
  description = "AWS region"
  type        = string
  default     = "ap-southeast-2"
}

variable "aws_profile" {
  description = "Profile name in ~/.aws/config (null = default credential chain)"
  type        = string
  default     = null
}

variable "prefix" {
  description = "Prefix for Name tags"
  type        = string
  default     = "homelab"
}

# ---------- Network ----------
variable "vpc_cidr" {
  type    = string
  default = "10.20.0.0/16"
}

variable "server_subnet_cidr" {
  type    = string
  default = "10.20.1.0/24"
}

variable "server_private_ip" {
  type    = string
  default = "10.20.1.10"
}

# CIDRs allowed to reach the AWS server over the VPN:
# CML side (incl. the R2 tunnel /30s) and OCI (10.10.0.0/16, transit via R2).
# 172.16.2.0/24 (OCI migration SNAT) is NOT used on the AWS side.
variable "vpn_allowed_cidrs" {
  type    = list(string)
  default = ["192.168.0.0/16", "10.10.0.0/16"]
}

# ---------- VPN / Customer gateway (R2) ----------
# Only the VPN connection is billed (~$0.05/h); the VGW and CGW are free.
# false = delete just the VPN connection; true = recreate it. The PSKs are fixed
# (random_password in vpn.tf), so after recreating only the two AWS tunnel
# outside IPs change on R2.
variable "vpn_enabled" {
  description = "Create the Site-to-Site VPN connection (the billed part)"
  type        = bool
  default     = true
}

variable "home_public_ip" {
  description = "Public IPv4 seen from the internet (outermost NAT address in front of R2)"
  type        = string
  # No default: set it in terraform.tfvars (or the Resource Manager variable).
}

variable "home_bgp_asn" {
  description = "BGP ASN of R2 (customer gateway)"
  type        = number
  default     = 65002
}

variable "amazon_side_asn" {
  description = "BGP ASN of the virtual private gateway"
  type        = number
  default     = 64512
}

# Inside-tunnel /30s: index 0 = tunnel 1, index 1 = tunnel 2. AWS takes .1, R2 takes .2.
# Must avoid AWS-reserved 169.254.0.0/30 ... 169.254.5.0/30 and 169.254.169.252/30,
# and OCI's 169.254.20.0/29.
variable "tunnel_inside_cidrs" {
  type    = list(string)
  default = ["169.254.30.0/30", "169.254.30.4/30"]

  validation {
    condition     = length(var.tunnel_inside_cidrs) == 2
    error_message = "Exactly two /30s are required (tunnel 1, tunnel 2)."
  }
}

# ---------- R2 (used only to generate r2_aws_config) ----------
variable "r2_wan_interface" {
  description = "R2 interface connected to the new external connector (tunnel source for AWS)"
  type        = string
  default     = "Ethernet0/3"
}

variable "r2_wan_gateway" {
  description = "Next hop behind the new external connector. Bridge mode on CML = the VMware NAT gateway."
  type        = string
  default     = "192.168.220.2"
}

variable "oci_snat_cidr" {
  description = "OCI migration SNAT range advertised by R2; filtered out towards AWS"
  type        = string
  default     = "172.16.2.0/24"
}

variable "oci_peer_ips" {
  description = "OCI BGP peers on R2 (Tunnel1, Tunnel2); used to keep the AWS SNAT range away from OCI"
  type        = list(string)
  default     = ["169.254.20.1", "169.254.20.5"]
}

variable "r1_peer_ip" {
  description = "R1 address on the R1-R2 link (R2's eBGP neighbor)"
  type        = string
  default     = "10.0.12.1"
}

# ---------- Migration NAT on R2 (AWS = 2nd priority for 192.168.1.10) ----------
# desktop1 -> 192.168.1.10: OCI server (1st) -> AWS server (2nd) -> on-prem ubuntu1 (3rd).
# The VGW cannot NAT, so R2 translates when the traffic leaves through Tunnel3/4:
#   src 192.168.2.0/24 -> 172.17.2.0/24, dst 192.168.1.10 -> server_nat_ip
variable "migration_nat_enabled" {
  description = "true: AWS server is the 2nd target for onprem_alias_ip (NAT + tracked routes on R2)"
  type        = bool
  default     = true
}

variable "onprem_alias_ip" {
  description = "On-prem address the cloud servers are presented as (ubuntu1)"
  type        = string
  default     = "192.168.1.10"
}

variable "client_cidr" {
  description = "Client LAN behind R2 (desktop1)"
  type        = string
  default     = "192.168.2.0/24"
}

variable "client_snat_cidr" {
  description = "What client_cidr becomes as seen by the AWS server. Same prefix length as client_cidr (1:1)."
  type        = string
  default     = "172.17.2.0/24"
}

# A secondary IP on the AWS server, used only as the NAT target. The primary
# (server_private_ip) stays untranslated, so R2's probe, ubuntu1 <-> AWS and
# desktop1 -> 10.20.1.10 keep working with real addresses.
variable "server_nat_ip" {
  description = "AWS server address that 192.168.1.10 is translated to (must be in server_subnet_cidr)"
  type        = string
  default     = "10.20.1.11"
}

# ---------- Compute ----------
variable "server_enabled" {
  description = "Create the test EC2 instance (10.20.1.10)"
  type        = bool
  default     = true
}

variable "instance_type" {
  description = "null = pick a Free Tier eligible type for THIS account automatically (see compute.tf)"
  type        = string
  default     = null
}

variable "ssh_public_key_path" {
  description = "Path to the SSH public key for ec2-user"
  type        = string
  default     = "~/.ssh/id_ed25519.pub"
}
