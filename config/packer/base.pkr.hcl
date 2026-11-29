source "amazon-ebs" "base" {
  region        = var.region
  instance_type = var.instance_type
  ssh_username  = var.ssh_username

  ami_name        = "${var.base_ami_name_prefix}-{{timestamp}}"
  ami_description = "Procal base Ubuntu 22.04 arm64 - CIS L1 hardened, Alloy, baseline tooling"

  source_ami_filter {
    filters = {
      name                = "ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-arm64-server-*"
      root-device-type    = "ebs"
      virtualization-type = "hvm"
      architecture        = "arm64"
    }
    owners      = ["099720109477"]
    most_recent = true
  }

  tags = {
    Name      = "${var.base_ami_name_prefix}-{{timestamp}}"
    Role      = "base"
    OS        = "ubuntu-22.04"
    Arch      = "arm64"
    Hardening = "cis-l1"
    ManagedBy = "packer"
    BuildType = "full"
  }
}

# Incremental variant: starts from the PREVIOUS base AMI (var.source_ami, read
# from SSM by the pipeline) instead of upstream Ubuntu — the CIS/AIDE layer is
# already baked into the source, so the run only re-applies the light
# idempotent layers (--skip-tags hardening). ~10-15 min instead of ~80.
source "amazon-ebs" "base-incr" {
  region        = var.region
  instance_type = var.instance_type
  ssh_username  = var.ssh_username

  ami_name        = "${var.base_ami_name_prefix}-{{timestamp}}"
  ami_description = "Procal base Ubuntu 22.04 arm64 - CIS L1 hardened, Alloy, baseline tooling (incremental)"

  source_ami = var.source_ami

  tags = {
    Name      = "${var.base_ami_name_prefix}-{{timestamp}}"
    Role      = "base"
    OS        = "ubuntu-22.04"
    Arch      = "arm64"
    Hardening = "cis-l1"
    ManagedBy = "packer"
    BuildType = "incremental"
    SourceAMI = var.source_ami
  }
}

build {
  name    = "base"
  sources = ["source.amazon-ebs.base", "source.amazon-ebs.base-incr"]

  provisioner "shell" {
    inline = [
      "echo 'Waiting for cloud-init to finish...'",
      "cloud-init status --wait || true",
    ]
  }

  provisioner "shell" {
    inline = [
      "sudo apt-get update",
      "sudo apt-get install -y software-properties-common",
      "sudo add-apt-repository --yes --update ppa:ansible/ansible",
      "sudo apt-get install -y ansible",
      "ansible --version",
    ]
  }

  provisioner "ansible-local" {
    playbook_file = "../ansible/playbooks/base.yml"
    playbook_dir  = "../ansible"
    galaxy_file   = "../ansible/requirements.yml"
    # Incremental builds pass ansible_skip_tags=hardening: CIS/AIDE are already
    # baked into the source AMI, and re-running them is what makes bakes slow.
    extra_arguments = concat(
      ["--extra-vars", "alloy_remote_write_url=${var.prom_url}"],
      var.ansible_skip_tags != "" ? ["--skip-tags", var.ansible_skip_tags] : []
    )
  }

  provisioner "shell" {
    expect_disconnect = true
    inline = [
      "echo 'Rebooting to settle hardening changes...'",
      "sudo reboot",
    ]
  }

  provisioner "shell" {
    pause_before = "30s"
    inline = [
      "cloud-init status --wait || true",
      "sudo apt-get clean",
      "sudo rm -rf /tmp/* /var/tmp/*",
      "sudo cloud-init clean --logs || true",
      "sudo rm -f /etc/ssh/ssh_host_*",
    ]
  }

  post-processor "manifest" {
    output     = "manifest.json"
    strip_path = true
  }

  post-processor "shell-local" {
    inline = [
      "AMI_ID=$(jq -r '.builds[-1].artifact_id' manifest.json | cut -d':' -f2)",
      "echo \"base AMI = $AMI_ID\"",
      "aws ssm put-parameter --region ${var.region} --name ${var.ssm_prefix}/base --type String --overwrite --value \"$AMI_ID\"",
    ]
  }

  
}
