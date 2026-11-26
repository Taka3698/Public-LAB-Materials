terraform {
  required_version = ">= 1.5.0"

  required_providers {
    oci = {
      source  = "oracle/oci"
      version = ">= 6.0.0"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.5.0"
    }
  }
}

# Resource Manager: auth is automatic, leave oci_profile unset.
# Local CLI: set oci_profile (e.g. "DEFAULT") to use ~/.oci/config.
provider "oci" {
  region              = var.region
  config_file_profile = var.oci_profile
}
