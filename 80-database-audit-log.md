# Database Audit Log

Enable MongoDB Enterprise auditing on `new-rs0` to record who read and wrote which data.

## Overview

You will:

1. Add the audit options to `new-rs0` through Ops Manager.
2. Run an allowed read, an allowed write, and a denied write as `app_user`.
3. Read the audit entries.

This audits MongoDB database operations. It does not audit Ops Manager itself. Auditing requires MongoDB Enterprise.

> [!WARNING]
> Auditing successful reads and writes (`auditAuthorizationSuccess`) logs every authorization check that matches the filter. On a busy deployment this produces a large volume and adds overhead. Keep the filter narrow.

## Prerequisites

- Ops Manager 9.0 running, with `new-rs0` (MongoDB 9.0 Enterprise) deployed by Automation.
- `mongosh` on every `new-rs0` node.
- Authentication enabled on the project, with the MongoDB user `app_user`. `app_user` has the custom role `ordersWriter@shop`, which allows only `find` and `insert` on `shop.orders`. If you do not have it:
  1. Click **Deployment**, then **Security**, then **Settings**. If authentication is off, click **Get Started**, select **Username/Password (SCRAM-SHA-256)** for the deployment and for the Agent, and click **Save Settings**.
  2. Click **Security**, then **MongoDB Roles**, then **Add New Role**. Identifier: database `shop`, role `ordersWriter`. Click **Add Privileges for a Resource**, select database `shop`, collection `orders`, and the privileges `find` and `insert`. Click **Add Privileges**, then **Add Role**.
  3. Click **Security**, then **MongoDB Users**, then **Add New User**. Identifier: database `admin`, username `app_user`. Role: `ordersWriter@shop`. Authentication Mechanism: **SCRAM-SHA-256**. Set a password. Click **Add User**.
  4. Click **Review & Deploy**, then **Confirm & Deploy**.
- The audit log is written by each `mongod` on its own node. This guide writes it to `/data/mongodb-audit.json`, in the data directory the Agent user already owns. `mongod` fails to start if it cannot write the audit path.

The `mongosh` command in this guide connects with TLS, using the CA file `/etc/mongodb-tls/ca.pem` on the node. If TLS is not enabled on `new-rs0`, remove `&tls=true&tlsCAFile=/etc/mongodb-tls/ca.pem` from the connection string. If your CA file is at another path, use that path.

Placeholders:

- `<app-password>`: the password of `app_user`.

