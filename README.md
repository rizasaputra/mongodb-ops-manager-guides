# MongoDB Ops Manager Testing Guides

A collection of step-by-step guides for setting up and testing MongoDB Ops Manager, written so you can follow them end to end without hopping between MongoDB documentation pages.

## Guides

Follow them in order; the numbers indicate the intended sequence.

| # | Guide | What it covers |
|---|-------|----------------|
| 00 | [Install Ops Manager 9 and MongoDB 9](00-install-ops-manager.md) | Install Ops Manager 9.0 and its MongoDB 9.0 Application Database on a single test host. |
| 10 | [Provision a new replica set](10-provision-new.md) | Use Ops Manager automation to deploy a MongoDB replica set onto empty nodes. |
| 20 | [Monitoring and Performance Advisor](20-monitoring.md) | Activate monitoring, review metrics, and use Performance Advisor on slow queries. |
| 25 | [Alerting (optional)](25-alerting.md) | Create a low-threshold alert, and optionally deliver it to a Telegram bot via webhook. |
| 30 | [Automation](30-automation-no-downtime.md) | Change a running parameter through automation and prove there is no downtime. |
| 40 | [Native backup & restore](40-native-backup.md) | Back up and restore with Ops Manager's native backup. |
| 45 | [Backup & restore with Cohesity (optional)](45-backup-restore-cohesity.md) | Back up and restore with Cohesity DataProtect through Ops Manager's third-party backup integration. |
| 50 | [Role-based access control](50-rbac.md) | MongoDB users and custom roles through automation, Ops Manager user roles, and API keys. |
| 60 | [Encryption at rest](60-encryption-at-rest.md) | Encrypt `new-rs0` at rest with a rolling initial sync, and compare data files before and after. |
| 70 | [Encryption in transit](70-tls.md) | Require TLS on MongoDB, and serve Ops Manager and Agent traffic over HTTPS. |
| 80 | [Database audit log](80-database-audit-log.md) | Enable MongoDB Enterprise database auditing. |

Prefixes ending in 5 are optional.

## Environment at a glance

- **Ops Manager** 9.0
- **MongoDB** 9.0 Enterprise
- **OS** RHEL 10
- A single test Ops Manager host (`opsmgr-1`) and three empty nodes for the new replica set. No existing installation is assumed.

## Reading the guides

The guides are plain markdown — open any `.md` file in a text editor or on your Git host.

For a nicer, rendered view in a browser, this project includes `index.html`, which lists
all guides in a sidebar and renders the markdown. Because it loads the files with
`fetch`, serve the folder over HTTP rather than opening the file directly:

```bash
python3 -m http.server 8000
```

Then open `http://localhost:8000/` in your browser. (Any static file server works; for
example `npx serve` if you prefer Node.)

## Notes

- Guides use placeholders in `<angle-brackets>` for values you supply (hostnames, keys, versions). Replace them with your own.
