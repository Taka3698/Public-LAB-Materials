# ---------- VCN flow logs ----------
# Flow log for the server subnet, using the classic subnet flow log
# (service "flowlogs", resource type "subnet", category "all" = every flow,
# accepted and rejected, no sampling).
#
# The newer VCN-wide flow log (category "vcn") needs a capture filter, and an
# Always Free tenancy has a limit of 0 capture filters (capture-filters-per-tenant),
# so it cannot be used here. Add one oci_logging_log per subnet if more are added.
#
# View: Console > Observability & Management > Logging > Logs > ${prefix}-flowlog-subnet-server

resource "oci_logging_log_group" "flow" {
  count = var.flow_logs_enabled ? 1 : 0

  compartment_id = var.compartment_ocid
  display_name   = "${var.prefix}-loggroup-flow"
  description    = "VCN flow logs for ${var.prefix}-vcn"
}

resource "oci_logging_log" "flow_subnet_server" {
  count = var.flow_logs_enabled ? 1 : 0

  display_name       = "${var.prefix}-flowlog-subnet-server"
  log_group_id       = oci_logging_log_group.flow[0].id
  log_type           = "SERVICE"
  is_enabled         = true
  retention_duration = var.flow_log_retention_days

  configuration {
    compartment_id = var.compartment_ocid

    source {
      source_type = "OCISERVICE"
      service     = "flowlogs"
      resource    = oci_core_subnet.server.id
      category    = "all"
    }
  }
}
