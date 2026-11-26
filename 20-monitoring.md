# Monitoring and Performance Advisor

Turn on monitoring for the `new-rs0` replica set, watch its metrics, and use Performance Advisor to get index suggestions from slow queries you generate.

## Overview

You will:

1. Activate Monitoring on the three nodes.
2. Review live metrics.
3. Generate slow queries on `new-rs0`.
4. Review the index suggestions in Performance Advisor.

`new-rs0` is a lab deployment, so synthetic data and slow queries are safe here.

## Prerequisites

- Ops Manager 9.0 running, with the `new-rs0` replica set (MongoDB 9.0 Enterprise) deployed by Automation in a project, and the MongoDB Agent running on `new-1`, `new-2`, `new-3`.
- SSH access to one of the nodes.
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

For reference, see [Monitor and Improve Slow Queries](https://www.mongodb.com/docs/ops-manager/current/tutorial/performance-advisor/).

## Steps

### 1. Activate Monitoring

Automation deploys `mongod`. Metrics, Ping, and green status come from the Agent's Monitoring function, which you activate per host.

1. In the project, click **Deployment**, then the **Servers** tab.
2. For each of the three hosts, open its actions menu and click **Activate Monitoring**.
3. Click **Review & Deploy**, then **Confirm & Deploy**.

Expected after 1 to 2 minutes:

- **Servers** tab: one host shows **Monitoring - active**, the others **Monitoring - standby**.
- **Processes** tab: the three `new-rs0` processes are green, with Ping and metrics.

### 2. Review the metrics

1. Click **Deployment**, then open `new-rs0`.
2. Open the **Metrics** tab. Review: opcounters, operation execution time, connections, replication lag, cache and memory.
3. Open the **Real Time** tab. It shows live operations and the slowest operations on the replica set.

Expected: the charts on **Metrics** update with live data. Hardware metrics (CPU, memory, disk) appear because Automation manages the processes.

![Metrics page](img/metrics-tab.png)

### 3. Generate slow queries

Performance Advisor uses operations slower than `slowOpThresholdMs` (default 100 ms). `mongod` logs them automatically. A new replica set has none, so create them.

On one node, connect to the replica set:

```bash
mongosh "mongodb://localhost:27017/?replicaSet=new-rs0"
```

Seed `perftest.users` with 200,000 documents of about 2 KB each:

```javascript
use perftest
db.users.drop();
const pad = "x".repeat(2000);
let bulk = [];
for (let i = 0; i < 200000; i++) {
  bulk.push({ i, email: "user" + i + "@example.dev", score: Math.random(), pad });
  if (bulk.length === 5000) { db.users.insertMany(bulk); bulk = []; }
}
db.users.countDocuments();
```

Expected: `200000`.

Confirm the query is slow:

```javascript
db.users.find({ score: { $gt: 0.5 } }).sort({ email: 1 }).explain("executionStats").executionStats.executionTimeMillis
```

Expected: a value above `100`. If it is lower, increase the padding (for example `"x".repeat(6000)` with batches of 2000) or seed more documents, then run it again.

Run the slow queries repeatedly:

```javascript
for (let n = 0; n < 20; n++) {
  db.users.find({ score: { $gt: 0.5 } }).sort({ email: 1 }).toArray();
  db.users.find({ email: "user199999@example.dev" }).toArray();
}
```

Both queries use unindexed fields, so each runs a full collection scan.

Optional. Confirm they reached the slow query log. A node logs only the operations it ran, and your queries ran on the primary. Find the primary:

```bash
mongosh --quiet --eval "db.hello().primary"
```

SSH to that node and run:

```bash
sudo grep -i 'Slow query' /data/mongodb.log | tail -n 5
```

Expected: lines with `"msg":"Slow query"`. On a secondary the result is empty.

### 4. Review Performance Advisor

1. Open `new-rs0`, then **Performance Advisor**.
2. Wait 5 to 10 minutes. The Advisor analyzes slow-query data on an interval.
3. Open **Create Indexes**. Expected: suggested indexes for `perftest.users` (for example on `email` and `score`), sorted by impact.

![Performance Advisor](img/perf-advisor.png)

4. Review the metrics on each suggestion: **Execution Count**, **Average Execution Time**, **Average Query Targeting**, **In Memory Sort**. A high Average Query Targeting (well above 1) means the index will help.
5. Expand **Sample Queries Improved By This Index** to see the query shapes.
6. Optional. Click **Create Index**, then rerun the queries from step 3. Expected: the suggestion disappears and the execution time drops.

> [!NOTE]
> Treat each suggestion as a proposal. Check it against the
> [ESR rule](https://www.mongodb.com/docs/manual/tutorial/equality-sort-range-guideline/)
> (Equality, Sort, Range). For `find({ score: { $gt: 0.5 } }).sort({ email: 1 })`, the ESR index is `{ email: 1, score: 1 }`. Confirm an index is used with `explain()`: expect `IXSCAN` and no `SORT` stage.

## Verification

- **Servers** tab: one host is **Monitoring - active**, the others **Monitoring - standby**.
- **Processes** tab: three green `new-rs0` processes with PRIMARY and SECONDARY roles and live metrics.
- **Performance Advisor**: lists suggested indexes with per-suggestion metrics.

Clean up:

```javascript
db.getSiblingDB("perftest").dropDatabase()
```

## Troubleshooting

- **Processes stay grey, or "No Monitoring detected".** Wait 2 minutes. On the **Servers** tab, confirm one host is **Monitoring - active**. If none is, repeat **Activate Monitoring** and **Review & Deploy**. Confirm the nodes reach `opsmgr-1` on 8080. Grey dots are a monitoring signal, not a `mongod` health signal.
- **No Performance Advisor suggestions.**
  - Wait longer. Analysis takes several minutes.
  - Confirm the query takes more than 100 ms with the `explain` in step 3.
  - Check the slow query log on the primary, not on a secondary.
  - Check the active threshold with `db.getProfilingStatus()` (field `slowms`).
