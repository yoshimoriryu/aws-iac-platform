data "amazon-parameterstore" "base_ami_maps" {
  name   = "${var.ssm_prefix}/base"
  region = var.region
}

source "amazon-ebs" "maps" {
  region        = var.region
  instance_type = var.instance_type
  ssh_username  = var.ssh_username
  source_ami    = var.source_base_ami != "" ? var.source_base_ami : data.amazon-parameterstore.base_ami_maps.value

  ami_name        = "procal-g1-maps-arm64-{{timestamp}}"
  ami_description = "Procal maps on hardened base (deps-only, boot-time artifact pull)"

  tags = {
    Name      = "procal-g1-maps-arm64-{{timestamp}}"
    Role      = "maps"
    Service   = "maps"
    Arch      = "arm64"
    ManagedBy = "packer"
  }
}

build {
  name    = "maps"
  sources = ["source.amazon-ebs.maps"]

  provisioner "shell" {
    inline = ["cloud-init status --wait || true"]
  }

  provisioner "ansible-local" {
    playbook_file = "../ansible/playbooks/maps.yml"
    playbook_dir  = "../ansible"
  }

  provisioner "shell" {
    inline = [
      "sudo apt-get clean",
      "sudo rm -rf /tmp/* /var/tmp/*",
      "sudo cloud-init clean --logs || true",
      "sudo rm -f /etc/ssh/ssh_host_*",
    ]
  }

  post-processor "manifest" {
    output     = "manifest-maps.json"
    strip_path = true
  }
  
  post-processor "shell-local" {
    inline = [
      "AMI_ID=$(jq -r '.builds[-1].artifact_id' manifest-maps.json | cut -d':' -f2)",
      "echo \"maps AMI = $AMI_ID\"",
      "aws ssm put-parameter --region ${var.region} --name ${var.ssm_prefix}/maps --type String --overwrite --value \"$AMI_ID\"",
    ]
  }
}

# rebake trigger: pick up base ami-0123456789abcdef0 (fixed alloy)
