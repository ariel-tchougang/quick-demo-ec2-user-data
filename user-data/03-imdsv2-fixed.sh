#!/bin/bash
# 03 - The fix for 02-imdsv1-broken.sh: same page, read with IMDSv2.
#
# IMDSv2 = a session-oriented protocol:
#   1. PUT /latest/api/token  -> returns a token (valid up to 6 hours)
#   2. every GET carries the header  X-aws-ec2-metadata-token: <token>
# The PUT + custom header is what blocks most SSRF attacks: a vulnerable web
# app tricked into fetching a URL usually can only send a plain GET.

dnf install -y httpd
systemctl enable --now httpd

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
