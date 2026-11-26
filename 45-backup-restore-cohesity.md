# Third-Party Backup and Restore with Cohesity DataProtect (Optional)

Connect Ops Manager to Cohesity DataProtect, back up the `new-rs0` replica set from Cohesity, then restore it.

## Overview

You will:

1. Stop native Ops Manager backup on `new-rs0`, if it is running.
2. Prepare Ops Manager for third-party backup: API key, feature flag, oplog directory, agent functions.
3. Mark `new-rs0` as **Third Party Managed**.
4. Register Ops Manager in Cohesity DataProtect, back up `new-rs0`, and restore it.

Cohesity runs the backups and restores. It calls the Ops Manager Administration API to put the cluster into a backup-ready or restore-ready state, copies the data, then returns the cluster to normal.

> [!WARNING]
> A cluster can use only one backup solution. Native Ops Manager backup and Cohesity cannot back up the same cluster, and neither can two third-party platforms. You can run native backup on one cluster and Cohesity on another cluster in the same project.

## Prerequisites

- Ops Manager 9.0 running on `opsmgr-1`. Third-party backup requires Ops Manager 8.0.8 or later.
- A **Global Owner** account.
- The `new-rs0` replica set (MongoDB 9.0 Enterprise) deployed by Automation, with the MongoDB Agent on `new-1`, `new-2`, `new-3`.
- Time sync (`chronyd`) active on `opsmgr-1` and all three nodes:

  ```bash
  timedatectl
  ```

  Expected: `System clock synchronized: yes`.

