#!/bin/bash
# 01 - Minimal user data: install Apache and publish a static page.
#
# Paste into: EC2 > Launch instance > Advanced details > User data
# AMI: Amazon Linux 2023. Security group: inbound HTTP (80).
#
# What to point out:
#   - cloud-init runs this script ONCE, as root, at the FIRST boot only.
#   - No "sudo" needed (already root), no "yum update" (slow, and AL2023 is
#     locked to the release of its AMI anyway).
#   - Everything printed here ends up in /var/log/cloud-init-output.log.

dnf install -y httpd
systemctl enable --now httpd   # start now AND at every reboot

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
