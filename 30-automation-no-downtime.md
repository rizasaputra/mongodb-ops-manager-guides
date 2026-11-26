# Change a Parameter with No Downtime

Use Ops Manager automation to change `slowOpThresholdMs` on the `new-rs0` replica set, and confirm writes keep succeeding during the change.

## Overview

You will:

1. Start a write loop that runs during the change.
2. Change `slowOpThresholdMs` from the default `100` to `200` in the console.
3. Watch Ops Manager apply the change as a rolling restart.
4. Confirm the new value and that no write failed.

Ops Manager restarts one member at a time and keeps a primary available. The primary steps down once, and the replica set elects a new one. Retryable writes (on by default) retry the in-flight write on the new primary, so the write loop keeps succeeding.

`slowOpThresholdMs` is the time in milliseconds above which MongoDB logs an operation as slow.

## Prerequisites

- Ops Manager 9.0 running, with the `new-rs0` replica set (MongoDB 9.0 Enterprise) deployed by Automation, all three members at goal state.
- A console user with rights to modify the deployment (for example Project Owner).
- SSH access to the primary node of `new-rs0`.
- `mongosh` on that node. If it is missing, create `/etc/yum.repos.d/mongodb-enterprise-9.0.repo`:

  ```ini
  [mongodb-enterprise-9.0]
  name=MongoDB Enterprise Repository
  baseurl=https://repo.mongodb.com/yum/redhat/$releasever/mongodb-enterprise/9.0/$basearch/
  gpgcheck=1
  enabled=1
  gpgkey=https://pgp.mongodb.com/server-9.asc
  ```

  Then run:

  ```bash
  sudo dnf install -y mongodb-mongosh
  ```

For reference, see [Edit a Deployment's Configuration](https://www.mongodb.com/docs/ops-manager/current/tutorial/edit-deployment/).

## Steps

### 1. Connect to the primary and check the current value

1. In the project, click **Deployment**, then the **Processes** tab. Note the member labeled **PRIMARY**.
2. SSH to that node. Run every command in this guide on it.
3. Check the current value:

   ```bash
   mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval "db.getProfilingStatus().slowms"
   ```

   Expected: `100`.

Keep `?replicaSet=new-rs0` in every connection string. When this node steps down during the change, the driver follows the new primary. Without it, writes fail until this node is primary again.

### 2. Start the write loop

Open a second SSH session to the same node. Keep the loop running for the whole guide.

```bash
mongosh "mongodb://localhost:27017/?replicaSet=new-rs0"
```

```javascript
while (true) {
  const start = Date.now();
  try {
    db.getSiblingDB("downtime_test").pings.insertOne({ t: new Date() });
    print(new Date().toISOString() + "  write OK  (" + (Date.now() - start) + " ms)");
  } catch (e) {
    print(new Date().toISOString() + "  WRITE FAILED: " + e.message);
  }
  sleep(1000);
}
```

Expected: one `write OK` line per second, with low latency.

### 3. Change `slowOpThresholdMs`

1. In the project, click **Deployment**.
2. On the `new-rs0` row, click **Modify**.
3. Scroll to **Advanced Configuration Options**. Click **Add Option**.
4. Select `slowOpThresholdMs`. Enter `200`.
5. Click **Add**, then **Save**.
6. Click **Review & Deploy**, then **Confirm & Deploy**.

### 4. Watch the rolling restart

1. On the **Deployment** page, click button **VIEW STATUS** from the deployment notification panel at the top and watch the members restart one at a time. The **PRIMARY** label moves to another member once.

![Automation status window](img/automation.png)

2. In the write loop, check every line.

Expected:

- Every line is `write OK`.
- One write may take longer (a few hundred milliseconds to a few seconds) during the election. With a 1-second loop, the election often finishes between two writes, so you may see no slow write at all.

![Write loop](img/write-loop.png)

Wait until `new-rs0` returns to goal state. Then stop the loop with `Ctrl+C`.

## Verification

1. `new-rs0` is at goal state, with one PRIMARY and two SECONDARY members. The PRIMARY may now be a different member than the node you are on.
2. The write loop shows no `WRITE FAILED` line.
3. The new value is applied:

   ```bash
   mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval "db.getProfilingStatus().slowms"
   ```

   Expected: `200`.

Clean up:

```bash
mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" --eval 'db.getSiblingDB("downtime_test").dropDatabase()'
```

## Troubleshooting

- **Repeated `WRITE FAILED` lines.** More than one member is down. Check the **Deployment** page for a member not at goal state. Confirm all three members were healthy before the change.
- **Change does not deploy.** Confirm you clicked **Confirm & Deploy** and that all Agents report in under **Deployment > Agents**.
- **`slowms` still shows `100`.** Wait for goal state. Confirm the option was added to the replica set, not to one process only.
- **`getParameter` returns `no option found to get`.** `slowOpThresholdMs` is not a server parameter. Read it with `db.getProfilingStatus().slowms`.
