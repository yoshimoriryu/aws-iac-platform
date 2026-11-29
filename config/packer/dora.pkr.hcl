# Per-service AMI: dora (FastAPI backend). Source = hardened base AMI.
# SSM-config model (group convention): this is a DEPS-ONLY AMI — base + python
# role + dora role (user, app dir, systemd unit, BAKED boot oneshot
# procal-dora-boot.service, migrate helper). The app artifact is NOT baked; the
# baked oneshot pulls it from S3 + reads config from SSM at boot (ENV from the
# instance tag). dora is a pure API (uvicorn binds :80 directly) — NO nginx.
# Result AMI id is published to SSM so Terraform can consume it.

# Base AMI id from SSM Parameter Store (published by A's base bake). Fetched
# here so both local bakes and the pipeline resolve it from the param store —
# never hardcoded. var.source_base_ami (default "") is an optional override.
data "amazon-parameterstore" "base_ami" {
  name   = "${var.ssm_prefix}/base"
  region = var.region
}

source "amazon-ebs" "dora" {
  region        = var.region
  instance_type = var.instance_type
  ssh_username  = var.ssh_username
  source_ami    = var.source_base_ami != "" ? var.source_base_ami : data.amazon-parameterstore.base_ami.value

  ami_name        = "procal-g1-dora-arm64-{{timestamp}}"
  ami_description = "Procal dora on hardened base (version ${var.svc_version})"

  tags = {
    Name      = "procal-g1-dora-arm64-{{timestamp}}"
    Role      = "dora"
    Service   = "dora"
    Arch      = "arm64"
    Version   = var.svc_version
    ManagedBy = "packer"
  }
}

build {
  name    = "dora"
  sources = ["source.amazon-ebs.dora"]

  provisioner "shell" {
    inline = ["cloud-init status --wait || true"]
  }

  # NOTE (Model A): no artifact is staged/baked here. The app artifact is pulled
  # at boot by Terraform user_data (S3 pull into /opt/procal-dora). This AMI is
  # deps-only, so `packer validate` passes without any staged .artifacts file.
  provisioner "ansible-local" {
    playbook_file = "../ansible/playbooks/dora.yml"
    playbook_dir  = "../ansible"
  }

  # Clean so the snapshot is tidy and has no host-specific leftovers.
  provisioner "shell" {
    inline = [
      "sudo apt-get clean",
      "sudo rm -rf /tmp/* /var/tmp/*",
      "sudo cloud-init clean --logs || true",
      "sudo rm -f /etc/ssh/ssh_host_*",
    ]
  }

  # Publish the built AMI id to SSM for Terraform to read.
  post-processor "manifest" {
    output     = "manifest-dora.json"
    strip_path = true
  }
  post-processor "shell-local" {
    inline = [
      "AMI_ID=$(jq -r '.builds[-1].artifact_id' manifest-dora.json | cut -d':' -f2)",
      "echo \"dora AMI = $AMI_ID\"",
      "aws ssm put-parameter --region ${var.region} --name ${var.ssm_prefix}/dora --type String --overwrite --value \"$AMI_ID\"",
    ]
  }

  
}

# rebake trigger: pick up base ami-0123456789abcdef0 (fixed alloy)
