# Native Backup and Restore

Back up the `new-rs0` replica set with Ops Manager's own backup, then restore a snapshot over it.

## Overview

You will:

1. Prepare storage on `opsmgr-1`: a head directory for backup-related working data, a file system snapshot store to store database snapshots, and an oplog store to enable point-in-time recovery.
2. Enable the Backup Daemon and register the stores.
3. Activate the Backup function and start backup for `new-rs0`.
4. Write a test document, take an on-demand snapshot, delete the document, restore the snapshot, and confirm the document is back.

Ops Manager takes, stores, and restores the snapshots. No external platform is involved.

Native backup uses two stores:

- **Snapshot store**: full snapshots. This guide uses a **file system store** on `opsmgr-1`. The other options are a blockstore (a dedicated MongoDB deployment) and S3-compatible storage.
- **Oplog store**: oplog slices for point-in-time restore. Ops Manager requires at least one oplog store. This guide uses a dedicated `mongod` on `opsmgr-1` for the oplog store.

> [!WARNING]
> A cluster can use only one backup solution. If `new-rs0` is managed by a third-party backup platform (for example Cohesity), stop that first. Native backup and third-party backup cannot run on the same cluster.

## Prerequisites

- Ops Manager 9.0 running on `opsmgr-1`, with its Application Database on `localhost:27017`.
- MongoDB 9.0 Enterprise installed on `opsmgr-1` (the `mongod` binary, from the Ops Manager install).
- A **Global Owner** account. The **Admin** area requires it.
- The `new-rs0` replica set (MongoDB 9.0 Enterprise) deployed by Automation, with Monitoring active on its hosts.
- `mongosh` on every `new-rs0` node.
- At least 20 GB free on `/data` on `opsmgr-1`.

