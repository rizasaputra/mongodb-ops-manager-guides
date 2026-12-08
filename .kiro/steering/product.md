# Product Overview

This project is a collection of README markdown files that serve as tutorials for installing and testing MongoDB 9 with MongoDB Ops Manager 9 from scratch.

## Purpose

- Provide clear, step-by-step guidelines for installing, configuring, and testing Ops Manager 9 and MongoDB 9.
- Act as a reference that a reader can follow from top to bottom to get a working setup.
- Serve as a self-contained environment setup guide so the reader does not need to go
  back and forth between MongoDB documentation pages while testing.

## What is being tested

This project documents an end-to-end set of Ops Manager 9 / MongoDB 9 test scenarios:
installing Ops Manager, provisioning MongoDB from scratch, no-downtime automation
changes, monitoring and alerting, third-party backup to Cohesity and restore, native
backup, RBAC, encryption at rest and in transit, and database-level auditing. See the testing-environment steering file for the full
environment baseline and scenario list.

## Assumptions

- There is NO existing installation. No pre-existing Ops Manager, MongoDB deployment,
  or production system is assumed. Every guide starts from empty hosts.
- Everything runs in a test/lab environment. Nothing here targets a live production system.

## Audience

- Engineers and operators who need to stand up or test an Ops Manager environment.
- Readers may be new to Ops Manager, so guides should not assume deep prior knowledge.

## Scope

- This is a documentation project. There is no application source code to build, run, or deploy.
- Deliverables are markdown files (`.md`): tutorials and setup/testing guides, plus a
  `README.md` index.
- A single static `index.html` (with a CDN markdown renderer) is included only to
  preview the guides nicely in a browser. It is a viewer for the docs, not application
  code, so the project is still documentation-only in spirit. Serve it over HTTP
  (`python3 -m http.server`) since it fetches the markdown files.
- Keep content practical and reproducible: every instruction should be something the reader can actually run or verify.
- `infra/` holds Terraform for the author's AWS lab VMs. It is an author helper, not a guide:
  do not add it to `README.md` or the `GUIDES` list in `index.html`, and do not reference
  it from the guides. Guides stay written for on-premises VMs. `infra/` creates empty VMs
  only; hostnames, time sync, and software installation stay in the guides.
