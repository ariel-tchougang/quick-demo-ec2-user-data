#!/bin/bash
# 02 - DELIBERATELY BROKEN: reads instance metadata the "old" way (IMDSv1).
# Debian 12/13 or Ubuntu Server 24.04 LTS.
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

export DEBIAN_FRONTEND=noninteractive
apt-get -o DPkg::Lock::Timeout=300 update
apt-get -o DPkg::Lock::Timeout=300 install -y apache2 curl
systemctl enable --now apache2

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
