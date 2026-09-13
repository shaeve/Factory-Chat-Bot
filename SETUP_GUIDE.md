# Factory Accident Support Bot — complete setup guide

**For someone setting this up for the first time, on a Windows laptop, who
has never run a Python project before.**

Read top to bottom. Don't skip. Every step matters.

Total time: about 30–40 minutes, most of it waiting for downloads.

---

## What you are setting up

A chatbot that answers legal questions for families of factory-accident
victims in Punjab. It only answers from a checked collection of current
Indian law, and refuses when it isn't sure.

There are **two ways** to use it:

| | What it is | Difficulty |
|---|---|---|
| **Web chat** | A page in your browser | Easy — start here |
| **WhatsApp** | Real messages to a real phone | Harder, needs extra setup |

**Do the web chat first.** It proves everything works. WhatsApp is Part 7 and
you can skip it entirely.

---

# PART 1 — Install Python

Python is the programming language this is written in. Your laptop probably
doesn't have it.

### 1.1 Check if you already have it

Press the **Windows key**, type `powershell`, press **Enter**. A blue or black
window opens. This is the **terminal** — you'll use it a lot. It's just a place
to type commands.

Type this and press Enter:

```
python --version
```

- If it prints something like `Python 3.11.9` or higher → **skip to Part 2**
- If it says "not recognized", or opens the Microsoft Store → continue

### 1.2 Download Python

1. Go to **python.org/downloads**
2. Click the big yellow **Download Python 3.x.x** button
3. Open the downloaded file

### 1.3 Install it — one critical step

On the first install screen there is a checkbox at the bottom:

> ☑ **Add python.exe to PATH**

**You must tick this box.** It's easy to miss and everything fails without it.

Then click **Install Now** and wait. Click **Close** when finished.

### 1.4 Check it worked

**Close the PowerShell window and open a new one.** (It won't notice Python
until you do.)

```
python --version
```

You should see a version number. If it still fails, reinstall and make sure
that checkbox is ticked.

---

# PART 2 — Get the project onto the laptop

You need the project folder. Copy it from a USB drive, or download the ZIP and
extract it.

**Put it somewhere with a simple path.** Good: `D:\Factorysafetychatbot` or
`C:\Factorysafetychatbot`. Avoid folders with spaces or accents in the name if
you can.

### 2.1 Check the folder is complete

Open it. You should see files including:

- `server.py`, `query.py`, `ingest.py`
- `run_demo.bat`
- a folder called `knowledge_base`
- `.env.example`

If `knowledge_base` is missing, you have an incomplete copy — get it again.

### 2.2 Learn this one trick

You'll need to open a terminal **inside** the project folder repeatedly.

**How:** open the folder in File Explorer, click the address bar at the top
(where the path is shown), type `powershell`, press **Enter**.

A terminal opens already pointing at that folder. Do this every time this
guide says "open a terminal in the project folder".

---

# PART 3 — Install the packages