For reference, see [Enable Backup](https://www.mongodb.com/docs/ops-manager/current/tutorial/enable-backup/), [Take On-Demand Snapshots](https://www.mongodb.com/docs/ops-manager/current/tutorial/take-on-demand-snapshots/), [Backup overview](https://www.mongodb.com/docs/ops-manager/current/core/backup-overview/), [Manage File System Snapshot Storage](https://www.mongodb.com/docs/ops-manager/current/tutorial/manage-filestore-storage/), [Manage Oplog Storage](https://www.mongodb.com/docs/ops-manager/current/tutorial/manage-oplog-storage/), and [Restore a Replica Set from a Snapshot](https://www.mongodb.com/docs/ops-manager/current/tutorial/restore-replica-set/).

## Steps

### 1. Create the backup directories on `opsmgr-1`

Ops Manager and the Backup Daemon run as `mongodb-mms`. Create the head directory and the snapshot store directory, owned by that user:

```bash
sudo mkdir -p /data/backup/head /data/backup/fs-store
```

```bash
sudo chown -R mongodb-mms:mongodb-mms /data/backup/head /data/backup/fs-store
```

### 2. Start a dedicated `mongod` for the oplog store

Do not use the Application Database on port `27017` for the oplog store. Run a second `mongod` on port `27018` as its own systemd service.

1. Create the data directory:

   ```bash
   sudo mkdir -p /data/oplog-store
   ```

   ```bash
   sudo chown -R mongod:mongod /data/oplog-store
   ```

2. Create `/etc/mongod-oplog.conf`:

   ```yaml
   systemLog:
     destination: file
     path: "/data/oplog-store/mongod.log"
     logAppend: true
   storage:
     dbPath: "/data/oplog-store"
     wiredTiger:
       engineConfig:
         cacheSizeGB: 1
   processManagement:
     timeZoneInfo: /usr/share/zoneinfo
   net:
     bindIp: 127.0.0.1
     port: 27018
   ```

3. Create `/etc/systemd/system/mongod-oplog.service`. The limits match the packaged `mongod` unit:

   ```ini
   [Unit]
   Description=MongoDB oplog store for Ops Manager backup
   After=network-online.target
   Wants=network-online.target

   [Service]
   User=mongod
   Group=mongod
   Environment="MONGODB_CONFIG_OVERRIDE_NOFORK=1"
   ExecStart=/usr/bin/mongod -f /etc/mongod-oplog.conf
   LimitFSIZE=infinity
   LimitCPU=infinity
   LimitAS=infinity
   LimitNOFILE=64000
   LimitNPROC=64000
   LimitMEMLOCK=infinity
   TasksMax=infinity
   TasksAccounting=false

   [Install]
   WantedBy=multi-user.target
   ```

4. Start it:

   ```bash
   sudo systemctl daemon-reload
   ```

   ```bash
   sudo systemctl enable --now mongod-oplog
   ```

5. Verify:

   ```bash
   mongosh --quiet "mongodb://localhost:27018/?directConnection=true" --eval "db.runCommand({ ping: 1 })"
   ```

   Expected: `{ ok: 1 }`.

### 3. Enable the Backup Daemon

1. Go back to Ops Manager in your browser. Click **Admin** at the top right, then the **Backup** tab.
2. On **Backup Initial Configuration**, in **HEAD directory**, enter:

   ```text
   /data/backup/head
   ```

   Enter the path only. No hostname prefix, no trailing slash.
3. Click **Update**.
4. Click **Enable Daemon**.

Changes can take up to 5 minutes to apply.

### 4. Create the file system snapshot store

1. In the wizard, click **Configure a File System Store**.
2. Click **Advanced setup** and set:
   - **File System Store Name**: `fs-store`
   - **Path**: `/data/backup/fs-store`
   - **MMapV1 Compression Setting**: **None**
   - **WiredTiger Compression Setting**: **None**
   - **New Assignment Enabled**: selected
3. Save.

Ops Manager does not compress file system snapshots for FCV 6.0 or later, so the compression settings do not affect `new-rs0`. Setting both to **None** keeps queryable backup possible.

### 5. Create the oplog store

1. In **Admin > Backup**, open **Oplog Storage**.
2. Click **Add New Oplog Store** and set:
   - **Name**: `oplog-store`
   - **Datastore Type**: **Standalone**
   - **MongoDB Hostname**: `localhost`
   - **MongoDB Port**: `27018`
   - **Username**, **Password**: empty
   - **Assignment Enabled**: selected
3. Save.

### 6. Activate the Backup function

Activate Backup on all three hosts. One host runs the Backup function, and the others stay on standby. If the active host goes down, a standby host takes over and backups continue. The Backup function follows the primary across elections, so it does not matter which host is active.

1. Click **Back to project**. In the project, click **Deployment**, then **Servers**.
2. On each of the three `new-rs0` hosts, open the actions menu and click **Activate Backup**.
3. Click **Review & Deploy**, then **Confirm & Deploy**.

Expected after 1 to 2 minutes: one host shows **Backup - active**, and the other two show **Backup - standby**.

### 7. Start backup for `new-rs0`

1. In the project, click **Continuous Backup**.
2. On the `new-rs0` row, click **Start** in the **Status** column.

Expected: Ops Manager runs an initial sync, then **Status** shows **Active**. **Active** means backup is running. It does not mean a snapshot exists yet.

#### Reference only: edit the snapshot schedule

You do not need this step for this guide. It shows where to change how often Ops Manager takes snapshots and how long it keeps them.

1. Click **Continuous Backup**.
2. On the `new-rs0` row, open the ellipsis menu and click **Edit Snapshot Schedule**.
3. Review the settings:

   | Setting | What it controls |
   |---------|------------------|
   | **Take snapshots every ... hours and save for ... days** | How often Ops Manager takes a base snapshot, and how many days it keeps base snapshots. |
   | **Store daily snapshots for** | Days to keep daily snapshots. |
   | **Store weekly snapshots for** | Weeks to keep weekly snapshots. |
   | **Store monthly snapshots for** | Months to keep monthly snapshots. Ops Manager takes them every 28 days. |
   | **Day of Week for Full Snapshot** | Day Ops Manager attempts a full snapshot. Default: Sunday. |
   | **Allow point-in-time restores going back** | Days of oplog Ops Manager keeps for point-in-time restore. |
   | **Reference Time of Day (UTC)** | Time of day the snapshot schedule starts from. |

4. Click **Cancel** to leave the schedule unchanged.

See [Edit Backup Settings](https://www.mongodb.com/docs/ops-manager/current/tutorial/edit-backup/).

### 8. Write a test document

On the primary node:

```bash
mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("backup_test").marker.insertOne({ note: "before snapshot", t: new Date() })'
```

### 9. Take a snapshot outside the schedule

1. Wait 5 to 10 minutes until **Last Snapshot** on the `new-rs0` row shows a timestamp. This is the first snapshot, which Ops Manager takes automatically after you start backup.
2. On the `new-rs0` row, open the ellipsis menu and click **Take Snapshot Now**.
3. Keep the default retention. Click **Take Snapshot**.
4. Wait until **Last Snapshot** shows a new timestamp. This would take around 3 minutes.

Expected: a second snapshot, taken after step 8. It contains the test document.

### 10. Delete the test document

```bash
mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("backup_test").dropDatabase()'
```

### 11. Restore the snapshot

> [!CAUTION]
> The restore deletes all data on `new-rs0` and replaces it with the snapshot.

1. Click **Continuous Backup**, then the **Overview** tab.
2. On the row `new-rs0`, click **Restore or Download** under Status.
3. Click the latest snapshot you took in step 9. Click **Next**.
4. Click **Choose Cluster to Restore to**. Select your project and `new-rs0`.
5. Click **Restore**, then **Confirm & Deploy**.

Expected: `new-rs0` restarts and returns to goal state. Track progress on the **Restore History** tab.

**Point In Time** and **Oplog Timestamp** may be unavailable in a new lab with little oplog history. Use **Snapshot**.

## Verification

1. **Admin > Backup > Snapshot Storage** lists `fs-store`. Files exist on `opsmgr-1`:

   ```bash
   sudo ls /data/backup/fs-store
   ```

2. **Continuous Backup** shows `new-rs0` as **Active**, with a **Last Snapshot** timestamp.
3. After the restore, `new-rs0` is at goal state with one PRIMARY and two SECONDARY.
4. The test document is back. On the primary:

   ```bash
   mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("backup_test").marker.find().toArray()'
   ```

   Expected: one document with `note: "before snapshot"`.

## Troubleshooting

- **"Unable to collect stats from the configured directory".** Enter a plain path (`/data/backup/head`). Confirm the directory exists and is owned by `mongodb-mms` (`ls -ld /data/backup/head`). Click **Update** again and wait up to 5 minutes.
- **Oplog store connection refused.** Check `sudo systemctl status mongod-oplog --no-pager` and the `ping` in step 2.
- **Start is greyed out.** Activate the Backup function on the hosts (step 6). Confirm an oplog store exists.
- **Take Snapshot Now is unavailable.** A snapshot is in progress. Wait for **Last Snapshot** to update.
- **No snapshots.** Confirm the daemon is enabled, the oplog store exists, and `fs-store` has **New Assignment Enabled**.
- **Errors writing snapshots.** Confirm `/data/backup/fs-store` is owned by `mongodb-mms` and has free space.
- **Point-in-time option unavailable.** Not enough oplog history. Restore a snapshot instead.
- **Restore target not listed.** The target must be managed by Automation and healthy.
