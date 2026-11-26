# Testing Environment & Scenarios

Context for the Ops Manager testing guides in this project. All guides describe a
test/lab environment built from scratch, used to exercise Ops Manager features end to
end, so a reader can follow them without going back to the MongoDB docs.

## Baseline versions and platform

Verified against the official docs (Ops Manager OS compatibility matrix, backing database matrix).

- **Ops Manager**: 9.0, latest 9.0.x patch release.
- **MongoDB**: 9.0 Enterprise for managed deployments. Ops Manager 9.0 also supports
  9.0 for its own backing databases (Application DB, backup DBs). Use the major
  release, not rapid/minor releases (e.g. 8.2, 8.3 are not supported for backing databases).
- **MongoDB edition**: Enterprise binaries for all scenarios (required for auditing,
  encryption at rest, and other enterprise features).
- **Operating system**: RHEL 10 (x86_64). Supported for Ops Manager 9.0 hosts and for
  MongoDB 9.0 Enterprise with the MongoDB Agent (RHEL 8, 9, 10 are all supported).
  Guides link to the official OS compatibility pages.
- **Third-party backup**: Cohesity integrates through the Ops Manager third-party backup
  API. Supported Cohesity products: Cohesity DataProtect and Cohesity NetBackup.
  Cohesity NetBackup documentation requires Ops Manager 8.0.21 or later, so Ops Manager 9.0 qualifies.

## No existing installation

- Do NOT assume any existing Ops Manager, MongoDB deployment, or production system.
- Every guide starts from clean hosts and states exactly what it needs in Prerequisites.
- Do not write content about attaching to an existing production replica set, a production
  project, upgrading from an existing installation, or uninstalling Ops Manager.
  If a scenario needs a second deployment, create it from scratch in that guide.

## Ops Manager deployment model

- Single Ops Manager host running in **test mode** (single host, no HA). Evaluation setup, not production.
- Projects (all test/lab, all created from scratch):
  - **Project A**: MongoDB provisioned by Ops Manager automation onto empty nodes
    (replica set `new-rs0`).
  - Additional projects only if a guide needs one; define it inside that guide.
- Because everything is lab, synthetic data and synthetic slow queries are fine.

## Backup targets

- **Native backup**: Ops Manager's own backup using a file system snapshot store (local
  on `opsmgr-1`) plus a local oplog store. No external platform.
- **Third-party backup: Cohesity** (optional). Ops Manager third-party backup integration
  with Cohesity. Setup on the Ops Manager side: enable the third-party backup feature flag,
  create global and project API keys, install MongoDB Agents on every node, give agents
  read/write access to the oplog export directory, sync clocks with NTP, enable monitoring
  and backup on each server, mark the deployment as third-party managed. Backup and restore
  are then run from Cohesity. Dell PowerProtect DD is not used.

## Test scenarios (each becomes its own guide)

Guides use two-digit ordered file name prefixes in multiples of 10 (see documentation-style
guide). A prefix ending in 5 marks an OPTIONAL guide that sits after the guide it relates to.
Keep `README.md` and `index.html` in sync.

| Prefix | File | Scenario |
|--------|------|----------|
| 00 | `00-install-ops-manager.md` | Install Ops Manager 9 (test mode, single host). |
| 10 | `10-provision-new.md` | Provision MongoDB 9 on empty nodes (`new-rs0`) with automation. |
| 20 | `20-monitoring.md` | Activate monitoring, review metrics, use Performance Advisor on generated slow queries. |
| 25 | `25-alerting.md` | OPTIONAL. Create a low-threshold alert and trigger it. Optionally deliver to Telegram via webhook with FreeMarker templates. |
| 30 | `30-automation-no-downtime.md` | Change a running parameter (e.g. `slowOpThresholdMs`) with a rolling change and no downtime. |
| 40 | `40-native-backup.md` | Native backup and restore of `new-rs0` (file system snapshot store + local oplog store). |
| 45 | `45-backup-restore-cohesity.md` | OPTIONAL. Third-party backup and restore with Cohesity DataProtect. Native backup and Cohesity cannot back up the same cluster. |
| 50 | `50-rbac.md` | RBAC: Ops Manager org/project roles, users, teams, API keys; MongoDB auth, users and custom roles via automation; verify allow and deny. |
| 60 | `60-encryption-at-rest.md` | Enterprise encrypted storage engine on `new-rs0` with a rolling initial sync (pause backup first). Local key file in the lab; reference section for KMIP in production. Local key file blocks native backup snapshots. |
| 70 | `70-tls.md` | Lab CA and certificates; `requireTLS` on `new-rs0`; HTTPS for the Ops Manager console and Agent connections. |
| 80 | `80-database-audit-log.md` | Enable MongoDB Enterprise auditing of database operations (not Ops Manager itself). |

Each guide states the state it expects (for example, whether auth or TLS is already on)
and how to reach that state, per the self-contained rule.

## Guardrails

- Everything is lab. Still, mark steps that restart processes, overwrite data
  (e.g. restores over `new-rs0`), or enable auth/TLS (which can lock the reader out)
  and tell the reader how to recover.
- Do not include real credentials, hostnames, certificates, keys, or secrets. Use placeholders.
- Cohesity details (cluster address, protection policy, credentials) are placeholders.