For reference, see [Configure Auditing in Ops Manager](https://www.mongodb.com/docs/ops-manager/current/tutorial/configure-auditing/) and [Configure Audit Filters](https://www.mongodb.com/docs/manual/tutorial/configure-audit-filters/).

## Steps

### 1. Add the audit options

1. In the project, click **Deployment**.
2. On the `new-rs0` row, click **Modify**.
3. Scroll to **Advanced Configuration Options**.
4. For each option in the table, click **Add Option**, select the option, enter the value, and click **Add**. Each option applies to all three members.

   | Option | Value | Purpose |
   |--------|-------|---------|
   | `auditDestination` | `file` | Write audit events to a file. |
   | `auditFormat` | `JSON` | One JSON document per line. |
   | `auditPath` | `/data/mongodb-audit.json` | Audit file path on each node. |
   | `auditAuthorizationSuccess` | `true` | Record successful operations. Without it, the log records only failed authorization checks. |
   | `auditFilter` | The JSON below | Record only reads and writes on `shop.orders`. |

   Value for `auditFilter`:

   ```json
   { "atype": "authCheck", "param.command": { "$in": [ "find", "insert", "update", "delete", "findAndModify" ] }, "param.ns": "shop.orders" }
   ```

   - `find` records reads. `insert`, `update`, `delete`, `findAndModify` record writes.
   - `param.ns` limits the audit to `shop.orders`. Remove it to audit every namespace.
   - Put every field name in double quotes. The Agent reads only valid JSON.

5. Click **Save**.

### 2. Deploy

1. Click **Review & Deploy**. Check that the change list shows the five audit options on all three members.
2. Click **Confirm & Deploy**.

Expected: a rolling restart, then `new-rs0` at goal state.

### 3. Generate activity

On the primary node, connect as `app_user`. Replace `<app-password>` with the password of `app_user`:

```bash
mongosh "mongodb://localhost:27017/?replicaSet=new-rs0&tls=true&tlsCAFile=/etc/mongodb-tls/ca.pem" -u app_user -p
```

Run an allowed write, an allowed read, and a denied delete:

```javascript
use shop
db.orders.insertOne({ item: "audit-test", at: new Date() })
db.orders.find({ item: "audit-test" })
db.orders.deleteOne({ item: "audit-test" })
```

Expected: the insert and the find succeed. The delete fails with `not authorized on shop to execute command { delete: "orders" ...`.

## Verification

1. Find the primary. The audit entries are on the node that ran the operations. If the primary moved during the deployment, it is a different node from before.
2. On the primary, install `jq` to print the entries in readable form:

   ```bash
   sudo dnf install -y jq
   ```

3. Read the latest entries:

   ```bash
   sudo tail -n 3 /data/mongodb-audit.json | jq .
   ```

   Expected: an `insert`, a `find`, and a `delete` entry on `shop.orders`, all with `users` set to `app_user`. The `insert` and `find` entries have `result: 0`. The `delete` entry has `result: 13`.

4. Read the `delete` entry. Example, with the session fields (`lsid`, `txnNumber`, `$clusterTime`) removed:

   ```json
   {
     "atype": "authCheck",
     "ts": { "$date": "2026-11-26T13:56:51.487+00:00" },
     "local": { "ip": "10.0.47.30", "port": 27017 },
     "remote": { "ip": "10.0.26.8", "port": 33760 },
     "users": [ { "user": "app_user", "db": "admin" } ],
     "roles": [ { "role": "ordersWriter", "db": "shop" } ],
     "param": {
       "command": "delete",
       "ns": "shop.orders",
       "args": {
         "delete": "orders",
         "deletes": [ { "q": { "item": "audit-test" }, "limit": 1 } ],
         "$db": "shop"
       }
     },
     "result": 13
   }
   ```

   | Field | Meaning |
   |-------|---------|
   | `users`, `roles` | Who ran it. Empty when the client did not authenticate. |
   | `param.command` | What ran: `insert` is a write, `find` is a read, `delete` is a write. |
   | `param.ns` | On which data: database `shop`, collection `orders`. |
   | `param.args` | The operation details, such as the inserted document, the find filter, or the delete query. |
   | `ts` | When, in UTC. |
   | `remote` | The client address. |
   | `local` | The node that served the operation. |
   | `result` | `0` means allowed. `13` is the MongoDB error code `Unauthorized`: the role does not allow the operation. |

Clean up: to stop auditing, remove the five audit options from `new-rs0` and deploy. The test document stays in `shop.orders`, because `app_user` cannot delete it.

## Troubleshooting

- **A node fails to start with `Unable to initialize audit path`.** `mongod` cannot write the audit path. Use `/data/mongodb-audit.json`, or create the directory on every node and give the Agent user ownership. Read `/data/mongodb.log` on the node for the cause.
- **Audit file is empty.** Confirm `auditAuthorizationSuccess` is `true`, the filter matches the operations, and you ran them on `shop.orders`. The entry is written on the node that ran the operation, normally the primary.
- **Agent logs a normalization error.** The filter is not valid JSON. Put every field name in double quotes.
- **`users` is empty.** The client did not authenticate. Connect with `-u`, `-p`, and `--authenticationDatabase admin`.
- **Log grows too fast.** Narrow the filter with `param.ns` or fewer commands.
- **Audit options missing.** The deployment does not run MongoDB Enterprise.
