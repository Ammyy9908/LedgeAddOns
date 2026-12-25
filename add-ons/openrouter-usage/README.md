# OpenRouter Usage

Your OpenRouter credits and spend, in the notch.

- **Widget:** the credits left, how much is used, and what you spent today, this week and this month. It also shows
  on your iPhone, under Glance.
- **Page:** the same, over a list of your API keys, most spent this month first. Open one for its own spend and
  limit, and choose **Show on the widget** to have the widget show that key's spend. **+** opens OpenRouter's credits
  page in your browser.

## Setting up

Make a key on OpenRouter and paste it on this add-on's page in Ledge's Settings.

| Key | Shows |
|---|---|
| [Management key](https://openrouter.ai/settings/management-keys) | Your credits, and the spend and limit of every API key |
| [Regular key](https://openrouter.ai/settings/keys) | That key's spend and limit, and your credits if OpenRouter lets that key read them |

A management key can create and delete API keys, so give it an expiry date, and choose **Read only** when OpenRouter
offers an access level. A key limited to one workspace can't read credits; it shows that workspace's keys.

## Where the numbers come from

Three requests that only read, to `https://openrouter.ai/api/v1/`:

- `key`: the key you added, its spend and limit.
- `credits`: credits bought and used. What's left is one less the other. Promotional grants OpenRouter reports
  separately aren't added.
- `keys`: every API key, with a management key only. All keys is their sum.

They're in US dollars, as OpenRouter reports them. Its day, week (from Monday) and month start at midnight UTC.

It reads once when Ledge starts, then every 1, 5, 15 or 60 minutes while the widget or page is open on the Mac, and
when you press Refresh. If OpenRouter asks it to wait, it waits. Without a connection the last numbers stay, with the
time they were read.

## Your key

It's saved in your login Keychain (service `app.ledge.openrouter-usage`), never in settings, never logged and never
sent to Ledge; the field clears once it's saved. It goes only to openrouter.ai, over https, and redirects are refused.
Remove Key deletes it from the Mac, not from OpenRouter.

## What it can't do

- All keys covers the key's workspace: your default one for an organization-wide management key. Deleted keys and
  keys in other workspaces aren't in the sums, though the credits used do count them.
- Spend through your own provider keys (BYOK) isn't included.
- The iPhone tile shows what the Mac last read. Refresh on it asks the Mac to read again.

OpenRouter and its logo belong to OpenRouter, Inc. This add-on isn't made or endorsed by them.
