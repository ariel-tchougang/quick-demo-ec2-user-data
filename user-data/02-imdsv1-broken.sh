#!/bin/bash
# 02 - DELIBERATELY BROKEN: reads instance metadata the "old" way (IMDSv1).
#
# Why this file exists
#   This is the kind of script still found in many blog posts and older labs.
#   It reads the Region and the Availability Zone from the instance metadata
#   service (IMDS) WITHOUT a session token. That is IMDSv1.
#
#   Amazon Linux 2023 instances require IMDSv2 by default (token mandatory).
#   IMDS therefore answers "401 Unauthorized" to every call below.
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