- A Cohesity DataProtect cluster you can log in to, and its documentation (login required at [Cohesity Documentation](https://docs.cohesity.com/)).
- Network: the Cohesity cluster reaches `opsmgr-1` on `8080/TCP`. Check the Cohesity documentation for any other ports to the MongoDB nodes.
- `mongosh` on every `new-rs0` node.

Placeholders:

- `<opsmgr-url>`: Ops Manager URL, for example `http://opsmgr-1.example.dev:8080`.
- Run every command on the nodes as the user that runs the MongoDB Agent. Commands on this page use `` `whoami` `` to refer to that user. This is the user you were logged in as when you installed the Agent and ran `` sudo chown `whoami` /data ``, so it owns `/data`. Before you start, confirm on each node that both commands print your login user:

  ```bash
  whoami
  ```

  ```bash
  stat -c %U /data
  ```

  If they differ, switch to the user that `stat` prints.


For reference, see [Backup and Restore with Third-Party Platforms](https://www.mongodb.com/docs/ops-manager/current/core/third-party-backup/).

## Steps

### 1. Stop native backup on `new-rs0`

Skip this step if native backup was never started.

1. In the project, click **Continuous Backup**, then the **Overview** tab.
2. On the `new-rs0` row, open the ellipsis menu and click **Stop**. Click **Stop** in the dialog.
3. Once the backup has stopped, open the ellipsis menu and click **Terminate**. Click **Terminate** in the dialog.

Expected: `new-rs0` no longer shows an active backup. Terminating deletes all native snapshots of `new-rs0`.

See [Stop, Restart, or Terminate a Backup](https://www.mongodb.com/docs/ops-manager/current/tutorial/stop-restart-terminate-backup/).

### 2. Create a Global Backup Admin API key

Cohesity uses this key to call Ops Manager.

1. Click **Admin**, then **General**, then **API Keys**.
2. Click **Create API Key**.
3. Enter a description such as `cohesity`. In **Global Permissions**, select **Global Backup Admin**. Click **Next**.
4. Copy the **Public Key** and **Private Key**. Store them securely. The private key is shown once.
5. If the key has an API access list, add the Cohesity cluster IP addresses.
6. Click **Done**.

### 3. Enable third-party backup

1. Click **Admin**, then **General**, then **Ops Manager Config**, then the **Custom** tab.
2. Add:

   | Key | Value |
   |-----|-------|
   | `mms.featureFlag.backup.thirdPartyManaged` | `enabled` |

3. Click **Save**.

`enabled` turns on third-party backup for all projects. To limit it to one project, use `controlled` instead, then in the project click **Settings**, **Beta Features**, **Backup Third Party Managed**.

### 4. Set the oplog export directory

The MongoDB Agent writes oplog files to this directory on each node.

1. On `new-1`, `new-2`, and `new-3`, create the directory, owned by the Agent user:

   ```bash
   sudo mkdir -p /data/thirdparty-oplog
   ```

   ```bash
   sudo chown `whoami` /data/thirdparty-oplog
   ```

2. In **Admin > General > Ops Manager Config > Custom**, add:

   | Key | Value |
   |-----|-------|
   | `brs.thirdparty.baseOplogFilePath` | `/data/thirdparty-oplog` |

3. Click **Save**.

### 5. Activate Monitoring and Backup on every node

1. In the project, click **Deployment**, then **Servers**.
2. For each of the three hosts, open the actions menu and click **Activate Monitoring** (if not active) and **Activate Backup**.
3. Click **Review & Deploy**, then **Confirm & Deploy**.

Expected: each host shows Monitoring and Backup as active or standby.

### 6. Mark `new-rs0` as Third Party Managed

1. In the project, click **Continuous Backup**.
2. Hover over the **Status** column on the `new-rs0` row and click **Manage**.
3. In the dialog, click **Manage**.

Expected: the status of `new-rs0` is **Third Party Managed**.

### 7. Write a test document

On the primary node:

```bash
mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("backup_test").marker.insertOne({ note: "before cohesity backup", t: new Date() })'
```

### 8. Register Ops Manager in Cohesity DataProtect

Follow the Cohesity DataProtect documentation for MongoDB Ops Manager. Provide:

- The Ops Manager URL: `<opsmgr-url>`.
- The API public key and private key from step 2.

Expected: Cohesity discovers the Ops Manager project and lists `new-rs0`.

> [!NOTE]
> This guide does not describe the Cohesity DataProtect screens. They are documented by Cohesity behind a login, and their labels depend on the Cohesity version.

### 9. Back up `new-rs0` from Cohesity

1. In Cohesity DataProtect, create a protection policy. MongoDB recommends periodic full backups plus log backups (for example every 10 minutes).
2. Create a protection group with `new-rs0` and that policy.
3. Run the protection group once.

Expected: the run completes in Cohesity.

### 10. Delete the test document

```bash
mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("backup_test").dropDatabase()'
```

### 11. Restore `new-rs0` from Cohesity

> [!CAUTION]
> Restoring in place deletes all data on `new-rs0` and replaces it with the backup.

1. In Cohesity DataProtect, start a MongoDB recovery from the backup taken in step 9.
2. Select `new-rs0` in the same Ops Manager project as the target.
3. Start the recovery.

Expected: Cohesity reports the recovery as complete, and `new-rs0` returns to goal state in Ops Manager.

## Verification

1. **Continuous Backup** shows `new-rs0` as **Third Party Managed**.
2. Cohesity lists at least one successful backup of `new-rs0`.
3. After the restore, `new-rs0` is at goal state with one PRIMARY and two SECONDARY.
4. The test document is back. On the primary:

   ```bash
   mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("backup_test").marker.find().toArray()'
   ```

   Expected: one document with `note: "before cohesity backup"`.

## Troubleshooting

- **No Manage option in Continuous Backup.** Confirm the feature flag in step 3 is saved. With `controlled`, enable **Backup Third Party Managed** in the project's **Beta Features**. Confirm native backup is terminated (step 1).
- **Cohesity cannot connect to Ops Manager.** Confirm the Cohesity cluster reaches `<opsmgr-url>`. Confirm the API key has **Global Backup Admin** and that the access list includes the Cohesity IPs.
- **Backup fails writing oplog.** Confirm `/data/thirdparty-oplog` exists on every node and is owned by the Agent user.
- **Backup or restore fails on time.** Confirm `timedatectl` reports synchronized clocks on every host.
- **Backup or restore errors inside Cohesity.** Contact Cohesity support. MongoDB Support covers only the Ops Manager side of the integration.
