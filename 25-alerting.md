# Alerting (Optional)

Create an Ops Manager alert with a low threshold, watch it open, and optionally deliver it to a Telegram bot through a webhook.

## Overview

You will:

1. Make sure Monitoring is active on `new-rs0`.
2. Create a **Connections** alert with a low threshold.
3. Confirm it opens, then cancel it by raising the threshold.
4. Optional. Deliver the alert to Telegram with a webhook.

Parts 1 to 3 need no external service, and no email server. The alert shows in the console even though email is not delivered. Part 4 needs a Telegram bot.

## Prerequisites

- Ops Manager 9.0 running, with `new-rs0` (MongoDB 9.0 Enterprise) deployed by Automation, and the MongoDB Agent running on `new-1`, `new-2`, `new-3`.
- For part 4 only:
  - A Telegram bot token from BotFather: `<bot-token>`.
  - Your chat ID: `<chat-id>`. Send the bot a message, then open `https://api.telegram.org/bot<bot-token>/getUpdates` and read `result[].message.chat.id`.
  - Outbound HTTPS from `opsmgr-1` to `api.telegram.org`.

For reference, see [Configure Alert Settings](https://www.mongodb.com/docs/ops-manager/current/tutorial/manage-alert-configurations/), [Integrate with Webhooks](https://www.mongodb.com/docs/ops-manager/current/tutorial/webhook-integration/), and [Configure Webhook Templating](https://www.mongodb.com/docs/ops-manager/current/tutorial/webhook-templating/).

## Steps

### 1. Make sure Monitoring is active

Alerts use monitoring data.

1. In the project, click **Deployment**, then the **Servers** tab.
2. If a host does not show **Monitoring - active** or **Monitoring - standby**, open its actions menu and click **Activate Monitoring**. Do this for all three hosts.
3. Click **Review & Deploy**, then **Confirm & Deploy**.

Expected: the `new-rs0` processes are green with metrics.

### 2. Create the alert

1. Click the **Project Alerts** icon in the navigation bar, or **Alerts** in the sidebar.
2. Click **Add**, then **New Alert**.
3. Under **Alert if**:
   1. In the first dropdown, select **Host**. This is the alert target, not the metric.
   2. Select the host type **Primary**, so only one host matches.
   3. In the metric dropdown, select **Connections**.
   4. Set the comparison to **is above** and the threshold to `5`.
4. Under **For**, keep **Any Host**.
5. Under **Send to**, set **send if condition lasts at least** to `1` minute, select the role **Project Owner**, and save.

   The form requires one notification method. Ops Manager has no email server in this lab, so the email is not delivered. The alert still opens in the console. You only need the console to complete part 1 to 3.

Expected: the alert appears on the **Alert Settings** tab, enabled.

The replica set members and the Agent already hold dozens of connections, so the threshold is crossed without any activity.

### 3. Confirm the alert opens, then cancel it

1. Wait 2 to 3 minutes.
2. Click **Alerts**, then the **Open** tab.

   Expected: your **Connections** alert is listed as open.

3. On the **Alert Settings** tab, edit the alert and change the threshold to `5000`. Save.
4. Click **Alerts**, then the **Open** tab.

   Expected: the alert is no longer listed. 

### 4. Optional. Deliver the alert to Telegram

Ops Manager posts its own alert JSON to a webhook. Telegram expects `{ "chat_id": ..., "text": ... }` at its `sendMessage` endpoint. You reshape the payload with FreeMarker templates in the alert itself. No project-level webhook integration and no relay service are needed.

1. On the **Alert Settings** tab, delete the alert from step 2.
2. Click **Add**, then **New Alert**.
3. Under **Alert if**, set the same values as step 2: **Host**,  **Primary**, **Connections is above** `5`.
4. Under **Send to**, remove the default email notification.
5. From the **Add** dropdown, select **Webhook**, then set the value below (replace with your own Telegram bot token and chat_id):
   - **Webhook URL**:

     ```text
     https://api.telegram.org/bot<bot-token>/sendMessage
     ```

   - **Headers template**:

     ```json
     { "Content-Type": "application/json" }
     ```

   - **Body template**:

     ```json
     {
       "chat_id": "<chat-id>",
       "text": "[${event!'alert'}] ${humanReadable?js_string}"
     }
     ```

   - **Send if condition lasts at least**: `1` minute.

   Both templates must produce valid JSON. `!` supplies a default for missing fields. `?js_string` escapes the text.

6. Save the alert.

Expected: within 2 to 3 minutes, Telegram receives an `[alert.open]` message with the project, the host, and the current connection count.

![Telegram message for an open Connections alert](img/telegram-alert.png)

## Verification

- **Console**: the alert is listed under **Alerts > Open** while the threshold is `5`.
- **Cancellation**: with the threshold at `5000`, the alert is no longer listed under **Alerts > Open**.
- **Telegram** (part 4): your chat receives an `[alert.open]` message.

Clean up: delete the alert on the **Alert Settings** tab.

## Troubleshooting

- **No "Connections" in the metric list.** Set the first dropdown to **Host**. The metric list changes with the target.
- **Alert never opens.** Confirm the alert is enabled, the host type is **Primary**, and the threshold is `5`. Wait longer than the 1 minute minimum duration.
- **Ops Manager rejects the template.** Both templates must be valid JSON. Use `${field!''}` for fields that can be missing.
- **No Telegram message.** Test the endpoint from `opsmgr-1`:

  ```bash
  curl -X POST "https://api.telegram.org/bot<bot-token>/sendMessage" -H "Content-Type: application/json" -d '{"chat_id":"<chat-id>","text":"test"}'
  ```

  Expected: the message arrives. If it does not, check outbound HTTPS to `api.telegram.org`, and that you sent the bot a message first.
- **Telegram returns an error.** Check the bot token and chat ID, and that the rendered body contains `chat_id` and `text`.
- **Alert opens, nothing is sent.** Confirm the alert has a **Webhook** notification with the Webhook URL, Headers template, and Body template set.
