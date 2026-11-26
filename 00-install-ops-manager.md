# Install Ops Manager 9 and MongoDB 9 (Test Deployment)

Install Ops Manager 9.0 and its MongoDB 9.0 Enterprise Application Database on one host, then sign in to the web console.

> [!WARNING]
> **Test and evaluation only.** This setup runs Ops Manager on one host with no high
> availability, and the Application Database is a single `mongod`. Do not use it in
> production. See the official
> [Ops Manager basic deployment installation](https://www.mongodb.com/docs/ops-manager/current/tutorial/install-basic-deployment/)
> and [system requirements](https://www.mongodb.com/docs/ops-manager/current/core/requirements/)
> for production.

## Overview

You will:

1. Prepare the VMs, hostnames, ports, and time sync.
2. Install MongoDB 9.0 Enterprise and run it as the Application Database.
3. Install and start Ops Manager 9.0.
4. Register the first user and finish the setup wizard.

Result: a working Ops Manager console on `opsmgr-1`, ready to deploy MongoDB onto empty nodes.

## Prerequisites

- Four RHEL 10 (64-bit, x86_64) VMs, sized as below.
- `root` or `sudo` access on each VM.
- Bash 4.2 or later (default on RHEL 10).
- Internet access from `opsmgr-1` (see [Internet access](#internet-access)).

| VM | Role | vCPU | RAM | Disk |
|----|------|------|-----|------|
| `opsmgr-1` | Ops Manager Application + Application Database | 4+ | 16 GB | 100 GB on `/` |
| `new-1` | Empty node for the new replica set | 2+ | 8 GB | 50 GB+ |
| `new-2` | Empty node for the new replica set | 2+ | 8 GB | 50 GB+ |
| `new-3` | Empty node for the new replica set | 2+ | 8 GB | 50 GB+ |

This guide uses RHEL 10 as the lab OS. To use another OS, confirm support in the official compatibility docs:

- [Ops Manager host operating systems](https://www.mongodb.com/docs/ops-manager/current/core/requirements/#operating-systems-compatible-with-ops-manager)
- [MongoDB Agent and MongoDB Server operating systems](https://www.mongodb.com/docs/ops-manager/current/core/requirements/#operating-systems-compatible-with-the-mongodb-agent)
- [Install MongoDB Enterprise](https://www.mongodb.com/docs/manual/administration/install-enterprise/) (pick your OS)

Commands in this guide are for RHEL-family distributions. Adapt package and service commands for other OSes.

Sizing notes for `opsmgr-1`:

- RAM: the Ops Manager Application needs 15 GB. Use 16 GB because the Application Database runs on the same host.
- Disk: 10 GB for `/opt`, about 30 GB per month of logs, plus Application Database data.
- Keep at least 20 GiB free in `/tmp`.

Verify memory and disk on `opsmgr-1`:

```bash
vmstat -S M -s | grep "total memory"
```

```bash
df -h | grep "/$"
```

### Hostnames

Each host must report its FQDN:

```bash
hostname -f
```

Expected: a name such as `opsmgr-1.example.dev`.

Without DNS, add every host to `/etc/hosts` on each VM. Replace the IPs and domain with yours:

```text
127.0.0.1     localhost
10.15.0.5     opsmgr-1.example.dev
10.15.10.15   new-1.example.dev
10.15.10.16   new-2.example.dev
10.15.10.17   new-3.example.dev
```

### Ports

| Port | From → To | Purpose |
|------|-----------|---------|
| 8080/TCP | Browser, MongoDB Agents → `opsmgr-1` | Ops Manager console (HTTP). |
| 8443/TCP | Browser, MongoDB Agents → `opsmgr-1` | Ops Manager console (HTTPS, if enabled). |
| 22/TCP | Admin → all hosts | SSH. |
| 27017/TCP | `opsmgr-1` → each `new-*` node | Ops Manager reaches managed `mongod`. |
| 27017/TCP | `new-*` ↔ `new-*` | Replication and elections. Open both ways. |
| 587/TCP | `opsmgr-1` → SMTP host | Email (optional in this lab). |

Later guides add ports for backup, KMIP (`5696/TCP`), and LDAP. Each guide lists its own.

### Internet access

Allow HTTPS from `opsmgr-1` to:

- `downloads.mongodb.com`, `downloads.mongodb.org`: MongoDB Enterprise builds.
- `opsmanager.mongodb.com`: version manifest.
- `fastdl.mongodb.org`: MongoDB Community builds.
- `repo.mongodb.com`, `pgp.mongodb.com`: package repository and signing key.

For an air-gapped host, use Local Mode. Follow the official
[Configure Local Mode](https://www.mongodb.com/docs/ops-manager/current/tutorial/configure-local-mode/)
and
[Ops Manager system requirements](https://www.mongodb.com/docs/ops-manager/current/core/requirements/)
docs instead of the download steps below.

## Steps

Run steps 2 to 12 on `opsmgr-1` only. Do not install MongoDB on the `new-*` nodes. Ops Manager automation does that later.

### 1. Enable time sync on all VMs

Run on `opsmgr-1`, `new-1`, `new-2`, and `new-3`:

```bash
sudo dnf install -y chrony
```

```bash
sudo systemctl enable --now chronyd
```

```bash
timedatectl
```

Expected: `System clock synchronized: yes` and `NTP service: active`.

### 2. Add the MongoDB 9.0 Enterprise repository

Create `/etc/yum.repos.d/mongodb-enterprise-9.0.repo`:

```ini
[mongodb-enterprise-9.0]
name=MongoDB Enterprise Repository
baseurl=https://repo.mongodb.com/yum/redhat/$releasever/mongodb-enterprise/9.0/$basearch/
gpgcheck=1
enabled=1
gpgkey=https://pgp.mongodb.com/server-9.asc
```

Remove any older `mongodb-enterprise*.repo` file in `/etc/yum.repos.d/`.

### 3. Install MongoDB 9.0 Enterprise

```bash
sudo dnf install -y mongodb-enterprise
```

Verify the version:

```bash
mongod --version | head -1
```

Expected: `db version v9.0.x`.

### 4. Check that port 27017 is free

```bash
pgrep -ax mongod
```

Expected: no output. If a `mongod` is listed, stop it:

```bash
sudo pkill -x mongod
```

Run the Application Database through the packaged `mongod` systemd unit. Do not start `mongod` by hand. The unit sets the required limits (`LimitNOFILE=64000`, `LimitNPROC=64000`).

### 5. Create the Application Database directory

```bash
sudo mkdir -p /data/appdb
```

```bash
sudo chown -R mongod:mongod /data
```

### 6. Configure the Application Database

Edit `/etc/mongod.conf`:

```yaml
systemLog:
  destination: file
  path: "/data/appdb/mongodb.log"
  logAppend: true
storage:
  dbPath: "/data/appdb"
  wiredTiger:
    engineConfig:
      cacheSizeGB: 1
processManagement:
  timeZoneInfo: /usr/share/zoneinfo
  pidFilePath: /var/run/mongodb/mongod.pid
net:
  bindIp: 127.0.0.1
  port: 27017
setParameter:
  enableLocalhostAuthBypass: false
```

### 7. Start the Application Database

```bash
sudo systemctl enable --now mongod
```

Verify:

```bash
sudo systemctl status mongod --no-pager
```

```bash
sudo ss -tlnp | grep 27017
```

Expected: service `active (running)`, listening on `127.0.0.1:27017`.

### 8. Raise the process limit for `mongodb-mms`

RHEL limits user processes to 1024. Create the limits file:

```bash
printf 'mongodb-mms soft nproc 200000\nmongodb-mms hard nproc 500000\n' | sudo tee /etc/security/limits.d/99-mongodb-nproc.conf
```

### 9. Download Ops Manager 9.0

Copy the RPM link for the latest 9.0.x release from the
[Ops Manager release archive](https://www.mongodb.com/try/download/ops-manager/releases/archive)
(RHEL row, **rpm**). The file name contains a build stamp, so do not type it by hand.

Download on `opsmgr-1`. Example for 9.0.2:

```bash
curl -OL "https://downloads.mongodb.com/on-prem-mms/rpm/mongodb-mms-9.0.2.532.20261110T1952Z.x86_64.rpm"
```

Confirm the file is an RPM:

```bash
file mongodb-mms-*.x86_64.rpm
```

Expected: `RPM v3.0 bin`, hundreds of MB. If it reports XML or HTML, the URL is wrong. Copy the link again.

If you downloaded the RPM on another machine, copy it to `opsmgr-1`:

```bash
scp -i <keyfile> mongodb-mms-<version>.x86_64.rpm <username>@<opsmgr-host>:~
```

- `<keyfile>`: path to your SSH private key.
- `<version>`: version string in the RPM file name.
- `<username>`, `<opsmgr-host>`: login user and hostname of `opsmgr-1`.

### 10. Install Ops Manager

```bash
sudo rpm -ivh mongodb-mms-<version>.x86_64.rpm
```

This installs Ops Manager in `/opt/mongodb/mms/`, creates the `mongodb-mms` user, and writes `/opt/mongodb/mms/conf/conf-mms.properties`. Keep the default Application Database connection string (`localhost:27017`).

On RHEL 10 the install prints `ln: failed to create symbolic link '/etc/init.d/mongodb-mms': No such file or directory` (also for `mongodb-mms-backup-daemon`). Ignore it. RHEL 10 has no `/etc/init.d`, and Ops Manager uses its systemd unit instead.

### 11. Start Ops Manager

```bash
sudo systemctl start mongodb-mms
```

```bash
sudo tail -f /opt/mongodb/mms/logs/mms0.log
```

The first start takes about 3 to 5 minutes. For the first 2 minutes Ops Manager migrates the Application Database schema, `mms0.log` stays empty, and port 8080 does not listen. Follow progress with:

```bash
sudo journalctl -u mongodb-mms -f
```

Wait for `Starting Ops Manager server`. Then verify the console port is listening:

```bash
sudo ss -tlnp | grep 8080
```

### 12. Register the first user

1. Open `http://<opsmgr-host>:8080` in a browser.
2. Click **Sign Up**.
3. Create the first user, organization, and project. This user becomes **Global Owner**.

- `<opsmgr-host>`: FQDN or IP of `opsmgr-1`.

### 13. Complete the Configure Ops Manager wizard

Set only the required fields. Keep every other value at its default.

1. **URL to Access Ops Manager**: `http://<opsmgr-host>:8080`. Use an address the `new-*` nodes can reach, not `localhost`.
2. **From**, **Reply To**, **Admin** email addresses: enter placeholders such as `admin@example.com`. Ops Manager does not validate them.
3. **Email delivery**: keep SMTP on `localhost:25`. Ops Manager will not send mail, which is fine for this lab.
4. **User authentication**: keep **Application Database**. Keep **MFA** off.
5. **Usage information collection**: your choice.
6. **Backup defaults**: keep defaults.
7. **Proxy, Twilio**: leave blank.
8. **MongoDB Version Management**: keep **remote**.
9. Click **Continue** on each page.

You can change all of these later under **Admin → General → Ops Manager Config**.

Expected: Ops Manager opens the **License Key Manager** page, not the Deployment page. The status is **Grace period** (90 days).

![License Key Manager page in Grace period](img/license-key-manager.jpeg)

### 14. Skip the license key

Ops Manager 9.0.2 and later show license keys. Ops Manager does not restrict any operation in any license key status, so a lab does not need a key.

1. Leave the license key uninstalled.
2. Click **Back to Project** in the upper-left corner to open the **Deployment** page.

Expected: the Deployment page loads with no deployments. A yellow banner about license key requirements stays at the top. Ignore it.

![Fresh Ops Manager Deployment page](img/om-fresh.png)

To install a key later, copy the **Key Manager ID** from the License Key Manager page, generate a key in the [Key Portal](https://support.mongodb.com/keyportal), then click **Upload license key**. This requires an active MongoDB Enterprise Advanced order. See [Ops Manager license keys](https://www.mongodb.com/docs/ops-manager/current/license-keys/) and [Manage license keys](https://www.mongodb.com/docs/ops-manager/current/tutorial/manage-license-keys/).

## Verification

1. Application Database is running:

   ```bash
   sudo systemctl status mongod --no-pager
   ```

2. Ops Manager is running:

   ```bash
   sudo systemctl status mongodb-mms --no-pager
   ```

3. Open the console and sign in with the first user. Expected: the **Deployment** page loads (after you skip the license key page).

## Troubleshooting

- **`mms0.log` is empty and 8080 is closed after start.** Schema migration is still running (about 2 minutes). Check `sudo journalctl -u mongodb-mms -n 50` and `/opt/mongodb/mms/logs/mms0-startup.log`.
- **Console does not load.** Check `sudo systemctl status mongodb-mms --no-pager`. Check that 8080 is open in the firewall.
- **`Connection refused` to `127.0.0.1:27017` in `mms0.log`.** Start the Application Database, then restart Ops Manager:

  ```bash
  sudo systemctl start mongod
  ```

  ```bash
  sudo systemctl restart mongodb-mms
  ```

- **`mongod` crashes with `Too many open files` or `WT_PANIC`.** It was started by hand. Start it with systemd:

  ```bash
  sudo systemctl enable --now mongod
  ```

  Confirm `Max open files` reads `64000`:

  ```bash
  cat /proc/$(pgrep -x mongod)/limits | grep "Max open files"
  ```

- **`rpm` reports "not an rpm package".** The download is an error page. Copy the link from the release archive again.
- **Low `/tmp` warning.** Free at least 20 GiB in `/tmp`.
- **Agents cannot connect later.** Confirm the node reaches `opsmgr-1` on 8080 and `opsmgr-1` reaches the node on 27017.
