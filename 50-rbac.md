# Role-Based Access Control

Set up access control at two layers: MongoDB users and roles on `new-rs0`, and Ops Manager users, roles, and API keys.

## Overview

You will:

1. Select SCRAM authentication, create a custom role and MongoDB users, and deploy them together.
2. Verify that each MongoDB user can run only what its role allows.
3. Create an Ops Manager user with a read-only project role, then raise its role and verify the difference.
4. Create a project API key with a read-only role and verify what it can call.

The two layers are separate. MongoDB users connect to the databases. Ops Manager users log in to the Ops Manager console.

> [!WARNING]
> Enabling authentication restarts every `mongod` in the project and rejects unauthenticated clients. Create the admin user (step 3) in the same deployment as authentication (step 4), or you cannot run admin commands from `mongosh`.

## Prerequisites

- Ops Manager 9.0 running on `opsmgr-1`, and a **Global Owner** account.
- The `new-rs0` replica set (MongoDB 9.0 Enterprise) deployed by Automation, at goal state.
- `mongosh` on every `new-rs0` node.
- A second browser, or a private browser window, for the Ops Manager user test.
- Shell access to a host that reaches `opsmgr-1` on 8080, with `curl`. Any `new-rs0` node works.

If TLS is already enabled on `new-rs0`, add `--tls --tlsCAFile <ca-file>` to every `mongosh` command, where `<ca-file>` is the CA file path on the node.

Placeholders:

- `<admin-password>`, `<app-password>`, `<report-password>`: passwords you choose for the MongoDB users.
- `<opsmgr-url>`: Ops Manager URL that the node reaches, for example `http://opsmgr-1.example.dev:8080`.

