# AWS Server Monitoring & Incident Response Lab

A hands-on **Infrastructure Service Management (ISM)** and **cloud operations** practice lab built on AWS, Linux and Jira Service Management. I deployed a small web server, set up automated health checks and email alerts, deliberately broke it in four different ways (OS, storage, Security Group, Network ACL), and worked each failure through an ITIL-style Incident → Problem → Change process.

> **Please note:** This is a self-built **practice lab**, not a production environment. I caused every failure myself, so the "SLA" figures show how I practised the process, not performance against a real client SLA. Limitations and what I would improve are listed honestly in [Section 9](#9-limitations-and-planned-improvements).

**Author:** Tanaya Nagarkar | MCA (2026) | AWS Certified Cloud Practitioner

---

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Architecture](#2-architecture)
3. [Tools & Technologies](#3-tools--technologies)
4. [Repository Contents](#4-repository-contents)
5. [Setup: Security, Monitoring & Baseline](#5-setup-security-monitoring--baseline)
6. [Monitoring KPIs](#6-monitoring-kpis)
7. [Incident Summary & Response Times](#7-incident-summary--response-times)
8. [Incident Details, Problem & Change Records](#8-incident-details-problem--change-records)
9. [Limitations and Planned Improvements](#9-limitations-and-planned-improvements)
10. [Key Learnings](#10-key-learnings)
11. [Skills Demonstrated](#11-skills-demonstrated)
12. [Cleanup](#12-cleanup)

---

## 1. Project Overview

In a real IT operations team, when a website goes down or a disk fills up, an engineer has to **detect** it quickly, **isolate** the layer that failed, **restore** service within the agreed target, and **document** a permanent fix.

This lab practises that full loop:

* Deployed an Apache web server on an AWS EC2 Ubuntu instance.
* Wrote a Bash + Python (boto3) script, scheduled with cron every 2 minutes, that logs CPU, memory, disk and Apache status, and emails an alert through Amazon SNS when something is wrong.
* Simulated **four failures** at different layers and diagnosed each one in a structured way.
* Recorded the work in **Jira Service Management** as incident tickets, a **Problem record** and a **Change request**.
* Upgraded the instance from `t3.micro` to `t3.small` as a documented change.

## 2. Architecture

```
                    ┌────────────────────────── AWS (ap-south-1, Mumbai) ──────────────────────────┐
                    │                                                                              │
 Browser ──HTTP 80──┼─► Network ACL ──► Security Group ──► EC2 Ubuntu 24.04 + Apache2               │
                    │   (stateless,     (stateful,              │                                  │
                    │    subnet-level)   instance-level)        │ cron: every 2 minutes            │
                    │                                           ▼                                  │
                    │                                   health_check.sh ──► server_health.log      │
                    │                                           │                                  │
                    │                    Apache down or disk ≥ 80%                                 │
                    │                                           ▼                                  │
                    │              Python (boto3) ──► SNS topic "ISM-Server-Alerts" ──► Email      │
                    │              (EC2 IAM role: sns:Publish on that one topic only)              │
                    │                                                                              │
                    │   CloudWatch alarms: ISM-High-CPU-Alarm, ISM-Status-Check-Failed             │
                    └──────────────────────────────────────────────────────────────────────────────┘
```

**Troubleshooting order used in the lab** (outside in, or inside out): Apache service on the OS → Security Group → Network ACL.

## 3. Tools & Technologies

|Area|Tools|
|-|-|
|Compute & web server|AWS EC2 (Ubuntu 24.04 LTS, `t3.micro` then `t3.small`), Apache2|
|Networking & firewalls|AWS VPC, Security Groups (stateful), default VPC Network ACL (stateless)|
|Identity & access|Custom IAM role `EC2-ISM-SNS-Role` with inline policy `Publish-ISM-Alerts-Only` (no access keys stored on the server)|
|Monitoring & alerting|Amazon CloudWatch Alarms, Amazon SNS (email), Linux cron, Bash, Python 3 (boto3)|
|ITSM|Jira Service Management (free tier)|
|Linux commands used|`systemctl`, `df`, `du`, `free`, `curl`, `fallocate`, `crontab`, `top`|

## 4. Repository Contents

| File / Folder | Description |
| :--- | :--- |
| [`README.md`](README.md) | Project documentation (this file) |
| [`health_check.sh`](health_check.sh) | Monitoring script (Bash + Python/boto3), run by cron every 2 minutes |
| [`server_health.log`](server_health.log) | Real log of 645 automated checks, alerts and recovery times |
| [`screenshots/`](screenshots/) | Evidence screenshots for setup, each incident, Jira tickets and cleanup |

---

## 5. Setup: Security, Monitoring & Baseline

### 5.1 Least-privilege IAM role and SNS email alerts

* Created IAM role **`EC2-ISM-SNS-Role`** with an inline policy **`Publish-ISM-Alerts-Only`** that allows only `sns:Publish`, and only on the `ISM-Server-Alerts` topic ARN.
* Attached the role to the EC2 instance, so **no AWS access keys are stored on the server**.
* Created the SNS topic `ISM-Server-Alerts` and confirmed an email subscription.

|IAM policy|SNS subscription confirmed|
|-|-|
|![IAM policy](screenshots/a_setup-1-iam-policy.png)|![SNS confirmed](screenshots/b_setup-2-sns-confirmed.png)|

### 5.2 Web server and CloudWatch alarms

* Launched an Ubuntu 24.04 EC2 instance (`t3.micro`) in `ap-south-1` and installed `apache2`, serving the default page on HTTP port 80.
* Created two CloudWatch alarms: **`ISM-High-CPU-Alarm`** (CPU ≥ 70%) and **`ISM-Status-Check-Failed`** (status check failed ≥ 1). CPU peaked at 45.8% during the lab, so the CPU alarm stayed in `OK` and acted as a preventive threshold.

|CloudWatch alarms|Apache baseline|
|-|-|
|![CloudWatch alarms](screenshots/c_setup-3-cloudwatch-alarms.png)|![Apache baseline](screenshots/d_setup-4-apache-baseline.png)|

### 5.3 Automated health check (cron)

`health_check.sh` runs every 2 minutes and:

1. Logs **CPU %, memory %, root disk %, and Apache status** to `server_health.log`.
2. If Apache is not `active`, logs a **CRITICAL ALERT** and publishes an SNS email through boto3.
3. If root disk usage is **≥ 80%**, logs a **WARNING ALERT** and publishes an SNS email.

Cron entry:

```cron
*/2 * * * * /home/ubuntu/ism-monitoring/health_check.sh
```

Sample log line:

```
[2026-12-10 02:15:21] CPU: 4.8% | Memory: 37.78% | Disk: 37% | Apache: active
```

![Bash and cron setup](screenshots/e_setup-5-bash-cron.png)

**To reproduce:** launch an Ubuntu EC2 instance with the IAM role attached, then:

```bash
sudo apt update && sudo apt install -y apache2 python3-boto3 cron
mkdir -p ~/ism-monitoring && cd ~/ism-monitoring
# copy health_check.sh here and replace <YOUR-AWS-ACCOUNT-ID> in TOPIC_ARN
chmod +x health_check.sh
crontab -e     # add the cron entry above
```

---

## 6. Monitoring KPIs

All figures below were calculated directly from `server_health.log`.

|KPI|Result|
|-|-|
|Total automated health checks|**645** (log spans 2026-12-10 02:15 to 2026-12-11 08:56 UTC)|
|Average CPU utilisation|**4.1%** (peak 45.8%)|
|Average memory utilisation|**33.5%** (about 37% on `t3.micro`, about 20% on `t3.small`)|
|Root disk utilisation|Baseline 37-38%, **peak 89%** during ISM-15|
|Alert events logged|**60** (25 critical, 35 warning)|
|Apache "active" in log|96.1% of checks (see note)|

**Notes on these numbers**

* The 96.1% is **not a real availability figure**. It includes the outages I caused on purpose, and it counts only the checks the script actually ran.
* The log contains **two gaps of about 4.7 hours** where the instance was stopped between work sessions. The second gap is the period of the `t3.micro` → `t3.small` resize.
* "Alert events" are alert lines written by the script. The script re-alerts on every 2-minute run while a condition persists, which is why two real incidents produced so many alerts (see [Section 9](#9-limitations-and-planned-improvements)).
* The log also includes an early setup test on 2026-12-10 (03:12 UTC) and a short re-test on 2026-12-11 (08:54 UTC) to capture the browser error screen.

---

## 7. Incident Summary & Response Times

**Priority rules used in this lab (self-defined for practice):** full website outage = **P1 (1-hour target)**; resource warning while the site stays online = **P2 (2-hour target)**.

|Ticket|Incident|Priority|Detected (UTC)|Resolved (UTC)|Time to resolve|Timing source|
|-|-|-|-|-|-|-|
|ISM-14|Apache web server stopped|P1|2026-12-10 14:31|2026-12-10 15:01|~30 min|`server_health.log` + `systemctl status`|
|ISM-15|Root disk usage reached 89%|P2|2026-12-10 16:08|2026-12-10 17:13|~65 min|`server_health.log`|
|ISM-16|Port 80 removed from Security Group|P1|Lab test|Lab test|Not timed (single-step fix)|No log evidence|
|ISM-17|Network ACL deny rule #50 on port 80|P1|Lab test|Lab test|Not timed (single-step fix)|No log evidence|
|ISM-18|Problem record linking ISM-16 and ISM-17|n/a|n/a|n/a|n/a|Jira|
|ISM-19|Change request: `t3.micro` → `t3.small`|n/a|n/a|n/a|n/a|Jira + EC2 console|

**About the Jira tickets**

* The tickets (ISM-14 to ISM-19) were created in Jira **after** the live testing, to practise ITIL record-keeping. They were not raised in real time.
* Target SLAs (1h / 2h) are written into the ticket titles. I did not configure Jira's SLA engine, so the "Time to resolution" column in Jira does not reflect the actual fix times in the table above.
* The problem-link screenshot (`ism18-1`) was captured while the tickets carried earlier draft numbers and priority labels; the final numbering is ISM-14 to ISM-19, as shown in the completed queue screenshot.

![Jira queue: all tickets completed](screenshots/jira-completed.png)

---

## 8. Incident Details, Problem & Change Records

### ISM-14: Apache web server stopped (P1)

* **What happened:** I stopped `apache2` to simulate a service crash. Browsers showed `ERR_CONNECTION_REFUSED`, and the health check script sent a CRITICAL email through SNS.
* **Diagnosis:** `systemctl status apache2` showed the service as `inactive (dead)`. "Connection refused" means the server was reachable but nothing was listening on port 80.
* **Resolution:** `sudo systemctl start apache2`, then confirmed the service was `active (running)` and the site returned HTTP 200 again.
* **Prevention (recommended):** configure `Restart=on-failure` for the Apache systemd unit so it restarts itself after a crash.

|Refused connection|SNS alert email|Service restored|
|-|-|-|
|![Refused](screenshots/ism14-1-refused.png)|![SNS alert](screenshots/ism14-2-sns-alert.png)|![Restored](screenshots/ism14-3-restored.png)|

### ISM-15: Root disk usage reached 89% (P2)

* **What happened:** I created a 3.5 GB file with `sudo fallocate -l 3500M /var/log/dummy_logs.bin`, raising root disk usage from 38% to 89%. A WARNING alert was sent while the website stayed online.
* **Diagnosis:** `df -h /` showed the partition at 89%, and `sudo du -sh /var/log/*` located where the space went.
* **Resolution:** Deleted the file with `sudo rm -f /var/log/dummy_logs.bin` and confirmed disk usage returned to 38%.
* **Note:** Part of the ~65-minute window went into fixing an error in `health_check.sh` (visible in the first screenshot), so this time is not a clean measure of fix speed.
* **Prevention (recommended):** enable and verify `logrotate`, and keep the 80% disk alert threshold.

|Disk full|SNS warning|Disk cleaned|
|-|-|-|
|![Disk full](screenshots/ism15-1-disk-full.png)|![SNS warning](screenshots/ism15-2-sns-warning.png)|![Disk cleaned](screenshots/ism15-3-disk-cleaned.png)|

### ISM-16: Security Group blocked HTTP port 80 (P1)

* **What happened:** I removed the inbound HTTP (TCP 80) rule from the EC2 Security Group. Browsers showed `ERR_CONNECTION_TIMED_OUT`.
* **Diagnosis:** `systemctl status apache2` showed Apache still `active (running)`, which pointed away from the OS and toward the network. The Security Group inbound rules confirmed port 80 was missing. (A *timeout*, as opposed to *refused*, usually means packets are being dropped by a firewall.)
* **Resolution:** Re-added the inbound rule HTTP / TCP 80 / `0.0.0.0/0` and confirmed the site loaded immediately.
* **Security note:** SSH (port 22) was left open to `0.0.0.0/0` during the lab because my mobile IP changed often. **In production, SSH should be restricted to a VPN or office IP range**, or replaced with AWS Systems Manager Session Manager.
* **Prevention (recommended):** require change approval and peer review before editing Security Group rules.

|Rule removed|Site timing out|Rule restored|
|-|-|-|
|![SG removed](screenshots/ism16-1-sg-removed.png)|![Timed out](screenshots/ism16-2-timed-out.png)|![SG restored](screenshots/ism16-3-sg-restored.png)|

### ISM-17: Network ACL denied HTTP port 80 (P1)

* **What happened:** I added an inbound **DENY** rule (rule #50, TCP 80) to the default VPC Network ACL. NACL rules are evaluated in ascending order, so rule #50 matched before the default `ALLOW` rule #100, and web traffic was dropped.
* **Diagnosis:** Apache and the Security Group were both healthy, so I checked the subnet's NACL inbound rules and found rule #50.
* **Resolution:** Deleted rule #50, so traffic fell through to rule #100 (`ALLOW`), and the site loaded again.
* **Design note:** I edited the *default* VPC NACL for convenience. In production, I would use custom NACLs attached to dedicated subnets.
* **Prevention (recommended):** document NACL dependencies and require peer review before changing subnet-level rules.

|Deny rule added|Site blocked|Rule removed|
|-|-|-|
|![NACL deny](screenshots/ism17-1-nacl-deny.png)|![NACL blocked](screenshots/ism17-2-nacl-blocked.png)|![NACL restored](screenshots/ism17-3-nacl-restored.png)|

**Security Group vs Network ACL (key difference learned):**

||Security Group|Network ACL|
|-|-|-|
|Level|Instance|Subnet|
|State|Stateful (return traffic allowed automatically)|Stateless (return traffic needs its own rule)|
|Rules|Allow only|Allow and Deny|
|Evaluation|All rules together|In ascending rule-number order, first match wins|

### ISM-18 (PRB-01): Problem record for repeated firewall outages

* **Context:** ISM-16 and ISM-17 were two firewall-layer outages caused by manual edits, so I linked them under one Problem record.
* **Root cause:** Manual, unreviewed edits to Security Groups and Network ACLs.
* **Permanent fix (proposed):** a mandatory change-control and peer-review step before modifying any live firewall rule.

![Problem record linked](screenshots/ism18-1-problem-linked.png)

### ISM-19 (CHG-01): Change request, EC2 upgrade `t3.micro` → `t3.small`

* **Reason:** `t3.micro` has 1 GiB of RAM, and memory sat at about 37%. `t3.small` has 2 GiB, giving more headroom.
* **Result:** The instance was stopped, resized and started again. It passed 3/3 status checks, `free -h` showed 1.9 GiB total memory with about 375 MiB used (around 20%), and `curl -I` returned **HTTP/1.1 200 OK**.

|Instance running as `t3.small`|RAM check and HTTP 200|
|-|-|
|![t3.small](screenshots/ism19-1-ec2-t3small.png)|![RAM and HTTP 200](screenshots/ism19-2-ram-http200.png)|

---

## 9. Limitations and Planned Improvements

I want this project to be honest about what it does and doesn't prove.

|Limitation|What I would do in a real setup|
|-|-|
|**The script only checks whether Apache is running.** In ISM-16 and ISM-17, Apache was healthy but the firewall blocked users, so the script did not alert; I found those by loading the site in a browser.|Add an **external HTTP check** (Route 53 health check or CloudWatch Synthetics canary) that tests the site the way a user would.|
|**The monitor runs on the server it monitors.** If the whole instance dies, the script dies too.|Rely on external monitoring plus the CloudWatch status-check alarm.|
|**Alerts repeat every 2 minutes** while a condition persists, which creates alert noise.|Add de-duplication (alert once, then send a reminder or recovery notice) and escalation.|
|**Failures were self-inflicted**, so "detected" time is the moment I caused the failure and SLA results are not meaningful.|Measure real MTTD and MTTR from genuine incidents.|
|**Tickets were created after testing** and Jira's SLA engine was not configured.|Raise tickets in real time with SLA timers enabled.|
|**Prevention items are recommendations** (systemd `Restart=on-failure`, `logrotate` verification, peer-review process); they were not all implemented in this lab.|Implement and test each one, then record it in the Problem/Change tickets.|
|**SSH was open to `0.0.0.0/0`** during testing.|Restrict to a known IP/VPN or use Session Manager.|
|**Single instance, single AZ, default VPC.**|Multi-AZ design, custom VPC/subnets, load balancer.|

## 10. Key Learnings

* **Read the error message.** `Connection refused` pointed to a stopped service, while `Connection timed out` pointed to a firewall. The error type narrows the problem layer before you touch anything.
* **Troubleshoot layer by layer** (OS, Security Group, Network ACL) instead of guessing.
* **Security Groups and NACLs behave differently**: stateful vs stateless, and NACL rule order matters.
* **Monitoring must test what the user experiences.** A "service running" check can pass while users are still locked out.
* **Least privilege matters.** An IAM role limited to one action on one topic avoids storing credentials on the server.
* **ITIL separates the questions:** an *incident* restores service, a *problem* removes the root cause, and a *change* controls how risky modifications are made.

## 11. Skills Demonstrated

* **ITIL / ITSM:** incident, problem and change records in Jira Service Management, with priorities and SLA targets.
* **AWS operations:** EC2, VPC Security Groups, Network ACLs, CloudWatch alarms, SNS, IAM roles.
* **Linux troubleshooting:** `systemctl`, `df`, `du`, `free`, `curl`, `crontab`.
* **Automation:** Bash and Python (boto3) monitoring script scheduled with cron.
* **KPI tracking:** CPU, memory, disk and service status from a structured log.
* **Documentation:** runbook-style incident write-ups with evidence.

## 12. Cleanup

After finishing the lab, I **terminated the EC2 instance** to avoid ongoing AWS charges.

![EC2 instance terminated](screenshots/ec2_termination_end.png)

---

*Account IDs, IP addresses and email addresses in the screenshots and script have been redacted or replaced with placeholders.*