The project needs five add-ons. Open a terminal in the project folder and run
this **one command** (it's long — copy the whole line):

```
pip install chromadb sentence-transformers fastapi uvicorn python-multipart
```

Press Enter and wait. **This takes 5–15 minutes** and downloads about 2 GB.
You'll see a lot of scrolling text. That's normal.

It's finished when you see `Successfully installed ...` and get your prompt
back.

### If `pip` isn't recognised

Try:

```
python -m pip install chromadb sentence-transformers fastapi uvicorn python-multipart
```

### What these are, briefly

- **chromadb** — stores the law so it can be searched by meaning
- **sentence-transformers** — turns text into numbers so searching works
- **fastapi** + **uvicorn** — runs the web page and the WhatsApp connection
- **python-multipart** — needed for one of the message formats

---

# PART 4 — Set up the keys

The bot needs an API key to use the AI model. It's free.

### 4.1 Get a Groq key

1. Go to **console.groq.com**
2. Sign up (Google sign-in is fine, no card needed)
3. Left sidebar → **API Keys**
4. **Create API Key** → give it any name → **Submit**
5. **Copy it immediately** — it's shown once and never again

It looks like `gsk_` followed by a long string.

### 4.2 Create the `.env` file

This file holds the key. It has no filename, just an extension — that's normal.

**The reliable way** (Notepad likes to break this):

1. In the project folder, find **`.env.example`**
2. Copy it (Ctrl+C, Ctrl+V) → you get `.env - Copy.example`
3. Rename that copy to exactly **`.env`** — no `.txt`, no `.example`
4. Windows warns about changing the extension → click **Yes**

> **If you can't see file extensions:** in File Explorer, click **View** →
> tick **File name extensions**. Do this — otherwise you'll create `.env.txt`
> by accident and nothing will work.

### 4.3 Put the key in

Right-click `.env` → **Open with** → **Notepad**.

Find the line starting `GROQ_API_KEY=` and put your key after the `=`:

```
GROQ_API_KEY=gsk_your_actual_key_here
```

**Rules:**
- No spaces around the `=`
- No quotes around the key
- Everything on one line

Save (Ctrl+S) and close.

> **Leave all the `WHATSAPP_` lines empty for now.** They're only for Part 7.
> The web chat works fine without them.

---

# PART 5 — Build the search index

This reads all the law files and prepares them for searching. **You only do
this once.**

Open a terminal in the project folder:

```
python ingest.py
```

**The first run downloads an AI model (~90 MB), so give it 2–5 minutes.**

When it's done you'll see something like:

```
parsed 31 chunks from knowledge_base
embedded 31 chunks into 'factory_bot_kb'
```

A new folder called `chroma` appears. That's the search index — don't delete
it.

### If it says "no module named chromadb"

Part 3 didn't finish. Run the pip command again and watch for errors.

---

# PART 6 — Run it (the web version)

**Double-click `run_demo.bat`** in the project folder.

A terminal window opens, and after about 15 seconds your browser opens at
`http://localhost:8000`.

**Leave that terminal window open.** Closing it stops the bot.

### Test it

Type into the chat box:

> the owner is offering us money to sign a paper

You should get a long warning about not signing anything, ending with a legal
aid phone number and a reference number like `LDH-1001`.

Then try:

> my husband died in a factory accident, what are we owed?

The panel on the right shows which law was used and which safety rules fired.
That panel is the most interesting part of the whole project.

### If `run_demo.bat` doesn't work

Run it manually instead. Terminal in the project folder:

```
python -m uvicorn server:app --port 8000
```

Wait for `Application startup complete`, then open
**http://localhost:8000** in your browser yourself.

### To stop it

Click the terminal window and press **Ctrl+C**. Or just close the window.

---

# PART 7 — WhatsApp (optional, harder)

**Skip this unless you specifically need WhatsApp.** The web chat does
everything except deliver to a phone.

This part needs settings from a Meta developer account that already exists for
this project. If you don't have those, you can't do this part.

### 7.1 What you need in `.env`

Four values, from whoever set up the Meta account:

```
WHATSAPP_PHONE_NUMBER_ID=1345222155332777
WHATSAPP_ACCESS_TOKEN=EAAxxxxx...
WHATSAPP_APP_SECRET=xxxxx
WHATSAPP_VERIFY_TOKEN=factorybot-verify-7c1f9a4e2b
```

> The **access token** may have expired. If so, get a new one:
> business.facebook.com → Business settings → Users → System users → select
> the user → **Generate new token** → tick `whatsapp_business_messaging` and
> `whatsapp_business_management` → expiry **Never**.

### 7.2 Install cloudflared

WhatsApp needs to reach your laptop from the internet. `cloudflared` makes a
temporary public address.

```
winget install --id Cloudflare.cloudflared
```

**Then close the terminal and open a new one.**

### 7.3 Start both parts

**Terminal 1 — the bot:**
```
cd "D:\Factorysafetychatbot"
python -m uvicorn server:app --port 8000
```
Wait for `Application startup complete`.

**Terminal 2 — the tunnel:**
```
cloudflared tunnel --url http://localhost:8000
```

It prints a box containing an address like
`https://random-words-here.trycloudflare.com`. **Copy it.**

**Leave both windows open.**

### 7.4 Tell Meta the address

**This address changes every single time you restart cloudflared**, so you
have to do this each session.

1. Go to **developers.facebook.com** → your app
2. Left sidebar → **Use cases**
3. **Connect with customers through WhatsApp** → **Customize**
4. Left panel → **Basic setup** → **Step 2. Production setup**
5. **Configure Webhooks** → **Edit**
6. **Callback URL:** your tunnel address **with `/meta` added on the end**
   → `https://random-words-here.trycloudflare.com/meta`
7. **Verify token:** the exact `WHATSAPP_VERIFY_TOKEN` from your `.env`
8. Click **Verify and save**

Terminal 1 should print `webhook handshake verified`.

> There is no "WhatsApp" item in the sidebar. It's inside **Use cases**.
> People hunt for this for ages.

### 7.5 Test

From a phone whose number is registered on the Meta account, message the test
number and see if it replies.

---

# PART 8 — When something goes wrong

### "python is not recognized"
Python isn't installed, or the PATH box wasn't ticked. Redo Part 1.

### "No module named chromadb" / "fastapi"
Part 3 didn't complete. Run the pip command again.

### The browser page won't load
The terminal from Part 6 isn't running, or it crashed. Look at it for red text.

### Every answer says "I don't have reliable information"
The Groq key is missing or wrong. Check `.env`:
- Is the filename exactly `.env` and not `.env.txt`?
- Any spaces or quotes around the key?
- Is the key still valid at console.groq.com?

Check by opening **http://localhost:8000/health** — it shows where the key
came from.

### "401 Unauthorized" or "190 Authentication Error"
The WhatsApp access token expired. See the note in 7.1.

### "131030 Recipient phone number not in allowed list"
You're messaging from a phone that isn't registered on the Meta account. Only
5 numbers are allowed.

### WhatsApp messages show two ticks but nothing happens
The webhook address is stale (redo 7.4), or the WhatsApp account has come
unsubscribed. To fix the second, in PowerShell:

```powershell
$token = "YOUR_WHATSAPP_ACCESS_TOKEN"
Invoke-RestMethod -Method Post -Uri "https://graph.facebook.com/v21.0/1788321545655212/subscribed_apps" -Headers @{Authorization="Bearer $token"}
```

You want `success : True`.

### A stale key overrides `.env`
If `/health` says `environment (overriding .env)`, Windows is holding an old
copy of the key that beats the file. Fix: Windows key → type
`environment variables` → **Edit environment variables for your account** →
find `GROQ_API_KEY` in the top box → **Delete** → OK → restart the terminals.

---

# Quick reference

**Every time you want to run it:**

```
Double-click run_demo.bat
```

That's it, for the web version.

**Useful addresses:**

| | |
|---|---|
| Chat page | http://localhost:8000 |
| Status check | http://localhost:8000/health |

**Project identifiers** (only needed for the WhatsApp part):

| | |
|---|---|
| Test phone number | +1 555 673-0218 |
| Phone Number ID | 1345222155332777 |
| WhatsApp Business Account ID | 1788321545655212 |
| Meta App ID | 1080506964446302 |
| Webhook path | **`/meta`** — not `/webhook` |
| Verify token | `factorybot-verify-7c1f9a4e2b` |

**Starting it again after a restart** (WhatsApp version):

1. Terminal 1: `python -m uvicorn server:app --port 8000`
2. Terminal 2: `cloudflared tunnel --url http://localhost:8000`
3. Copy the new tunnel address and redo step 7.4 — **the address changes
   every time**
4. Leave both windows open

For the web chat only, none of that applies — just double-click
`run_demo.bat`.

**Files you should never delete:**

- `knowledge_base\` — the law
- `chroma\` — the search index
- `.env` — your keys
- any `.py` file

**Safe to delete:** `__pycache__\`, `cases.db` (wipes saved cases)

---

# Important things to know

**This is not finished software.** The compensation calculator is switched
off on purpose — two government notifications are missing, so the bot explains
how compensation is worked out but refuses to state an amount. That's
deliberate, not a bug.

**It has not been reviewed by a lawyer**, and it must not be used with a real
family until it has been. This is the single most important open item.

**It only works while the terminal is open** and the laptop is on. It isn't
hosted anywhere yet.

**English only.** The bot understands and answers in English. Hindi and
Punjabi are not built yet — translating answers would bypass the safety checks
that make it trustworthy.
