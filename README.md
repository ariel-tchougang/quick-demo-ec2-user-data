# Quick Demo: EC2 User Data

*Version française : [README.fr.md](README.fr.md)*

**Duration:** about 12 minutes (+ 5 minutes of preparation before class)
**Format:** 100% console, visual: everything happens in the launch wizard, the browser and a Session Manager shell.
**Story:** we bootstrap a web server with a script found "on the internet". The instance runs, the page loads... with **empty values**. We diagnose it like an operator, understand why (IMDSv2), fix it, and discover on the way that **user data runs only once**. Finale: a flashy page that students open on their phone with a QR code.

## Files

| File | Role in the demo |
|---|---|
| [user-data/01-minimal.sh](user-data/01-minimal.sh) | The simplest user data: Apache + static page. For a first contact, or to rehearse |
| [user-data/02-imdsv1-broken.sh](user-data/02-imdsv1-broken.sh) | **Deliberately broken**: reads metadata the old way (IMDSv1, no token). Starts the story |
| [user-data/03-imdsv2-fixed.sh](user-data/03-imdsv2-fixed.sh) | The fix: same page, metadata read with an IMDSv2 token |
| [user-data/04-status-card.sh](user-data/04-status-card.sh) | Clean "which instance answered?" card. Reusable for load balancer / Auto Scaling demos, and as the instance of the [metadata demo](../quick-demo-ec2-instance-metadata/README.md) |
| [user-data/05-flashy.sh](user-data/05-flashy.sh) | The finale: card + live clock + weather + QR code. Repaired version of the old `flashy-user-data.txt` |
| [user-data/06-cloud-config.yaml](user-data/06-cloud-config.yaml) | Bonus: the same page **declared** in `#cloud-config` instead of scripted |