For reference, see [Ops Manager roles](https://www.mongodb.com/docs/ops-manager/current/reference/user-roles/), [Manage MongoDB users](https://www.mongodb.com/docs/ops-manager/current/tutorial/manage-mongodb-users/), [Manage custom roles](https://www.mongodb.com/docs/ops-manager/current/tutorial/manage-mongodb-roles/), and [Enable username and password authentication](https://www.mongodb.com/docs/ops-manager/current/tutorial/enable-mongodbcr-authentication-for-group/).

## Part 1: MongoDB RBAC

### 1. Select SCRAM authentication

Select the mechanism first, so the user form offers it. Do not deploy yet.

1. Click **Deployment**, then **Security**, then **Settings**.
2. Click **Get Started**. If settings exist already, click **Edit**.
3. Leave **MongoDB Deployment Transport Layer Security (TLS)** as it is.
4. Under **MongoDB Deployment Authentication Mechanism**, select **Username/Password (SCRAM-SHA-256)**.
5. Under **MongoDB Agent Connections to Deployment**, select **Username/Password (SCRAM-SHA-256)**. Ops Manager creates the Agent users for you.
6. Click **Save Settings**.

### 2. Create a custom role

The role `ordersWriter` can read and insert into `shop.orders`, and nothing else.

1. Click **Deployment**, then **Security**, then **MongoDB Roles**.
2. Click **Add New Role**.
3. In **Identifier**, enter database `shop` and role name `ordersWriter`.
4. Click **Add Privileges for a Resource**. Select database `shop` and enter collection `orders`.
5. In **Available Privileges**, select `find` and `insert`. Click **Add Privileges**.
6. Click **Add Role**.

### 3. Create the MongoDB users

1. Click **Deployment**, then **Security**, then **MongoDB Users**.
2. Click **Add New User** and create each user below. Set **Authentication Mechanism** to **SCRAM-SHA-256** for each. Click **Add User** after each one.

   | Identifier (database / username) | Roles | Password |
   |---|---|---|
   | `admin` / `dbadmin` | `root@admin` | `<admin-password>` |
   | `admin` / `app_user` | `ordersWriter@shop` | `<app-password>` |
   | `admin` / `report_user` | `read@shop` | `<report-password>` |

### 4. Deploy

1. Click **Review & Deploy**. The change list shows the authentication mechanism, the custom role, the three users, and the Agent user changing from not set to `mms-automation`. `mms-automation` is the MongoDB user the Agent authenticates as. Ops Manager creates it with its password and roles. Leave it.
2. Click **Confirm & Deploy**.

Expected: `new-rs0` returns to goal state after a rolling restart. On **MongoDB Users**, the three users show **Synced** set to **Yes**.

![MongoDB Users page](img/users-list.png)

### 5. Seed test data as the admin user

1. Click **Deployment**, then **Servers**. Find the primary: under **Processes**, the **State** column shows **P** besides `new-rs0`.
2. SSH to the primary node and run the command below. Replace `<admin-password>` with the password you set for `dbadmin` in step 3.

```bash
mongosh --quiet "mongodb://localhost:27017/?replicaSet=new-rs0" -u dbadmin -p '<admin-password>' --authenticationDatabase admin --eval 'db.getSiblingDB("shop").orders.insertMany([{ item: "a" }, { item: "b" }])'
```

Expected: `acknowledged: true` with two inserted IDs.

### 6. Verify allow and deny

Run these sessions on the primary node. Type `exit` to leave each `mongosh` session.

#### 6a. Without credentials

1. Connect without a user:

   ```bash
   mongosh "mongodb://localhost:27017/?replicaSet=new-rs0"
   ```

2. Try to read:

   ```javascript
   use shop
   db.orders.find()
   ```

   Expected: `MongoServerError[Unauthorized]: Command find requires authentication`.

   The connection succeeds because MongoDB does not check credentials when a client connects. An unauthenticated client can run only a few commands, such as `hello`, `ping`, and the commands to log in. Every other command, including `find`, is rejected until the client authenticates.

   To log in within the same session, run:

   ```javascript
   db.getSiblingDB("admin").auth("app_user", passwordPrompt())
   ```

#### 6b. As `app_user`

1. Connect as `app_user`. Replace `<app-password>` with the password you set for `app_user` in step 3:

   ```bash
   mongosh "mongodb://localhost:27017/?replicaSet=new-rs0" -u app_user -p '<app-password>' --authenticationDatabase admin
   ```

2. Insert and read. Both are allowed:

   ```javascript
   use shop
   db.orders.insertOne({ item: "c" })
   db.orders.countDocuments()
   ```

   Expected: `acknowledged: true`, then `3`.

3. Delete. This is denied:

   ```javascript
   db.orders.deleteOne({ item: "a" })
   ```

   Expected: `MongoServerError[Unauthorized]: not authorized on shop to execute command { delete: "orders", ...`.

#### 6c. As `report_user`

1. Connect as `report_user`. Replace `<report-password>` with the password you set for `report_user` in step 3:

   ```bash
   mongosh "mongodb://localhost:27017/?replicaSet=new-rs0" -u report_user -p '<report-password>' --authenticationDatabase admin
   ```

2. Read. This is allowed:

   ```javascript
   use shop
   db.orders.countDocuments()
   ```

   Expected: `3`.

3. Insert. This is denied:

   ```javascript
   db.orders.insertOne({ item: "x" })
   ```

   Expected: `MongoServerError[Unauthorized]: not authorized on shop to execute command { insert: "orders", ...`.

## Part 2: Ops Manager RBAC

Ops Manager normally adds users by email invitation. This lab has no email server, so you let users sign up themselves and add existing users without an invitation.

### 7. Allow sign-up and bypass invitations

1. Click **Admin**, then **General**, then **Ops Manager Config**, then **User Authentication**.
2. Set **Invitation Only Mode** to **false**.
3. Set **Bypass Invitation Mode** to **true**.
4. Click **Save**.

With **Bypass Invitation Mode**, you add existing users to an organization or project directly. New users still need to register first.

### 8. Register a second Ops Manager user

1. In a private browser window, open `http://<opsmgr-host>:8080`.
2. Click **Sign Up**. Register the username `viewer@example.com` with a password you choose.
3. If Ops Manager asks you to create an organization, create one named `viewer-org`.

- `<opsmgr-host>`: the address you use for the console.

### 9. Add the user to the project as Project Read Only

In your main browser window, as the Global Owner:

1. Click **Access Manager** in the navigation bar on top of the page, then your project.
2. Click **Invite to Project**.
3. Enter `viewer@example.com` and press Enter.
4. Select the role **Project Read Only**. Clear any other role.
5. Click **Invite to Project**.

Expected: `viewer@example.com` is listed as a project member, not as pending.

### 10. Verify the read-only role

1. Go back to the private window and refresh the page. At the top of the page, you should see `Organization 0`. Open the organization, then click the project you just granted access to.
2. Click **Deployment**. Expected: `new-rs0` and its processes are visible.
3. On the `new-rs0` row, click **Modify**. Change nothing and click **Save**.

   Expected: `Additional permissions are required to access the requested resource.` **Modify** is visible, but **Project Read Only** cannot save changes.

4. Click **Alerts**, then **Alert Settings**. Try to add or edit an alert.

   Expected: you cannot add or edit alerts.

### 11. Raise the role and verify again

1. In the main window, open **Access Manager**, your project, **Users**.
2. On `viewer@example.com`, change the role to **Project Automation Admin**. Save.
3. In the private window, reload the **Deployment** page.
4. On the `new-rs0` row, click **Modify**. Change nothing and click **Save**.

   Expected: no permission error. Do not deploy. If a **Review & Deploy** banner appears, click **Discard changes**.

5. In the main window, set the role back to **Project Read Only**.

### 12. Create a read-only project API key

1. Click **Access Manager** in the navigation bar, then your project.
2. Click the **API Keys** tab, then **Create API Key**.
3. Enter the description `readonly-key`. In **Project Permissions**, select **Project Read Only**. Click **Next**.
4. Click **Add Access List Entry**. Enter the IP address of the node you will run `curl` from.
5. Copy the **Public Key** and **Private Key**. The private key is shown once.
6. Click **Save**.

Find the project ID: click **Settings** in the project. Copy **Project ID**.

Placeholders for the next step:

- `<public-key>`, `<private-key>`: the API key pair.
- `<project-id>`: the project ID.

### 13. Verify the API key

Run these commands on the node in the access list. Replace `<public-key>`, `<private-key>`, and `<project-id>` with the values from step 12, and `<opsmgr-url>` with the Ops Manager URL from the prerequisites.

1. Read the project's hosts:

   ```bash
   curl -s -o /dev/null -w "%{http_code}\n" --user "<public-key>:<private-key>" --digest "<opsmgr-url>/api/public/v1.0/groups/<project-id>/hosts"
   ```

   Expected: `200`.

2. Try to create an alert configuration:

   ```bash
   curl -s --user "<public-key>:<private-key>" --digest -H "Content-Type: application/json" -X POST "<opsmgr-url>/api/public/v1.0/groups/<project-id>/alertConfigs" -d '{"eventTypeName":"HOST_DOWN","enabled":true,"notifications":[{"typeName":"GROUP","intervalMin":5,"delayMin":0,"emailEnabled":true,"roles":["GROUP_OWNER"]}]}'
   ```

   Expected:

   ```json
   {"detail":"Current user is not authorized to perform this action.","error":401,"errorCode":"USER_UNAUTHORIZED","parameters":[],"reason":"Unauthorized"}
   ```

   The key authenticated, but **Project Read Only** cannot create alerts. Creating alerts requires **Project Monitoring Admin** or higher.

## Verification

- **MongoDB**: unauthenticated reads fail, `app_user` can find and insert but not delete, `report_user` can only read.
- **Ops Manager user**: with **Project Read Only**, saving a deployment change fails with `Additional permissions are required to access the requested resource.` With **Project Automation Admin**, saving works.
- **API key**: the read call returns `200`, the write call returns `401` with `USER_UNAUTHORIZED`.

Keep authentication enabled. Later guides assume it may be on.

## Troubleshooting

- **`Authentication failed`.** Check the username, password, and `--authenticationDatabase admin`. Confirm the users show **Synced: Yes** and the deployment reached goal state.
- **Deployment stuck after enabling authentication.** Check **Deployment > Agents > Agent Logs**. Confirm the Agent authentication mechanism matches the deployment mechanism.
- **`viewer@example.com` shows as pending.** **Bypass Invitation Mode** is off, or the user did not register before you added it. Repeat steps 7 to 9.
- **No Sign Up link.** **Invitation Only Mode** is still true. Repeat step 7.
- **Read call returns `401`.** Check the key pair, that you used `--digest`, and that the key has a role in this project. Check `errorCode` in the response.
- **API call returns `403`.** The calling IP is not in the key's access list. From a node in the same network, Ops Manager sees the node's private IP. Check it with `hostname -I` and add it to the access list.
