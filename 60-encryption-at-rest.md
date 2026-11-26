# Encryption at Rest

Encrypt the data files of `new-rs0` with the MongoDB Enterprise encrypted storage engine, without downtime, and compare the data files before and after.

## Overview

You will:

1. Pause backup for `new-rs0`.
2. Create a key file on each node and check that the data files are readable.
3. Encrypt `new-rs0` one member at a time with a rolling initial sync, primary last.
4. Confirm the data files are encrypted, then resume backup.

MongoDB cannot encrypt existing data files. To encrypt a running replica set, you stop one member, empty its data directory, and start it with encryption. The member then copies all data from the other members (initial sync) and writes it encrypted. You repeat this for each member, primary last. The replica set stays available, so there is no downtime. The simplest option is still to enable encryption when you first deploy the replica set.

This lab uses a local key file. Production deployments should use a KMIP server. The last section lists what changes with KMIP.

> [!WARNING]
> Ops Manager native backup cannot snapshot a deployment that uses a local key file. After this guide, native backup snapshots of `new-rs0` fail. To back up an encrypted deployment with native backup, use KMIP. See [Encrypted Backup Snapshots](https://www.mongodb.com/docs/ops-manager/current/tutorial/encrypt-snapshots/).

## Prerequisites

- Ops Manager 9.0 running on `opsmgr-1`, and a **Global Owner** account.
- The `new-rs0` replica set (MongoDB 9.0 Enterprise) deployed by Automation on `new-1`, `new-2`, `new-3`, with data directory `/data`, all three members healthy.
- `mongosh` on every node.
- SSH access from your workstation to the three nodes with `scp`, to copy the key files off the nodes.
- Enough free disk on each node for a second copy of the data files. The old files are kept until you delete them.

The `mongosh` commands in this guide authenticate as a MongoDB user with the `root` role. Replace `<admin-user>` and `<admin-password>` with that user's name and password. If authentication is not enabled in the project, remove `-u <admin-user> -p '<admin-password>'` from the commands.

If TLS is enabled on `new-rs0`, add `&tls=true&tlsCAFile=<ca-file>` to every connection string, where `<ca-file>` is the CA file path on the node.

Placeholders:

- Run every command on the nodes as the user that runs the MongoDB Agent. Commands use `` `whoami` `` to refer to that user. This is the user you were logged in as when you installed the Agent and ran `` sudo chown `whoami` /data ``, so it owns `/data`. Before you start, confirm on each node that both commands print your login user:

  ```bash
  whoami
  ```

  ```bash
  stat -c %U /data
  ```

  If they differ, switch to the user that `stat` prints.
- `<new-1-fqdn>`, `<new-2-fqdn>`, `<new-3-fqdn>`: node FQDNs, or their public addresses if the FQDNs do not resolve from your workstation.
- `<keyfile>`, `<ssh-user>`: your SSH key and login user.

For reference, see [Configure Encryption: Encrypt Existing Data at Rest](https://www.mongodb.com/docs/manual/tutorial/configure-encryption/#encrypt-existing-data-at-rest) and [Encryption at Rest](https://www.mongodb.com/docs/manual/core/security-encryption-at-rest/).

## Steps

### 1. Pause backup for `new-rs0`

While backup is active, Ops Manager requires every member to have the same encryption settings, so it blocks a member-by-member change. Pause backup until this guide is done.

**If `new-rs0` uses native Ops Manager backup:**

1. Click **Continuous Backup**, then the **Overview** tab.
2. On the `new-rs0` row, open the ellipsis menu and click **Stop**. Click **Stop** in the dialog.

Expected: backup for `new-rs0` is stopped. Do not click **Terminate**. **Stop** keeps the existing snapshots. **Terminate** deletes them.

**If `new-rs0` is Third Party Managed (for example Cohesity):**

1. In the third-party platform, pause the backup jobs for `new-rs0`.
2. Click **Continuous Backup**, hover over the **Status** of `new-rs0`, and click **Unmanage**. You mark it as **Third Party Managed** again in step 9.

**If backup was never started on `new-rs0`:** skip this step.

### 2. Create the key file on each node

Run on `new-1`, `new-2`, and `new-3`. Each node gets its own key, at the same path. Keep the key outside the data directory, because you empty that directory later.

```bash
sudo install -d -m 700 -o `whoami` /etc/mongodb-enc
```

```bash
openssl rand -base64 32 > /etc/mongodb-enc/keyfile
```

```bash
chmod 600 /etc/mongodb-enc/keyfile
```

Keep a copy of each key file outside the node. Without it, the data on that node cannot be read. From your workstation:

```bash
mkdir -m 700 -p ~/om-lab-keys
```

```bash
scp -i <keyfile> <ssh-user>@<new-1-fqdn>:/etc/mongodb-enc/keyfile ~/om-lab-keys/new-1.keyfile
scp -i <keyfile> <ssh-user>@<new-2-fqdn>:/etc/mongodb-enc/keyfile ~/om-lab-keys/new-2.keyfile
scp -i <keyfile> <ssh-user>@<new-3-fqdn>:/etc/mongodb-enc/keyfile ~/om-lab-keys/new-3.keyfile
```

Then restrict the copies:

```bash
chmod 600 ~/om-lab-keys/*.keyfile
```

Use the public address of each node if its FQDN does not resolve from your workstation. In production, store keys in a KMIP server or a secrets vault instead.

### 3. Check the data files before encryption

In every `mongosh` command in this guide, replace `<admin-user>` and `<admin-password>` with a MongoDB user that has the `root` role, and its password. If you set up authentication with the users `dbadmin`, `app_user`, and `report_user`, the admin user is `dbadmin`.

1. On the primary, write a marker document and flush it to disk:

   ```bash
   mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("enc_test").t.insertOne({ s: "PLAINTEXT-MARKER-7f3a9c2e1b" }); db.adminCommand({ fsync: 1 })'
   ```

2. On each node, check the encryption status of the local member:

   ```bash
   mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?directConnection=true" --eval "printjson(db.serverStatus().encryptionAtRest)"
   ```

   Expected: `encryptionEnabled: false`.

3. On each node, search the data files for the marker:

   ```bash
   sudo grep -l "PLAINTEXT-MARKER-7f3a9c2e1b" /data/*.wt
   ```

   Expected: One or more `collection-*.wt` files. The string is stored in readable form. If you see no output on a secondary, wait one minute and run it again. If you still see no output, compression hid the string. Use the `encryptionAtRest` check instead.

### 4. Choose the order

Encrypt one member at a time: the two secondaries first, then the primary. The replica set stays available, because two of three members keep running.

Each member copies all data from the others during initial sync. Before you start, confirm the oplog covers more time than one initial sync will take. On the primary:

```bash
mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?replicaSet=new-rs0" --eval "rs.printReplicationInfo()"
```

Expected: `log length start to end` is longer than the time needed to copy the data. For a small lab data set, a few minutes is enough.

### 5. Encrypt the first secondary

Ops Manager does not let you edit the options of a process that is shut down. So you set the encryption options and shut the process down in the same deployment. The process stays down, so it never starts with encryption on its unencrypted data.

1. Click **Deployment**, then **Processes**, then use **List** view instead of **Clusters**. Note which member is **PRIMARY**. Pick one **SECONDARY**.
2. On the `new-rs0` row, click **Modify**. The **Editing new-rs0** page opens for the whole replica set.
3. Scroll to **Advanced Configuration Options** and add the two options:
   1. Click **Add Option**. Select `enableEncryption`. Click **Add**.
   2. Click **Add Option** again. Select `encryptionKeyFile`. Click **Add**.
   3. Click the grey arrow to the left of `new-rs0` to list its processes.
   4. On the row of the secondary you picked only, set the values:
      - `enableEncryption`: `true`
      - `encryptionKeyFile`: `/etc/mongodb-enc/keyfile`

   Leave the values empty on the other processes. If they get the values, the members with unencrypted data fail to start.

   Click **Save**. Do not deploy yet.
4. On **Processes**, on the row of the secondary you picked, click the ellipsis and click **Shut Down**.
5. Click **Review & Deploy**. Then click **Confirm & Deploy**.
6. On that node, confirm `mongod` stopped:

   ```bash
   pgrep -ax mongod
   ```

   Expected: no output.

7. Move the old data out of `/data`. On the same file system, `mv` renames the files, so it is fast and you keep a copy:

   ```bash
   sudo mkdir /data-pre-encryption
   ```

   ```bash
   sudo mv /data/* /data-pre-encryption/
   ```

   ```bash
   ls -A /data
   ```

   Expected: no output. `/data` is empty and still owned by the Agent user.

8. On **Processes**, on the same row, click the ellipsis and click **Start Up**. Click **Review & Deploy**, then **Confirm & Deploy**. Wait for the initial sync.

   Expected: the member is **SECONDARY** and healthy.

9. Verify on that node:

    ```bash
    mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?directConnection=true" --eval "printjson(db.serverStatus().encryptionAtRest)"
    ```

    Expected: `encryptionEnabled: true` and `encryptionKeyId: 'local'`.

    ```bash
    sudo grep -l "PLAINTEXT-MARKER-7f3a9c2e1b" /data/*.wt
    ```

    Expected: no output. The same document is now stored encrypted. If you see a file, wait one minute and run it again.

### 6. Encrypt the second secondary

Repeat step 5 on the other **SECONDARY**. In sub-step 3, the options already exist. Only set the values on this process.

### 7. Step down the primary and encrypt it

1. On the primary node, step down the primary:

   ```bash
   mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?directConnection=true" --eval "rs.stepDown()"
   ```

2. On **Processes**, confirm another member is now **PRIMARY**. The former primary is **SECONDARY**.
3. Repeat step 5 on the former primary.

### 8. Verify all members and remove the old data

1. Confirm all three members are healthy:

   ```bash
   mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?replicaSet=new-rs0" --eval "rs.status().members.map(m => ({ name: m.name, state: m.stateStr, health: m.health }))"
   ```

   Expected: one `PRIMARY` and two `SECONDARY`, all with `health: 1`.

2. Confirm the marker can be found:
   ```bash
   mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("enc_test").t.findOne({ s: "PLAINTEXT-MARKER-7f3a9c2e1b" }); '
   ```

3. On each node, run the `encryptionAtRest` and `grep` checks from step 5.10. Expected: `encryptionEnabled: true`, and no marker found.
4. On each node, delete the old unencrypted files:

   ```bash
   sudo rm -rf /data-pre-encryption
   ```

### 9. Resume backup for `new-rs0`

**Native Ops Manager backup:**

1. Click **Continuous Backup**, then the **Overview** tab.
2. On the `new-rs0` row, open the ellipsis menu and click **Restart**. Select a sync source and click **Restart**.

Expected: backup restarts. Ops Manager may run a new initial sync for the backup.

Expected with a local key file: snapshots of `new-rs0` fail after the restart. In production, use KMIP so that native backup keeps working after encryption. See the next section.

**Third Party Managed:**

1. If you clicked **Unmanage** in step 1, click **Continuous Backup**, hover over the **Status** of `new-rs0`, and click **Manage**. Click **Manage** in the dialog.
2. In the third-party platform, resume the backup jobs for `new-rs0`.

### Reference only: use KMIP in production

You do not run this in the lab. A local key file does not meet most compliance requirements, cannot be rotated, and blocks native backup snapshots. In production, keep the same procedure (pause backup, encrypt one member at a time, resume backup) and change these parts:

| Part | Local key file (this lab) | KMIP (production) |
|------|---------------------------|-------------------|
| Node preparation (step 2) | Create a key file on each node with `openssl rand`. Copy it off the node. | No key file. Install on each node a client certificate trusted by the KMIP server, and the KMIP server CA file. The KMIP server creates and stores the master key. |
| Options (step 5) | `enableEncryption`, `encryptionKeyFile` | `enableEncryption`, `kmipServerName`, `kmipPort` (default `5696`), `kmipServerCAFile`, `kmipClientCertificateFile` |
| Verification (step 5.10) | `encryptionKeyId: 'local'` | `encryptionKeyId` is the key ID from the KMIP server. The `mongod` log shows `Created KMIP key with id`. |
| Native backup (step 9) | Snapshots fail. | Snapshots work after you configure Ops Manager for KMIP (below). |
| Key rotation | Not available. | Supported. |
| Network | None. | `5696/TCP` from every node and from the Ops Manager host to the KMIP server. |

To let native backup work with KMIP-encrypted deployments:

1. Click **Admin**, then **General**, then **Ops Manager Config**, then the **Backup** tab. Set **KMIP Server Host**, **KMIP Server Port**, and **KMIP Server CA File** (a path on the Ops Manager host). Click **Save**.
2. Click **Admin**, then **Projects**. Under the project, click ellipsis, then click the **Backup Configuration**. Set **KMIP client certificate path** (a path on the Ops Manager host). Click **Save Changes**.

The Backup Daemon needs a connection to the KMIP server for queryable restores. A restore of an encrypted snapshot needs access to the same keys on the KMIP server.

See [Configure Encryption](https://www.mongodb.com/docs/manual/tutorial/configure-encryption/) and [Encrypted Backup Snapshots](https://www.mongodb.com/docs/ops-manager/current/tutorial/encrypt-snapshots/).

## Verification

1. Every `new-rs0` member reports `encryptionEnabled: true`.
2. The marker string is not found in `/data/*.wt` on any node.
3. `new-rs0` is at goal state with one PRIMARY and two SECONDARY.

Clean up the marker data:

```bash
mongosh --quiet -u <admin-user> -p '<admin-password>' "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("enc_test").dropDatabase()'
```

## Troubleshooting

- **`Backup requires all hosts to have the same encryption settings`.** Backup is still active on `new-rs0`. Pause it (step 1).
- **Encrypted member fails to start.** Read `/data/mongodb.log` on the node. Common causes: `/data` is not empty, or the key file is not mode `600`, not owned by the Agent user, or not 32 bytes base64. If the log shows it started with encryption on old data, shut it down, empty `/data`, and start it up again.
- **Initial sync takes long or restarts.** It copies all data from another member. Watch progress on **Processes**, or run `rs.status()` on the node. If the oplog window is shorter than the sync, the sync fails. Increase the oplog size and try again.
- **Shut Down is not available on the primary.** Step the primary down first (step 7).
