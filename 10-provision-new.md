# Provision a MongoDB 9 Replica Set with Automation

Use Ops Manager automation to deploy a three-member MongoDB 9.0 Enterprise replica set (`new-rs0`) onto three empty nodes.

## Overview

You will:

1. Prepare the three empty nodes.
2. Create a project in Ops Manager.
3. Install the MongoDB Agent on each node.
4. Deploy the replica set from the console.

You install only the MongoDB Agent. Ops Manager pushes the MongoDB 9.0 Enterprise binaries and the replica set configuration to the nodes.

This guide assumes Ops Manager 9.0 is already installed and running on `opsmgr-1`.

## Prerequisites

- Ops Manager 9.0 running on `opsmgr-1`, and a Global Owner account.
- Three empty nodes `new-1`, `new-2`, `new-3`, each with:
  - RHEL 10 (64-bit, x86_64). For other OSes, see [MongoDB Agent operating systems](https://www.mongodb.com/docs/ops-manager/current/core/requirements/#operating-systems-compatible-with-the-mongodb-agent).
  - 4 GB RAM or more and 10 GB free disk plus space for data.
  - No MongoDB installed.
  - `root` or `sudo` access.
- Network:
  - Each node reaches `opsmgr-1` on `8080/TCP`.
  - `opsmgr-1` reaches each node on `27017/TCP`.
  - Nodes reach each other on `27017/TCP`, both ways.
- Each node reports a unique FQDN that every other host can resolve (DNS or `/etc/hosts`):

  ```bash
  hostname -f
  ```

  Example: `new-1.example.dev`. Add all four hosts (`opsmgr-1` and `new-1` to `new-3`) to `/etc/hosts` on every host if you have no DNS.

For the full requirements, see [Deployment Prerequisites](https://www.mongodb.com/docs/ops-manager/current/tutorial/provisioning-prep/) and [MongoDB Agent Prerequisites](https://www.mongodb.com/docs/ops-manager/current/tutorial/install-mongodb-agent-prereq/).

## Air-gapped nodes

The steps below assume the nodes can download MongoDB binaries from the Internet (Remote Mode). If the nodes have no Internet, configure Hybrid Mode or Local Mode first. Follow the official docs:

- [Configure Deployment to Have Limited Internet Access](https://www.mongodb.com/docs/ops-manager/current/tutorial/configure-local-mode/)
- [Update Version Manifest Manually](https://www.mongodb.com/docs/ops-manager/current/tutorial/update-version-manifest/)

Air-gapped nodes also need the Agent package and the Enterprise dependencies (step 2) installed from local copies.

## Steps

Run steps 1 and 2 on each node (`new-1`, `new-2`, `new-3`). Step 3 and step 4 are in the console. Step 5 runs on each node. Step 6 is in the console.

### 1. Enable time sync

```bash
sudo dnf install -y chrony
```

```bash
sudo systemctl enable --now chronyd
```

```bash
timedatectl
```

Expected: `System clock synchronized: yes`.

### 2. Install the MongoDB Enterprise dependencies

Ops Manager cannot install MongoDB Enterprise unless these packages are already on the node. The official [Deployment Prerequisites](https://www.mongodb.com/docs/ops-manager/current/tutorial/provisioning-prep/) page lists this command for RHEL 8 and 9. It also works on RHEL 10:

```bash
sudo dnf install -y cyrus-sasl cyrus-sasl-gssapi cyrus-sasl-plain krb5-libs libcurl lm_sensors-libs net-snmp net-snmp-agent-libs openldap openssl xz-libs
```

Expected: all packages install without errors. For other OSes, use the command on that page.

### 3. Create the project

1. In the Ops Manager console, open the **Organizations** menu and select your organization.
2. Click **New Project**. Name it `Project A - New`. Click **Next**.
3. On **Select A Default Server Type**, keep the default. Click **Continue**.
4. On **Add Members and Set Permissions**, skip. Click **Create Project**.

### 4. Open the Agent install instructions

1. With the project selected, click **Deployment**, then **Agents**.
2. Click **Downloads & Settings**.
3. Under **Select Your Server's Operating System**, choose the entry for RHEL 10 on x86_64.
4. In **Agent API Keys**, click **Generate Key**. Enter a description such as `Project A agent`. Click **Generate**.
5. Copy the key now. Ops Manager shows it only once.

The pop-up shows the install commands for your Ops Manager. They already contain your Project ID, Ops Manager URL, and API key. Keep it open.

### 5. Install the Agent on each node

On `new-1`, `new-2`, and `new-3`, log in as the user that will run the Agent (for example `ec2-user`) and run the commands from the pop-up in order. Copy them exactly. Do not retype URLs or keys.

The commands:

- Download and extract the MongoDB Agent archive.
- Write the Project ID, API key, and Ops Manager URL into `local.config` in the Agent directory.
- Create the data directories and give the current user ownership. For example:

  ```bash
  sudo mkdir -p /data
  ```

  ```bash
  sudo chown `whoami` /data
  ```

- Start the Agent with `nohup`, so it keeps running after you close the SSH session.

The Agent runs as the current user, and so does every `mongod` it deploys. A non-root login user such as `ec2-user` is fine for this lab. Use the same user on all three nodes.

Verify the Agent is running on each node:

```bash
pgrep -af mongodb-mms-automation-agent
```

Expected: one process with a PID. Within 1 to 2 minutes, all three nodes appear under **Deployment > Agents > All Agents**, each with a green **Last Conf Call**.

![Three agents listed under Deployment > Agents > All Agents](img/agent-installed.png)

The Agent started with `nohup` does not restart after a reboot. After a reboot, run the start command from the pop-up again.

### 6. Deploy the replica set

1. Click **Deployment**.
2. Click the **Add** arrow at the top right. Select **New Replica Set**.
3. In **Replica Set Configuration**, set:
   - **Replica Set Id**: `new-rs0`. You cannot change it later.
   - **Version**: the latest MongoDB 9.0 Enterprise build.
   - **Data Directory**: `/data`.
   - **Log File**: `/data/mongodb.log`.
4. In **Member Configuration**, set three members. Select a different **Hostname** for each: `new-1`, `new-2`, `new-3`. Keep **Port** `27017` and **Member** `Default`.
5. Keep the replication and write concern defaults.

   > [!WARNING]
   > If you plan to use encryption at rest, enable it now. MongoDB cannot encrypt existing data. Enabling it later means pausing backup and re-syncing every member one at a time, which takes hours on large data sets.
   >
   > To enable it now:
   >
   > 1. On each node, create a key file before you deploy:
   >
   >    ```bash
   >    sudo install -d -m 700 -o `whoami` /etc/mongodb-enc
   >    ```
   >
   >    ```bash
   >    openssl rand -base64 32 > /etc/mongodb-enc/keyfile && chmod 600 /etc/mongodb-enc/keyfile
   >    ```
   >
   > 2. In **Advanced Configuration Options**, click **Add Option** and add `enableEncryption` set to `true`. Add `encryptionKeyFile` set to `/etc/mongodb-enc/keyfile`.
   >
   > Keep a copy of each key file outside the node. Ops Manager native backup cannot snapshot a deployment that uses a local key file. Use KMIP for encrypted deployments that need native backup. See [Configure Encryption](https://www.mongodb.com/docs/manual/tutorial/configure-encryption/).

6. Click **Create Replica Set**.
7. Click **Review & Deploy** on top of the page, then **Confirm & Deploy**.

Nothing runs on the nodes until you click **Confirm & Deploy**. The first deployment takes 3 to 10 minutes while Ops Manager downloads the binaries.

## Verification

1. Open **Deployment > Processes**. Expected: three `mongod` processes under `new-rs0`, each showing the MongoDB 9.0 version. 

![new-rs0 deployed with three mongod processes](img/deployment-new.png)

> [!NOTE]
> The status circles stay grey and **Ping** stays empty at this point. That is expected. Green status, Ping, and metrics come from the Agent's Monitoring function, which you have not activated yet. Roles (**PRIMARY**, **SECONDARY**) and green status appear once Monitoring is active. The deployment itself is complete.

2. Install `mongosh` on all three nodes (`new-1`, `new-2`, `new-3`). The primary can move to any node, and later guides run `mongosh` on whichever node is primary. On each node, create the repository file:

   ```bash
   sudo tee /etc/yum.repos.d/mongodb-enterprise-9.0.repo >/dev/null <<'EOF'
   [mongodb-enterprise-9.0]
   name=MongoDB Enterprise Repository
   baseurl=https://repo.mongodb.com/yum/redhat/$releasever/mongodb-enterprise/9.0/$basearch/
   gpgcheck=1
   enabled=1
   gpgkey=https://pgp.mongodb.com/server-9.asc
   EOF
   ```

   Then install `mongosh`:

   ```bash
   sudo dnf install -y mongodb-mongosh
   ```

3. On any node, check the members:

   ```bash
   mongosh --host localhost:27017 --eval "rs.status().members.map(m => ({name: m.name, state: m.stateStr, health: m.health}))"
   ```

   Expected: three members with `health: 1`, one `PRIMARY`, two `SECONDARY`.

## Troubleshooting

- **Node missing from the Deployment page.** Check the Agent is running. Check `mmsBaseUrl`, `mmsGroupId`, and `mmsApiKey` in `local.config` in the Agent directory. Read the Agent logs in `/var/log/mongodb-mms-automation/`. Check the node reaches `opsmgr-1` on 8080.
- **Hostname not listed when adding a member.** The menu lists only hosts whose Agent reported in to this project.
- **Deployment stalls before goal state.** Check the nodes reach each other on 27017 and that FQDNs resolve on every host. Check the Enterprise dependencies from step 2 are installed on every node.
- **Permission error starting `mongod`.** The user that runs the Agent must own the data and log directories.
- **`getaddrinfo ENOTFOUND` when connecting with `?replicaSet=`.** The client cannot resolve the member hostnames from `rs.conf()`. Connect from a host that resolves them, or connect to one node directly:

  ```bash
  mongosh "mongodb://<node-host>:27017/?directConnection=true"
  ```

  - `<node-host>`: hostname or IP of a node.
