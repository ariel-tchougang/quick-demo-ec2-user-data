#!/bin/bash
# 03 - The fix for 02-imdsv1-broken.sh: same page, read with IMDSv2.
# Red Hat Enterprise Linux, AlmaLinux or Rocky Linux 9/10.
#
# IMDSv2 = a session-oriented protocol:
#   1. PUT /latest/api/token  -> returns a token (valid up to 6 hours)
#   2. every GET carries the header  X-aws-ec2-metadata-token: <token>
# The PUT + custom header is what blocks most SSRF attacks: a vulnerable web
# app tricked into fetching a URL usually can only send a plain GET.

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

# 1. Ask for a token (TTL in seconds, max 21600). Retries cover early boot.
TOKEN=$(curl -sf --retry 5 --retry-connrefused -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 300")

# 2. Send the token with every metadata call
imds() {
  curl -sf -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"
}

INSTANCE_ID=$(imds instance-id)
REGION=$(imds placement/region)
AZ=$(imds placement/availability-zone)

# Operating system name and version, as the distribution describes itself
OS=$(. /etc/os-release && echo "$PRETTY_NAME")

cat > /var/www/html/index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<head><meta charset="utf-8"><title>EC2 user data</title></head>
<body style="font-family: sans-serif; text-align: center; margin-top: 20vh">
  <h1>Hello from region ${REGION} in Availability Zone ${AZ}</h1>
  <p>Instance ${INSTANCE_ID}, metadata read with IMDSv2</p>
  <p>Operating system: ${OS}</p>
</body>
</html>
EOF
