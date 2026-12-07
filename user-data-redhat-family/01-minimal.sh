#!/bin/bash
# 01 - Minimal user data: install Apache and publish a static page.
#
# Paste into: EC2 > Launch instance > Advanced details > User data
# AMI: Red Hat Enterprise Linux, AlmaLinux or Rocky Linux 9/10.
# Security group: inbound HTTP (80).
#
# What to point out:
#   - cloud-init runs this script ONCE, as root, at the FIRST boot only.
#   - No "sudo" needed (already root).
#   - Everything printed here ends up in /var/log/cloud-init-output.log.
#
# Red Hat family vs Amazon Linux 2023:
#   - Same dnf and the same "httpd" package.
#   - firewalld: if it runs, it blocks port 80 even when the security group
#     allows it. Most cloud images don't run it; the "if" below covers both.
#   - SELinux is "enforcing". A file CREATED in /var/www/html (as below) gets
#     the label Apache may read. A file created elsewhere and then MOVED there
#     with "mv" keeps its old label: Apache answers 403. Fix: restorecon -R /var/www/html

dnf install -y httpd
systemctl enable --now httpd   # start now AND at every reboot
# Open port 80 in the local firewall, if firewalld runs
if systemctl is-active --quiet firewalld; then
  firewall-cmd --permanent --add-service=http
  firewall-cmd --reload
fi

# --- Session Manager agent, only if the AMI doesn't have it -----------------
# RHEL, AlmaLinux and Rocky Linux AMIs don't include it.
# The Region comes from cloud-init, which already read the instance metadata
# at boot: no metadata call here.
if ! systemctl list-unit-files | grep -q amazon-ssm-agent; then
  SSM_REGION=$(cloud-init query v1.region)
  case $(uname -m) in aarch64) ARCH=arm64 ;; *) ARCH=amd64 ;; esac   # arm64 on Graviton
  dnf install -y \
    "https://s3.${SSM_REGION}.amazonaws.com/amazon-ssm-${SSM_REGION}/latest/linux_${ARCH}/amazon-ssm-agent.rpm"
  systemctl enable --now amazon-ssm-agent
fi

# Operating system name and version, as the distribution describes itself
OS=$(. /etc/os-release && echo "$PRETTY_NAME")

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
