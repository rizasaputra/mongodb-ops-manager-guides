# Encryption in Transit

Encrypt network traffic with TLS: between clients and MongoDB, between replica set members, and between the MongoDB Agents, your browser, and Ops Manager.

## Overview

You will:

1. Create a lab certificate authority (CA) and a certificate for each host.
2. Require TLS on `new-rs0`.
3. Serve the Ops Manager console over HTTPS and point the MongoDB Agents at it.

The lab CA is self-signed. Browsers and clients do not trust it unless you give them the CA file. In production, use certificates from your organization's CA.

## Prerequisites

- Ops Manager 9.0 running on `opsmgr-1`, and a **Global Owner** account.
- The `new-rs0` replica set (MongoDB 9.0 Enterprise) deployed by Automation on `new-1`, `new-2`, `new-3`, with the MongoDB Agent on each node.
- `mongosh` on every node.
- The FQDN of every node, as Ops Manager shows it on **Deployment > Servers**. Run `hostname -f` on each node to confirm.
- SSH access from your workstation to all four hosts with `scp`.
- Network, in addition to the ports already open: `8443/TCP` from the nodes and from your browser to `opsmgr-1` (Part 2).

The `mongosh` commands in this guide authenticate as a MongoDB user with the `root` role. Replace `<admin-user>` and `<admin-password>` with that user's name and password. If authentication is not enabled in the project, remove `-u <admin-user> -p '<admin-password>'` from the commands.

Placeholders:

- Run every command on the nodes as the user that runs the MongoDB Agent. Commands use `` `whoami` `` to refer to that user. This is the user you were logged in as when you installed the Agent and ran `` sudo chown `whoami` /data ``, so it owns `/data`. Before you start, confirm on each node that both commands print your login user:

  ```bash
  whoami
  ```

  ```bash
  stat -c %U /data
  ```

  If they differ, switch to the user that `stat` prints.
- `<agent-dir>`: the directory where you extracted the Agent. It contains `local.config`.
- `<new-1-fqdn>`, `<new-2-fqdn>`, `<new-3-fqdn>`: node FQDNs, exactly as Ops Manager shows them on **Deployment > Servers**.
- `<opsmgr-fqdn>`: the host name the Agents use to reach Ops Manager. Choose one name and use it everywhere: in the Ops Manager certificate (step 1), in URL to Access Ops Manager (step 7), and in `mmsBaseUrl` on every node (step 8). The nodes must be able to resolve it. For example, the output of `hostname -f` on `opsmgr-1`, or a DNS name that resolves to it from the nodes.
- `<keyfile>`, `<ssh-user>`: your SSH key and login user.