The scripts of `user-data/` target **Amazon Linux 2023** (Amazon Linux 2 reached end of support on June 30, 2026). For Debian, Ubuntu, Red Hat Enterprise Linux, AlmaLinux or Rocky Linux, use the same files from `user-data-debian-family/` or `user-data-redhat-family/`: see [Other Linux Distributions](#other-linux-distributions).

Every page also shows the **operating system and its version**, so the class can see which AMI answered.

### What Was Broken in the Old Files

| Old file | Problem | Fixed in |
|---|---|---|
| `flashy-user-data.txt` | `yum install httpd git qrencode`: `qrencode` isn't in the AL2023 repositories, and dnf rejects the **whole** transaction, so Apache wasn't installed at all. Also: `wttr.in` called without a timeout, 404 page injected when there's no public IP, emoji that breaks a CloudFormation deploy from Windows | `05-flashy.sh` (QR code drawn by the browser, 5 s timeout + validation, fallbacks, pure ASCII) |
| `examples.txt`, example 1 | IMDSv1 calls without a token: `401` on AL2023, empty values | `02` (kept broken on purpose) then `03` |
| `examples.txt`, example 2 | Worked, but `-v` and `-w "\n"` polluted the logs and the variables | `03` |
| `user-data.bash` | `service httpd start` without `enable` (no Apache after a reboot), 100 `echo >>` lines with broken quotes, page duplicated if run twice | `04-status-card.sh` |

## Before Class (5 min)

1. Choose your Region and check that the **default VPC** exists.
2. **Recommended:** an IAM role for Session Manager (shared with the metadata demo). IAM > Roles > Create role > *AWS service* > *EC2* > policy `AmazonSSMManagedInstanceCore` > name `quick-demo-ec2-ssm-role`.
   Without it, use **EC2 Instance Connect** (needs inbound SSH 22 in the security group).
3. **Pre-launch the finale** so you don't wait for it in class: an instance named `flashy-demo` with [05-flashy.sh](user-data/05-flashy.sh), following the same wizard settings as step 1 below. Check the page and the QR code.
4. Open the scripts in an editor, ready to copy.

## The Demo (~12 min)

### 1. Launch with a script "found on the internet" (3 min)
EC2 > **Launch instance**:
- Name `user-data-demo`, AMI **Amazon Linux 2023**, type `t3.micro`, key pair: **Proceed without a key pair**.
- Network settings: tick **Allow HTTP traffic from the internet**.
- Advanced details > **IAM instance profile**: `quick-demo-ec2-ssm-role`.
- Advanced details > **User data**: paste [02-imdsv1-broken.sh](user-data/02-imdsv1-broken.sh). Present it as *"a classic script from a blog post: it installs Apache and displays the Region and the AZ"*. **Don't** reveal that it's broken.
- **Launch instance**.

While it boots (1 to 2 minutes):
> 💬 *User data is handed to **cloud-init**, which runs it **once, at the first boot, as root**. No sudo, no human: whatever the script prints goes to a log file. Limit: 16 KB.*

### 2. The symptom (1 min)
Open `http://<public IP>` (type **`http://`** explicitly, browsers try HTTPS first).

The page displays: **"Hello from region  in Availability Zone "**: empty values. Only the *Operating system* line is filled in: the script reads it from a local file, not from the metadata service.

> **The effect we're after:** everything *looks* fine. Instance running, 2/2 status checks, page served. The failure is **silent**, which is exactly what happens in real life. Ask the class: *"Did the script run? How can we know?"*

### 3. Diagnose like an operator (3 min)
Connect: instance > **Connect** > **Session Manager** > Connect.
```bash
sudo cloud-init status --long          # status: done -> for cloud-init, the script "succeeded"
sudo tail -n 15 /var/log/cloud-init-output.log   # the script's output: dnf, nothing alarming
sudo cat /var/lib/cloud/instance/user-data.txt   # the script as the instance received it
```
The script did run. So the problem is the metadata calls. Let's replay one and look at the **HTTP code**:
```bash
curl -s -o /dev/null -w "%{http_code}\n" http://169.254.169.254/latest/meta-data/placement/region
```
**`401`**: the metadata service is there, but **refuses** the request. In the console, instance > **Details** tab: **IMDSv2 = Required**.

> 💬 *The script uses IMDSv1 (a plain GET). Amazon Linux 2023 instances require **IMDSv2**: first get a token with a PUT, then send it in a header with every call. `curl -s` hides the error and bash carries on: the variables end up empty.*

### 4. The fix (2 min)
Show the 2-step IMDSv2 protocol by hand, in the same shell:
```bash
TOKEN=$(curl -s -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
curl -s -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/placement/region; echo
```
The Region appears. That's exactly what [03-imdsv2-fixed.sh](user-data/03-imdsv2-fixed.sh) does: show the diff with 02 on screen (token, then `-H` on every call).

> 💬 *Why not just switch the instance back to IMDSv1? Because the PUT + custom header blocks most **SSRF** attacks: a vulnerable web app tricked into fetching a URL can usually only send a plain GET, so it can't steal the instance's IAM credentials. We fix the script, not the security setting.*

Launch a **second** instance with the fix: same wizard settings, name `user-data-fixed`, user data = `03-imdsv2-fixed.sh`. It boots during the next step.

### 5. "Couldn't we just edit the user data?" (2 min)
On the **first** instance:
1. **Instance state** > **Stop instance**, wait for *Stopped*.
2. **Actions** > **Instance settings** > **Edit user data**: replace with `03-imdsv2-fixed.sh`, **Save**. (Only possible while the instance is stopped.)
3. **Instance state** > **Start instance**, then open the page again (**new public IP**: no Elastic IP).

The page is **still broken**.

> **The effect we're after:** students expect the new script to run. It doesn't: cloud-init runs user data **once per instance**, and the instance ID hasn't changed. Meanwhile, `user-data-fixed` displays the right values.
> 💬 *User data is a **bootstrap** mechanism, not a configuration tool. To change a server: replace it (new instance, new launch template version), or use a configuration tool (Systems Manager Run Command / State Manager, Ansible...).*

### 6. Finale: the flashy page (1 min)
Open the pre-launched `flashy-demo` instance in the browser and show the QR code: students scan it and open the page on their phone. Point out the instance ID, the AZ, the weather "near the data center", the dark mode button.

> 💬 *One bash script, and the instance configures itself at launch. Behind a load balancer, the same idea shows which instance answered each request.*

### Wrap-up (30 s)
- User data = **first boot**, **root**, **once**, logs in `/var/log/cloud-init-output.log`.
- User data is **not secret**: readable in the console (Edit user data) and by any process on the instance (`/latest/user-data`). Never put passwords in it: use Secrets Manager or Parameter Store. Follow-up: the [metadata demo](../quick-demo-ec2-instance-metadata/README.md).
- Long installs slow down every launch (and every Auto Scaling scale-out): bake them into an AMI (EC2 Image Builder) and keep user data for the last mile.
- In real life, user data lives in a **launch template**.

## Optional Variations

- **Prove it's IMDSv1:** launch 02 again with Advanced details > **Metadata version** = *V1 and V2 (token optional)*: the page works. Then explain why AWS now requires V2 by default (and the CloudWatch metric `MetadataNoToken`, used to find IMDSv1 callers before enforcing V2).
- **`#cloud-config` (2 min):** launch [06-cloud-config.yaml](user-data/06-cloud-config.yaml): same result, no curl, no token. cloud-init already knows the metadata (`cloud-init query --all`). Declarative versus imperative. The OS line comes from cloud-init too, in short form (`amzn 2023`, `ubuntu 24.04`, `rocky 9.9`...), while the scripts show the full name.
- **Absolute beginners:** start with [01-minimal.sh](user-data/01-minimal.sh) before 02.

## Other Linux Distributions

The demo runs the same way on other AMIs. Take the files with the same numbers from the folder of the family:

| Folder | AMIs | SSH user (if needed) | Session Manager agent |
|---|---|---|---|
| [user-data/](user-data/) | Amazon Linux 2023 | `ec2-user` | Preinstalled |
| [user-data-debian-family/](user-data-debian-family/) | Debian 12/13, Ubuntu Server 24.04 LTS | `admin` (Debian), `ubuntu` (Ubuntu) | Preinstalled on Ubuntu, installed by the scripts on Debian |
| [user-data-redhat-family/](user-data-redhat-family/) | Red Hat Enterprise Linux, AlmaLinux, Rocky Linux 9/10 | `ec2-user` (RHEL, AlmaLinux), `rocky` (Rocky) | Installed by the scripts |

What changes in the scripts (each file explains it in its header):

- **Debian family:** `apt-get update` first, then the `apache2` package and service (not `httpd`). `DEBIAN_FRONTEND=noninteractive` so that no question blocks the script, and a 5-minute wait for the apt lock, because Ubuntu may run its own updates at first boot. In 06, `defer: true` writes the page after Apache is installed.
- **Red Hat family:** the same `dnf` and `httpd` as Amazon Linux. In addition, port 80 is opened in **firewalld** if it runs (most cloud images don't run it). **SELinux** is enforcing: a page created in `/var/www/html` gets the right label, but in 06 cloud-init writes it before Apache is installed, hence a `restorecon` in `runcmd`.
- **Both families:** if the AMI has no **Session Manager agent** (Debian, RHEL, AlmaLinux, Rocky Linux), the script downloads it from the S3 bucket of the instance's Region and starts it, for `amd64` or `arm64` (Graviton). Ubuntu already has it (as a snap): the block is skipped. The Region comes from `cloud-init query v1.region`, not from the metadata service, so 02 stays broken only where we want it to be.

What changes in the demo:

- **Step 1, Metadata version:** Amazon Linux 2023 requires IMDSv2. With another AMI, the wizard may propose *V1 and V2 (token optional)*, and then 02 works and there is no story. Choose Advanced details > **Metadata version** = *V2 only (token required)* explicitly.
- **Step 1, connection:** nothing changes. Attach the IAM role `quick-demo-ec2-ssm-role` as usual: the scripts install the agent where it's missing, and step 3 uses Session Manager on every AMI. The diagnosis commands are the same: all these AMIs use cloud-init. As a fallback, choose a **key pair**, allow inbound **SSH (22)** from your IP, and connect with instance > **Connect** > **SSH client**, using the user of the table above.
- **AlmaLinux and Rocky Linux** come from the AWS Marketplace: free, but you accept the terms once per account. **RHEL** adds a license fee per hour, shown in the wizard.
- The installs take a bit longer than on Amazon Linux: count 2 to 3 minutes before the page is ready.

**Tested** on December 7, 2026, in Docker containers (Amazon Linux 2023, Debian 13, Ubuntu 24.04, Rocky Linux 9, AlmaLinux 9, RHEL 9 UBI), with a fake metadata service that requires the token: every script installs Apache and writes its page with the right OS. 02 shows empty values, and 03 to 05 show the metadata. The Session Manager agent (version 3.3.5828.0) is downloaded from the `eu-central-1` bucket and installed on Debian, Rocky Linux and AlmaLinux, and skipped when the Ubuntu snap is there. The `arm64` packages exist in the bucket. The three `06-cloud-config.yaml` pass `cloud-init schema`. **Not yet tested on EC2:** firewalld and SELinux on a real instance, the Metadata version the wizard proposes for these AMIs, the agent registering with Session Manager, and the jinja lines of 06.

## Troubleshooting

| Symptom | Cause / fix |
|---|---|
| The page doesn't load | Wait 1 to 2 minutes (dnf install). Type `http://` explicitly. Check the HTTP inbound rule and the public IP |
| `cloud-init status` says `running` | The script isn't finished: `sudo cloud-init status --wait` |
| `cloud-init status` says `error` | Read `/var/log/cloud-init-output.log` (script output) and `/var/log/cloud-init.log` (cloud-init itself) |
| `/bin/bash^M: bad interpreter` in the log | The script has Windows line endings (CRLF). The provided files use LF; check your editor before copying |
| Session Manager: *not connected* | No IAM role, or the agent hasn't registered yet (wait 1 min). Attach the role: Actions > Security > Modify IAM role. Otherwise use EC2 Instance Connect |
| Flashy page: weather *unavailable* | wttr.in is a free third-party service (down or rate-limited). The rest of the page still works |
| Flashy page: no QR code | The browser can't reach cdnjs.cloudflare.com (corporate proxy). The block is hidden automatically |
| 06: page shows `{{ v1.region }}` literally | The first line isn't exactly `## template: jinja`, or it was lost during the copy |
| Debian/Ubuntu: `Could not get lock /var/lib/dpkg/lock-frontend` in the log | Ubuntu's own updates held apt for more than 5 minutes. Launch again, or raise `DPkg::Lock::Timeout` |
| Red Hat family: `403 Forbidden` | SELinux label: the page was moved there instead of being created there. `sudo restorecon -R /var/www/html` |
| Red Hat family: the page times out, but `systemctl status httpd` is fine | A local firewall blocks port 80. The scripts open it in firewalld; with another firewall, open it there |
| Debian or Red Hat family: Session Manager *not connected* for several minutes | The agent comes with the user data: it only registers once the script has installed it. Check the IAM role, then the agent download in the system log (Actions > Monitor and troubleshoot > Get system log), or connect with SSH |
| Another AMI: 02 shows the Region and the AZ | The instance allows IMDSv1. Launch it again with **Metadata version** = *V2 only (token required)* |

## Rehearsal Checklist

- [ ] The **Metadata version** proposed by the wizard is *V2 only (token required)* in your account/Region (an account-level default can change it).
- [ ] 02 displays empty values (and the `curl ... %{http_code}` command returns `401`).
- [ ] 05: weather displayed, QR code scannable from a phone on mobile data, dark mode.
- [ ] 06: the jinja variables are rendered.
- [ ] Step 5: after Edit user data + start, the page is indeed unchanged.
- [ ] Out of curiosity, on an instance: `dnf info qrencode` returns *No matching packages* (the root cause of the old flashy).
- [ ] Time from **Launch** to page available (usually 1 to 2 minutes).
- [ ] The *Operating system* line shows the AMI you chose.
- [ ] With another distribution: the steps of [Other Linux Distributions](#other-linux-distributions), on the AMI you plan to use in class.

## Cost and Cleanup

`t3.micro`: about **$0.01 per hour** (Free Tier eligible depending on the account), plus the 8 GB gp3 root volume. With RHEL, add the license fee per hour shown in the wizard.

- Terminate `user-data-demo`, `user-data-fixed` and `flashy-demo` (plus any instance from the variations).
- Delete the **launch-wizard-N** security groups created by the wizard (after the instances are terminated).
- Keep `quick-demo-ec2-ssm-role` if you also run the metadata demo, otherwise delete it.
