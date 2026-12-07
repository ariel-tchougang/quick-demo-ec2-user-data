#!/bin/bash
# 05 - The "flashy" page: instance card + live clock + weather + QR code.
# Red Hat Enterprise Linux, AlmaLinux or Rocky Linux 9/10.
#
#   - The QR code is drawn by the browser (JavaScript library from a CDN): no
#     package to install, and it encodes the URL actually typed (IP or DNS name).
#   - wttr.in (free third-party service): 5-second timeout, and the value is
#     kept only if it looks valid.
#   - No public IP -> fallback text instead of an IMDS error page.
#   - This file is pure ASCII (HTML entities for the symbols).
#
# Security group: inbound HTTP (80) from anywhere, so students can scan the
# QR code with their phone (mobile data) and open the page.
dnf install -y httpd
systemctl enable --now httpd
# Open port 80 in the local firewall, if firewalld runs (most cloud images don't run it)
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

# --- Instance metadata (IMDSv2) ---------------------------------------------
TOKEN=$(curl -sf --retry 5 --retry-connrefused -X PUT "http://169.254.169.254/latest/api/token" \
  -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
imds() {
  curl -sf -H "X-aws-ec2-metadata-token: $TOKEN" "http://169.254.169.254/latest/meta-data/$1"
}

INSTANCE_ID=$(imds instance-id)
INSTANCE_TYPE=$(imds instance-type)
OS=$(. /etc/os-release && echo "$PRETTY_NAME")   # e.g. "Rocky Linux 9.9 (Blue Onyx)"
AZ=$(imds placement/availability-zone)
PUBLIC_IP=$(imds public-ipv4) || PUBLIC_IP="none (private instance)"

# --- Weather near the data center (optional, third-party) -------------------
# wttr.in locates the caller by IP: here, the instance's public IP.
WEATHER=$(curl -sf -m 5 "https://wttr.in/?format=%C+%t" || true)
case "$WEATHER" in
  "" | *"<"* | *">"* | *"&"* | *nknown* | *rror* | *orry*) WEATHER="unavailable" ;;
esac
[ "${#WEATHER}" -gt 60 ] && WEATHER="unavailable"

# --- Page -------------------------------------------------------------------
# Unquoted heredoc: ${VARS} are expanded by bash. Hence no "$" and no
# backticks in the JavaScript below.
cat > /var/www/html/index.html <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>Amazon EC2 Demo</title>
  <link href="https://fonts.googleapis.com/css?family=Open+Sans&display=swap" rel="stylesheet">
  <style>
    body { font-family: "Open Sans", Arial, sans-serif; margin: 0; background: #f2f2f2; color: #324e63;
           transition: background 0.3s, color 0.3s; }
    body.dark { background: #1a1a1a; color: #fff; }
    .wrapper { display: flex; flex-direction: column; align-items: center; padding: 50px 20px; }
    .card { background: #fff; border: thin groove #9c83ff; border-radius: 15px; max-width: 500px; width: 90%;
            padding: 30px 20px; text-align: center; box-shadow: 12px 12px 2px 1px rgba(13, 28, 39, 0.4);
            transition: background 0.3s, color 0.3s; }
    body.dark .card { background: #333; }
    .title { font-weight: 700; font-size: 24px; color: #6944ff; margin-bottom: 15px; animation: pulse 2s infinite; }
    body.dark .title { color: #b9a6ff; }
    .item { margin: 12px 0; }
    .value { font-weight: 700; font-size: 20px; }
    #qr { display: inline-block; margin-top: 20px; padding: 10px; background: #fff; border-radius: 8px; }
    #qr img, #qr canvas { display: block; margin: 0 auto; }
    .hint { font-size: 12px; opacity: 0.7; }
    button { margin: 30px; padding: 10px 20px; background: #6944ff; color: #fff; border: none;
             border-radius: 8px; cursor: pointer; font-size: 15px; }
    button:hover { background: #573bd2; }
    @keyframes pulse { 0%, 100% { transform: scale(1); opacity: 1; } 50% { transform: scale(1.05); opacity: 0.7; } }
  </style>
</head>
<body>
  <div class="wrapper">
    <div class="card">
      <div class="title">Your EC2 instance is running!</div>
      <div class="item"><div>Instance ID</div><div class="value">${INSTANCE_ID}</div></div>
      <div class="item"><div>Instance type</div><div class="value">${INSTANCE_TYPE}</div></div>
      <div class="item"><div>Operating system</div><div class="value">${OS}</div></div>
      <div class="item"><div>Availability Zone</div><div class="value">${AZ}</div></div>
      <div class="item"><div>Public IP</div><div class="value">${PUBLIC_IP}</div></div>
      <div class="item"><div>Current time (your browser)</div><div class="value" id="clock">--:--:--</div></div>
      <div class="item"><div>Weather near the data center</div><div class="value">${WEATHER}</div></div>
      <div id="qr-block">
        <div id="qr"></div>
        <div class="hint">Scan me to open this page on your phone</div>
      </div>
    </div>
    <button onclick="document.body.classList.toggle('dark')">&#127769; Toggle dark mode</button>
  </div>
  <script src="https://cdnjs.cloudflare.com/ajax/libs/qrcodejs/1.0.0/qrcode.min.js"></script>
  <script>
    function tick() { document.getElementById('clock').textContent = new Date().toLocaleTimeString(); }
    tick();
    setInterval(tick, 1000);
    if (window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches) {
      document.body.classList.add('dark');
    }
    if (window.QRCode) {
      new QRCode(document.getElementById('qr'), { text: window.location.href, width: 180, height: 180 });
    } else {
      document.getElementById('qr-block').style.display = 'none';  // CDN unreachable: hide the block
    }
  </script>
</body>
</html>
EOF