For reference, see [Enable TLS for a Deployment](https://www.mongodb.com/docs/ops-manager/current/tutorial/enable-ssl-for-a-deployment/) and [Configure TLS for the Ops Manager Application](https://www.mongodb.com/docs/ops-manager/current/tutorial/configure-ssl-connection-to-web-interface/).

## Part 1: TLS for MongoDB

### 1. Create a lab CA and certificates on `opsmgr-1`

Each certificate must include the host FQDN that Ops Manager uses as a Subject Alternative Name (SAN). The keys use PKCS #1 format, which the MongoDB Agent requires.

1. Create the CA:

   ```bash
   mkdir -p ~/lab-ca && cd ~/lab-ca
   ```

   ```bash
   openssl genrsa -traditional -out ca.key 4096
   ```

   ```bash
   openssl req -x509 -new -key ca.key -sha256 -days 365 -subj "/CN=lab-ca" -out ca.pem
   ```

2. Define a function that issues one certificate:

   ```bash
   make_cert() {
     openssl genrsa -traditional -out "$1.key" 2048
     openssl req -new -key "$1.key" -subj "/CN=$1" -out "$1.csr"
     printf "subjectAltName=DNS:%s,DNS:localhost,IP:127.0.0.1\nextendedKeyUsage=serverAuth,clientAuth\n" "$1" > "$1.ext"
     openssl x509 -req -in "$1.csr" -CA ca.pem -CAkey ca.key -CAcreateserial -days 365 -sha256 -extfile "$1.ext" -out "$1.crt"
     cat "$1.crt" "$1.key" > "$1.pem"
   }
   ```

3. Issue certificates for the four hosts:

   ```bash
   for h in <new-1-fqdn> <new-2-fqdn> <new-3-fqdn> <opsmgr-fqdn>; do make_cert "$h"; done
   ```

4. Check one certificate:

   ```bash
   openssl x509 -in <new-1-fqdn>.crt -noout -ext subjectAltName
   ```

   Expected: `DNS:<new-1-fqdn>, DNS:localhost, IP Address:127.0.0.1`.

Keep `ca.key` on `opsmgr-1` only.

### 2. Copy the certificates to each node

From your workstation, for each node, copy the CA file and that node's certificate. Example for `new-1`:

```bash
scp -3 -i <keyfile> <ssh-user>@<opsmgr-fqdn>:lab-ca/ca.pem <ssh-user>@<new-1-fqdn>:
```

```bash
scp -3 -i <keyfile> <ssh-user>@<opsmgr-fqdn>:lab-ca/<new-1-fqdn>.pem <ssh-user>@<new-1-fqdn>:
```

Use the public address of each host if its FQDN is not resolvable from your workstation. `-3` copies through your workstation.

Then, on each node, install the files at the same paths:

```bash
sudo mkdir -p /etc/mongodb-tls
```

```bash
sudo install -m 644 -o `whoami` ~/ca.pem /etc/mongodb-tls/ca.pem
```

```bash
sudo install -m 600 -o `whoami` ~/$(hostname -f).pem /etc/mongodb-tls/server.pem
```

```bash
rm ~/ca.pem ~/$(hostname -f).pem
```

Repeat for `new-2` and `new-3`.

### 3. Set TLS options on `new-rs0`

1. Click **Deployment**. On the `new-rs0` row, click **Modify**.
2. In **Advanced Configuration Options**, add:
   - `tlsMode`: `requireTLS`
   - `tlsCertificateKeyFile`: `/etc/mongodb-tls/server.pem`
3. Click **Save**.

Do not click **Review & Deploy** yet.

### 4. Enable TLS for the project

1. Click **Deployment**, then **Security**, then **Settings**. Click **Edit**, or **Get Started** if no settings exist.
2. Keep the authentication mechanisms as they are. Click **Next**.
3. Set **MongoDB Deployment Transport Layer Security (TLS)** to **ON**.
4. In **TLS CA File Path**, enter `/etc/mongodb-tls/ca.pem` in the Linux box. Use the CA file, not `server.pem`. `server.pem` holds the node's own certificate and key, so it cannot verify the other members.
5. Set **Client Certificate Mode** to **Optional**. Click **Validate**.

![TLS Validate Success](img/tls-validate-success.png)

6. Click **Save Settings**.
7. Click **Review & Deploy**, then **Confirm & Deploy**.

Expected: `new-rs0` restarts and returns to goal state.

### 5. Verify TLS on MongoDB

On any node:

1. A connection without TLS is rejected:

   ```bash
   mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?replicaSet=new-rs0" --eval "db.runCommand({ ping: 1 })"
   ```

   Expected: the connection fails or times out.

2. A TLS connection succeeds:

   ```bash
   mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?replicaSet=new-rs0&tls=true&tlsCAFile=/etc/mongodb-tls/ca.pem" --eval "db.adminCommand({ getCmdLineOpts: 1 }).parsed.net.tls"
   ```

   Expected: `mode: 'requireTLS'` and the certificate path.

From now on, add `&tls=true&tlsCAFile=/etc/mongodb-tls/ca.pem` to every connection string.

## Part 2: TLS for Ops Manager and the Agents

> [!WARNING]
> This part changes the Ops Manager URL. If the Agents cannot reach the new URL, they stop reporting and Automation pauses. Change one node first and confirm it reports in before you change the others.

### 6. Install the Ops Manager certificate on `opsmgr-1`

```bash
sudo mkdir -p /etc/mongodb-tls
```

```bash
sudo install -m 600 -o mongodb-mms -g mongodb-mms ~/lab-ca/<opsmgr-fqdn>.pem /etc/mongodb-tls/opsmgr.pem
```

### 7. Enable HTTPS in Ops Manager

1. Click **Admin**, then **General**, then **Ops Manager Config**, then **Web Server & Email**.
2. Set:
   - **URL to Access Ops Manager**: `https://<opsmgr-fqdn>:8443`
   - **HTTPS PEM Key File**: `/etc/mongodb-tls/opsmgr.pem`
   - **Client Certificate Mode**: **None**

   Use the same `<opsmgr-fqdn>` as in the Ops Manager certificate (step 1), and port `8443`. The Monitoring and Backup functions of every Agent connect to this URL. If the host name is not in the certificate, or the port is still `8080`, the Agents stop sending monitoring data.
3. Click **Save**.
4. On `opsmgr-1`, restart Ops Manager:

   ```bash
   sudo systemctl restart mongodb-mms
   ```

5. Wait until port 8443 listens:

   ```bash
   sudo ss -tlnp | grep 8443
   ```

6. Open `https://<opsmgr-host>:8443` in your browser. Accept the certificate warning. Your browser does not trust the lab CA.

### 8. Point each Agent at HTTPS

On one node first:

1. Build a CA file with the lab CA and the system CAs. The Agent still downloads MongoDB binaries from the Internet and needs the public CAs for that:

   ```bash
   cat /etc/mongodb-tls/ca.pem /etc/pki/tls/certs/ca-bundle.crt | sudo tee /etc/mongodb-tls/agent-ca.pem > /dev/null
   ```

2. Find the Agent directory. It is the directory you extracted the Agent archive into and started the Agent from. It contains `local.config`. Print it from the running Agent:

   ```bash
   sudo readlink /proc/$(pgrep -f mongodb-mms-automation-agent | head -1)/cwd
   ```

   Use this path as `<agent-dir>` in the next sub-steps.

3. In `<agent-dir>/local.config`, set or add the lines below. Replace `<opsmgr-fqdn>` with the FQDN of `opsmgr-1`, the same name you used in its certificate. The name must match the certificate, or the Agent rejects the connection.

   ```text
   mmsBaseUrl=https://<opsmgr-fqdn>:8443
   httpsCAFile=/etc/mongodb-tls/agent-ca.pem
   tlsRequireValidMMSServerCertificates=true
   ```

4. Restart the Agent. Stopping the Agent does not stop `mongod`. Replace `<agent-dir>` with the path from sub-step 2.

   ```bash
   pkill -f mongodb-mms-automation-agent
   ```

   ```bash
   cd <agent-dir> 
   ```

   ```bash
   nohup /bin/bash -c "./mongodb-mms-automation-agent --config=local.config 2>&1 | ./fatallogger -logfile /var/log/mongodb-mms-automation/automation-agent-fatal.log" 2>&1 > /dev/null &
   ```

5. In the console, open **Deployment > Agents > All Agents**. Expected: the node shows a recent **Last Conf Call**.

Repeat sub-steps 1 to 5 on the other two nodes. Do not skip sub-step 1: every node needs its own `/etc/mongodb-tls/agent-ca.pem`.

![Agent TLS Setup Success](img/agent-tls.png)

## Verification

1. Non-TLS connections to `new-rs0` fail. TLS connections with the lab CA succeed.
2. The console loads at `https://<opsmgr-host>:8443`.
3. All three Agents report in, and `new-rs0` is at goal state.

## Troubleshooting

- **Agent log shows `x509: certificate signed by unknown authority` for a `mongod`.** Check **Deployment > Security > Settings**. **TLS CA File Path** must be `/etc/mongodb-tls/ca.pem`, not `server.pem`. Fix it, then **Review & Deploy**.
- **Deployment stuck at `WaitCanUpdate` after you change a TLS setting.** When you change the CA file or a certificate on a running replica set, Ops Manager restarts the members one at a time. A member that still runs with the old setting may fail to verify the members that already restarted. It loses contact with them, and Automation waits for it indefinitely. Find it: on each node, run `rs.status()` and look for `SSL peer certificate validation failed` in `lastHeartbeatMessage`. If the other two members have a PRIMARY, shut down the stuck member cleanly. The Agent restarts it with the new setting:

  ```bash
  mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?directConnection=true&tls=true&tlsCAFile=/etc/mongodb-tls/ca.pem" --eval "db.adminCommand({ shutdown: 1 })"
  ```

  `mongosh` reports a lost connection. That is expected.
- **Validate fails on the TLS CA File Path.** The file is missing or unreadable on a node. Check `ls -l /etc/mongodb-tls/ca.pem` on every node.
- **Deployment stuck after enabling TLS.** Check that every node has `/etc/mongodb-tls/server.pem`, that its SAN contains the FQDN Ops Manager uses for that node, and that the key is PKCS #1 (`BEGIN RSA PRIVATE KEY`).
- **`mongosh` reports a hostname mismatch.** Connect by the FQDN or `localhost`. Both are in the SAN.
- **Monitoring shows no data after Part 2, but Automation is green.** On the node with **Monitoring - active**, read `/var/log/mongodb-mms-automation/monitoring-agent.log`. `connection refused` on port `8080`, or a certificate name error, means **URL to Access Ops Manager** is wrong. Set it to `https://<opsmgr-fqdn>:8443`, with the same host name as in the Ops Manager certificate.
- **Agent stops reporting after Part 2.** On the node, read `/var/log/mongodb-mms-automation/automation-agent.log`. Check that `/etc/mongodb-tls/agent-ca.pem` exists on that node and contains the lab CA, that `<opsmgr-fqdn>` resolves, and that 8443 is reachable. To roll back, set `mmsBaseUrl` back to the previous HTTP URL and restart the Agent.
