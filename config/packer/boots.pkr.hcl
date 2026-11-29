# Per-service AMI: boots (Go email worker) — DEPS-ONLY (pull-at-boot model).
# Source = hardened base AMI. This AMI bakes only the boot logic + systemd units
# (via the boots Ansible role); the binary is NOT baked — it is pulled from S3 at
# boot by pinned version. Rebake only on role/systemd/base changes, not per code
# change. Result AMI id is published to SSM for Terraform to consume.

source "amazon-ebs" "boots" {
  region        = var.region
  instance_type = var.instance_type
  ssh_username  = var.ssh_username
  source_ami    = var.source_base_ami

  ami_name        = "procal-g1-boots-arm64-{{timestamp}}"
  ami_description = "Procal boots deps-only (pull-at-boot) on hardened base"

  tags = {
    Name      = "procal-g1-boots-arm64-{{timestamp}}"
    Role      = "boots"
    Service   = "boots"
    Arch      = "arm64"
    Model     = "pull-at-boot"
    ManagedBy = "packer"
  }
}

build {
  name    = "boots"
  sources = ["source.amazon-ebs.boots"]

  provisioner "shell" {
    inline = ["cloud-init status --wait || true"]
  }

  # Bake boot logic + systemd units only. No binary is staged — the boot oneshot
  # pulls the pinned binary from S3 at first boot.
  provisioner "ansible-local" {
    playbook_file = "../ansible/playbooks/boots.yml"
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

  # Publish the built AMI id to SSM for Terraform to read (single, deps-only AMI).
  post-processor "manifest" {
    output     = "manifest-boots.json"
    strip_path = true
  }
  post-processor "shell-local" {
    inline = [
      "AMI_ID=$(jq -r '.builds[-1].artifact_id' manifest-boots.json | cut -d':' -f2)",
      "echo \"boots AMI = $AMI_ID\"",
      "aws ssm put-parameter --region ${var.region} --name ${var.ssm_prefix}/boots --type String --overwrite --value \"$AMI_ID\"",
    ]
  }
}

# rebake trigger: pick up base ami-0123456789abcdef0 (fixed alloy)
