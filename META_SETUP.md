# Getting WhatsApp working — the four credentials

Follow top to bottom. About 20–30 minutes. Free, no card.

---

## First: what the four things actually are

Two of them Meta gives you. Two you make up or copy. That's the part nobody
explains.

| Credential | What it's for | Where it comes from |
|---|---|---|
| `WHATSAPP_PHONE_NUMBER_ID` | **Which number sends.** Meta gives you a free test number; this is its internal ID | Meta gives it |
| `WHATSAPP_ACCESS_TOKEN` | **Permission to send.** Proves your code is allowed to use that number | Meta gives it |
| `WHATSAPP_APP_SECRET` | **Proves messages really came from Meta.** Without it, anyone who finds your URL can post fake messages and burn your API quota | Meta gives it |
| `WHATSAPP_VERIFY_TOKEN` | **A password you invent.** You type it in two places; Meta echoes it back once to prove the URL is yours | **You make it up** |

Two directions to keep straight:

- **Outgoing** (your code → WhatsApp) uses the Phone Number ID + Access Token.
- **Incoming** (WhatsApp → your code) needs Meta to reach your computer. That
  needs a public web address, which is what ngrok is for. The Verify Token and
  App Secret secure that direction.

---

## Step 1 — Create the app

1. Go to **developers.facebook.com** and log in with a Facebook account.
   (A personal account is fine. It isn't posted anywhere.)
2. **My Apps** → **Create App**.
3. When it asks what you're building, pick the **WhatsApp** use case.
4. Name it anything — "Factory Accident Bot".
5. It will ask for a Meta Business Account. **Create a new one** if you don't
   have one. Any name.

---

## Step 2 — Phone Number ID + Access Token (2 of 4)

In the left sidebar: **WhatsApp → API Setup**.

This page has almost everything.

1. You'll see a **test phone number** Meta gives you free. Under it is
   **Phone number ID** — a long string of digits.
   ⚠️ **Copy the ID, not the phone number.** They look different; the ID is
   all digits and longer.
   → this is `WHATSAPP_PHONE_NUMBER_ID`

2. Near the top: **Temporary access token**. Click to copy.
   → this is `WHATSAPP_ACCESS_TOKEN`

   ⚠️ **This one expires in 24 hours.** Fine for testing today. Step 8
   replaces it with a permanent one — do that before any demo.

3. Still on this page: **"To"** field → **Manage phone number list** → add
   **your own WhatsApp number**. You'll get a code on WhatsApp; enter it.

   Meta only lets the test number message **up to 5 verified numbers**. Add
   yours, and your partner's if they'll test too.

4. Click **Send message** on that page. If WhatsApp on your phone pings,
   the outgoing half works.

---

## Step 3 — App Secret (3 of 4)

Left sidebar: **App settings → Basic**.

Find **App secret** → click **Show** → copy.

→ this is `WHATSAPP_APP_SECRET`

---

## Step 4 — Verify Token (4 of 4) — you invent this

It's just a password you choose. Any random string, no spaces.

Something like `factorybot-verify-8xk2m9` is fine.

→ this is `WHATSAPP_VERIFY_TOKEN`

**Write it down.** You type it into two places in Step 6 and they must match
exactly.

---

## Step 5 — Put all four in `.env`

Open `.env` in `factory chat bot updated`. The four keys are already there,
empty. Fill them:

```
WHATSAPP_PHONE_NUMBER_ID=123456789012345
WHATSAPP_ACCESS_TOKEN=EAAG...
WHATSAPP_APP_SECRET=a1b2c3...
WHATSAPP_VERIFY_TOKEN=factorybot-verify-8xk2m9
```

No quotes, no spaces around `=`.

While you're in there — **put the new Groq key here too**, and delete the old
Windows environment variable (`setx GROQ_API_KEY ""` then restart the
terminal, or remove it via System Properties → Environment Variables). Right
now a stale variable is overriding the file.

---

## Step 6 — Make your computer reachable

Meta has to be able to call your machine. It can't reach `localhost`, so you
need a temporary public address.

**Terminal 1 — start the server:**

```
cd "D:\Factorysafetychatbot\factory chat bot updated"
uvicorn server:app --port 8000
```

**Terminal 2 — start ngrok:**

```
ngrok http 8000
```

(If you don't have it: download from ngrok.com, free account, one-time
`ngrok config add-authtoken ...` they give you.)

ngrok prints a line like:

```
Forwarding  https://a1b2-49-36-xx-xx.ngrok-free.app -> http://localhost:8000
```

Copy that **https://** address. **Leave both terminals running.**

⚠️ That address changes every time you restart ngrok, and you have to update
Meta each time. Annoying but normal for testing.

---

## Step 7 — Tell Meta where to send messages

Back in Meta: **WhatsApp → Configuration**.

Next to **Webhook**, click **Edit**:

- **Callback URL:** your ngrok address **plus** the webhook path —
  e.g. `https://a1b2-49-36-xx-xx.ngrok-free.app/webhook`
- **Verify token:** the exact string you invented in Step 4

Click **Verify and save**.

**What happens:** Meta immediately calls your URL and sends the verify token.
Your server checks it matches and echoes it back. If it does, the box closes
and saves.

If it fails, it's almost always one of:
- the server isn't running
- the token doesn't match exactly (check for trailing spaces)
- you forgot `/webhook` on the end of the URL

Then — **this bit is easy to miss** — under **Webhook fields**, click
**Manage** and **subscribe to `messages`**. Without that, verification
succeeds but no messages are ever delivered.

---

## Step 8 — Send it a real message

From your own WhatsApp, message the test number. Try:

> the owner is offering us money to sign a paper

You should get the settlement warning — no delay, no model call.

**That's the milestone.** Everything up to now has been tested against
simulated payloads.

---

## Step 9 — Permanent token (before any demo)

The Step 2 token dies after 24 hours and will fail mid-demo.

1. Go to **business.facebook.com** → **Business settings**
2. **Users → System users** → **Add** → give it a name, role **Admin**
3. **Assign assets** → add your app **and** your WhatsApp Business Account
4. **Generate new token** → select your app → tick
   **`whatsapp_business_messaging`** and **`whatsapp_business_management`**
5. Set expiry to **Never**
6. Copy it — **shown once** — and replace `WHATSAPP_ACCESS_TOKEN` in `.env`

Restart the server.

---

## If something breaks

| Symptom | Cause |
|---|---|
| Webhook won't verify | Server not running · token mismatch · missing `/webhook` |
| Verified, but no messages arrive | Didn't subscribe to the **`messages`** field in Step 7 |
| `190: Invalid OAuth access token` | Token expired (24h) or copied wrong — go to Step 9 |
| `131030` or "not in allowed list" | Your number isn't in the test recipient list — Step 2.3 |
| Everything worked, now nothing | ngrok restarted and the URL changed — update Meta |

---

## What this does *not* need

- ❌ Money
- ❌ A business verification
- ❌ Twilio (that was the dead end — trial accounts can't send free-form text)
- ❌ Message templates — free-form replies are allowed inside the 24-hour
  window that opens when *they* message *you*, which is exactly how this bot
  is used
