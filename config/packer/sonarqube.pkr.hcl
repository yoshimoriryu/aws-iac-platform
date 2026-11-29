# Per-service AMI: sonarqube (code-quality server). Source = hardened base AMI.
# Unlike dora/boots this is a FULL-app bake: SonarQube is third-party software
# pinned by version in the ansible role, so a version bump IS a rebake (no
# pull-at-boot artifact). NO secrets are baked — two baked boot oneshots set the
# DB password and publish admin password + CI token to Secrets Manager at boot.
# SonarQube does NOT run at bake time, so a 2GB t4g.small build box is fine
# (the service is enabled, not started). Result AMI id is published to SSM so
# Terraform can consume it.

# Base AMI id from SSM Parameter Store (published by A's base bake). Fetched
# here so both local bakes and the pipeline resolve it from the param store —
# never hardcoded. var.source_base_ami (default "") is an optional override.
# NOTE: data blocks share ONE namespace across all *.pkr.hcl in this dir and
# dora.pkr.hcl already owns "base_ami", so this one is suffixed.
data "amazon-parameterstore" "base_ami_sonarqube" {
  name   = "${var.ssm_prefix}/base"
  region = var.region
}

source "amazon-ebs" "sonarqube" {
  region        = var.region
  instance_type = var.instance_type
  ssh_username  = var.ssh_username
  source_ami    = var.source_base_ami != "" ? var.source_base_ami : data.amazon-parameterstore.base_ami_sonarqube.value

  ami_name        = "procal-g1-sonarqube-arm64-{{timestamp}}"
  ami_description = "Procal sonarqube on hardened base (JDK 21 + on-box PostgreSQL, boot oneshots)"

  tags = {
    Name      = "procal-g1-sonarqube-arm64-{{timestamp}}"
    Role      = "sonarqube"
    Service   = "sonarqube"
    Arch      = "arm64"
    ManagedBy = "packer"
  }
}

build {
  name    = "sonarqube"
  sources = ["source.amazon-ebs.sonarqube"]

  provisioner "shell" {
    inline = ["cloud-init status --wait || true"]
  }

  # Ansible is baked into the base AMI, but guard in case the base changes.
  provisioner "shell" {
    inline = [
      "command -v ansible >/dev/null 2>&1 || { sudo apt-get update && sudo apt-get install -y ansible; }",
    ]
  }

  # Bake JDK + postgres + the pinned SonarQube zip + systemd units/oneshots.
  # Nothing is started at bake time; secrets are set at first boot per box.
  provisioner "ansible-local" {
    playbook_file = "../ansible/playbooks/sonarqube.yml"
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
    output     = "manifest-sonarqube.json"
    strip_path = true
  }
  post-processor "shell-local" {
    inline = [
      "AMI_ID=$(jq -r '.builds[-1].artifact_id' manifest-sonarqube.json | cut -d':' -f2)",
      "echo \"sonarqube AMI = $AMI_ID\"",
      "aws ssm put-parameter --region ${var.region} --name ${var.ssm_prefix}/sonarqube --type String --overwrite --value \"$AMI_ID\"",
    ]
  }
}
