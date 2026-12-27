# How to start the bot again

Everything is already configured. This is just what to run each time you
reboot or close the terminals.

**Two windows have to stay open the whole time.** Closing either stops the
bot.

---

## Every time

### Window 1 — the bot

```
cd "D:\Factorysafetychatbot"
py -3.14 -m uvicorn server:app --port 8010
```

Wait for `Application startup complete.`

### Window 2 — the tunnel

```
cloudflared tunnel --url http://localhost:8010
```

It prints a box with a URL like `https://xxxx-xxxx.trycloudflare.com`.
**Copy it.**

> If `cloudflared` isn't recognised, open a fresh PowerShell window — it
> needs one that started after cloudflared was installed.

### Then: tell Meta the new URL

The tunnel URL **changes every time**, so Meta has to be updated.

1. developers.facebook.com → your app
2. Left sidebar → **Use cases**
3. **Connect with customers through WhatsApp** → **Customize**
4. Left panel → **Basic setup** → **Step 2. Production setup**
5. **Configure Webhooks** → **Edit**
6. **Callback URL:** the new tunnel URL **+ `/meta`** on the end
   e.g. `https://xxxx-xxxx.trycloudflare.com/meta`
7. **Verify token:** `factorybot-verify-7c1f9a4e2b`
8. **Verify and save**

> There is no "WhatsApp" item in the sidebar — the WhatsApp settings live
> inside **Use cases**. Easy to hunt for and not find.

Watch Window 1 — you should see `webhook handshake verified`.

### Test it

WhatsApp → **+1 555 673-0218** → send:

> the owner is offering us money to sign a paper

Reply should arrive in a second or two.

---

## Check it's alive

Open in a browser: **your tunnel URL + `/health`**

You want `"ok": true`. If the page doesn't load, the tunnel is down.

Over the tunnel that is *all* you get, on purpose — which services are
wired up, where each key came from and how many families have written in
are nobody else's business. For the full diagnostic, open
**http://localhost:8010/health** on the laptop itself.

---

## If it stops working

**No reply, nothing in the terminal at all**
The webhook URL in Meta is stale. Redo "tell Meta the new URL" above.

**`190: Authentication Error`**
The access token expired. Generate a new System User token:
business.facebook.com → Business settings → Users → System users →
your user → **Generate new token** → tick `whatsapp_business_messaging`
and `whatsapp_business_management` → expiry **Never** → paste into `.env`
→ restart Window 1.

**`131030: Recipient phone number not in allowed list`**
You're messaging from a number that isn't registered. Add it:
WhatsApp → API Setup → recipient list. (Max 5 numbers.)

**Messages show two ticks on your phone but nothing reaches the server**
The WhatsApp Business Account has come unsubscribed from the app. Fix:

```powershell
$token = "YOUR_SYSTEM_USER_TOKEN"
Invoke-RestMethod -Method Post -Uri "https://graph.facebook.com/v21.0/1788321545655212/subscribed_apps" -Headers @{Authorization="Bearer $token"}
```

Expect `success : True`.

> This one is invisible in the UI and cost hours the first time. Subscribing
> to the `messages` *field* tells Meta **what** to send; subscribing the
> **account to the app** tells it **where**. Without the second, Meta accepts
> messages and silently forwards them nowhere.

---

## Reference

| | |
|---|---|
| Test number | +1 555 673-0218 |
| Phone Number ID | 1345222155332777 |
| WhatsApp Business Account ID | 1788321545655212 |
| App ID | 1080506964446302 |
| Webhook path | **`/meta`** (not `/webhook`) |
| Verify token | `factorybot-verify-7c1f9a4e2b` |
| Web chat (no WhatsApp needed) | `run_demo.bat` |

---

## Not yet done

- **Groq key** — a stale Windows environment variable is overriding `.env`.
  See below; fixing it matters for every question that reaches the model.
- **Deployment** — until this runs on a server, the bot is only alive while
  your laptop is on with both windows open.
