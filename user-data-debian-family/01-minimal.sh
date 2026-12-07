#!/bin/bash
# 01 - Minimal user data: install Apache and publish a static page.
#
# Paste into: EC2 > Launch instance > Advanced details > User data
# AMI: Debian 12/13 or Ubuntu Server 24.04 LTS. Security group: inbound HTTP (80).
#
# What to point out:
#   - cloud-init runs this script ONCE, as root, at the FIRST boot only.
#   - No "sudo" needed (already root).
#   - Everything printed here ends up in /var/log/cloud-init-output.log.
#
# Debian family vs Amazon Linux 2023:
#   - apt, not dnf: "apt-get update" first (the AMI has no package lists yet).
#   - The package and the service are called "apache2", not "httpd".
#   - DEBIAN_FRONTEND=noninteractive: no question can block the script.
#   - DPkg::Lock::Timeout: at first boot, Ubuntu may run its own updates and
#     hold the apt lock for a while. Wait for it instead of failing.

export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=300 update
apt-get -o DPkg::Lock::Timeout=300 install -y apache2 curl
systemctl enable --now apache2   # start now AND at every reboot

# --- Session Manager agent, only if the AMI doesn't have it -----------------
# Debian AMIs don't include it; Ubuntu AMIs do (as a snap), so this is skipped.
# The Region comes from cloud-init, which already read the instance metadata
# at boot: no metadata call here.
if ! systemctl list-unit-files | grep -q amazon-ssm-agent; then
  SSM_REGION=$(cloud-init query v1.region)
  ARCH=$(dpkg --print-architecture)   # amd64, or arm64 on Graviton
  curl -fsSL -o /tmp/amazon-ssm-agent.deb \
    "https://s3.${SSM_REGION}.amazonaws.com/amazon-ssm-${SSM_REGION}/latest/debian_${ARCH}/amazon-ssm-agent.deb"
  dpkg -i /tmp/amazon-ssm-agent.deb
  systemctl enable --now amazon-ssm-agent
fi

# Operating system name and version, as the distribution describes itself
OS=$(. /etc/os-release && echo "$PRETTY_NAME")

# ">" replaces the Apache welcome page that the package installs
cat > /var/www/html/index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>EC2 user data</title></head>
<body style="font-family: sans-serif; text-align: center; margin-top: 20vh">
  <h1>Hello from EC2 user data</h1>
  <p>This page was written by a script that ran once, as root, at first boot.</p>
  <p>Operating system: ${OS}</p>
</body>
</html>
EOF
