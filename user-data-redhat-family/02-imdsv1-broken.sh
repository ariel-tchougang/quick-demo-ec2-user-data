#!/bin/bash
# 02 - DELIBERATELY BROKEN: reads instance metadata the "old" way (IMDSv1).
# Red Hat Enterprise Linux, AlmaLinux or Rocky Linux 9/10.
#
# Why this file exists
#   This is the kind of script still found in many blog posts and older labs.
#   It reads the Region and the Availability Zone from the instance metadata
#   service (IMDS) WITHOUT a session token. That is IMDSv1.
#
#   When the instance requires IMDSv2 (token mandatory), IMDS answers
#   "401 Unauthorized" to every call below.
#   With these AMIs, make sure of it: Advanced details > Metadata version >
#   "V2 only (token required)". Otherwise the page works and there is no story.
#
# What students will see
#   - The instance is "Running", status checks pass, the page loads...
#   - ...but it reads "Hello from region  in Availability Zone " (empty values).
#   - cloud-init reports success: nothing in the script stopped it.
#   This is the real-world symptom: a SILENT failure, not a crash.
#
# How we diagnose it live (see the README, step 3)
#   curl -s -o /dev/null -w "%{http_code}\n" http://169.254.169.254/latest/meta-data/
#   -> 401: the metadata service is there, but refuses calls without a token.
#
# The fix: 03-imdsv2-fixed.sh (get a token first, send it with every call).
# Do NOT "fix" it by re-enabling IMDSv1 on the instance: IMDSv2 protects the
# instance credentials against SSRF attacks.

dnf install -y httpd
systemctl enable --now httpd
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

# -f: on an HTTP error, print nothing (instead of the error page) -> empty value
REGION=$(curl -sf http://169.254.169.254/latest/meta-data/placement/region)
AZ=$(curl -sf http://169.254.169.254/latest/meta-data/placement/availability-zone)

# Operating system name and version, as the distribution describes itself
OS=$(. /etc/os-release && echo "$PRETTY_NAME")

cat > /var/www/html/index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>EC2 user data</title></head>
<body style="font-family: sans-serif; text-align: center; margin-top: 20vh">
  <h1>Hello from region ${REGION} in Availability Zone ${AZ}</h1>
  <p>Operating system: ${OS}</p>
</body>
</html>
EOF
