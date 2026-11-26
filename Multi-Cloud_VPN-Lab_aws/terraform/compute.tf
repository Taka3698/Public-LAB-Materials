data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

# Free Tier eligibility depends on the account (legacy 12-month Free Tier: t2.micro,
# Free plan from 2025-07-15: t3.micro etc.). Ask EC2 which types are eligible for
# this account in this region and pick the smallest preferred one.
data "aws_ec2_instance_types" "free_tier" {
  filter {
    name   = "free-tier-eligible"
    values = ["true"]
  }
}

locals {
  # x86_64 only (the AMI below is x86_64), smallest first.
  free_tier_preference = ["t3.micro", "t2.micro"]
  free_tier_candidates = [
    for t in local.free_tier_preference : t
    if contains(data.aws_ec2_instance_types.free_tier.instance_types, t)
  ]
  instance_type = var.instance_type != null ? var.instance_type : try(local.free_tier_candidates[0], "")
}

resource "aws_key_pair" "server" {
  count = var.server_enabled ? 1 : 0

  key_name   = "${var.prefix}-key"
  public_key = file(pathexpand(var.ssh_public_key_path))
}

resource "aws_instance" "server" {
  count = var.server_enabled ? 1 : 0

  ami                    = data.aws_ssm_parameter.al2023.value
  instance_type          = local.instance_type
  subnet_id              = aws_subnet.server.id
  private_ip             = var.server_private_ip
  secondary_private_ips  = var.migration_nat_enabled ? [var.server_nat_ip] : []
  vpc_security_group_ids = [aws_security_group.server.id]
  key_name               = aws_key_pair.server[0].key_name

  metadata_options {
    http_tokens = "required" # IMDSv2 only
  }

  # t3 defaults to unlimited, which can bill CPU surplus credits. standard caps at the baseline instead.
  credit_specification {
    cpu_credits = "standard"
  }

  tags = { Name = "${var.prefix}-aws-server" }

  # A new AMI release should not replace the server.
  lifecycle {
    ignore_changes = [ami]

    precondition {
      condition     = local.instance_type != ""
      error_message = "Neither t3.micro nor t2.micro is Free Tier eligible for this account/region. Set instance_type explicitly (it will be billed)."
    }
  }
}
