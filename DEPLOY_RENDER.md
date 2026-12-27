# Deploying to Render

Render Standard, 2 GB / 1 CPU, $25/mo, with a 1 GB disk at `/var/data`.

**Why not the free tier.** Memory was never the problem — peak RSS measured
126 MB. The free tier has no disk and cannot hold PyTorch, which forces
chroma's bundled ONNX encoder. That model truncates at **128** tokens (not the
256 the docstring used to claim — read off its own `tokenizer.json`). 28 of the
31 chunks are longer than that, **66% of the corpus is never embedded**, and
the safety gate's margin drops from 0.048 to 0.006. Full numbers in
`ingest.embedder()`.

Everything below needs your GitHub and Render accounts, so it is written as
steps to follow rather than something already done.

---

## 1. Push to GitHub

The repository exists locally with one commit and no remote. `.env`, `chroma/`,
`cases.db` and `refusals.jsonl` are gitignored and verified absent from
history.

1. Go to <https://github.com/new>
2. **Repository name**: `factory-accident-support-bot`
3. Select **Private**
4. Do **not** tick "Add a README", ".gitignore" or a licence — the repo already
   has them and an extra commit would make the first push conflict
5. Click **Create repository**
6. Back in the project folder, run:

```bash
git remote add origin https://github.com/<your-username>/factory-accident-support-bot.git
git branch -M main
git push -u origin main
```

GitHub will ask for credentials. Use a **personal access token** as the
password, not your account password:
<https://github.com/settings/tokens> → **Generate new token (classic)** → tick
**repo** → copy it.

---

## 2. Create the Render service

`render.yaml` is a blueprint, so Render can read the whole configuration —
plan, disk, start command, env vars — from the repo.

1. Go to <https://dashboard.render.com/>
2. **New** → **Blueprint**
3. Connect the GitHub account and pick `factory-accident-support-bot`
4. Render reads `render.yaml` and shows a service named
   **factory-accident-support-bot** on plan **standard** with a 1 GB disk
5. It will prompt for the five secret values (they are `sync: false` in the
   blueprint, so they are never in the repo). Paste from your local `.env`:

   | Key | Where it comes from |
   |---|---|
   | `GROQ_API_KEY` | console.groq.com → API Keys |
   | `WHATSAPP_PHONE_NUMBER_ID` | Meta → WhatsApp → API Setup |
   | `WHATSAPP_ACCESS_TOKEN` | System User token — see the warning below |
   | `WHATSAPP_APP_SECRET` | Meta → App Settings → Basic |
   | `WHATSAPP_VERIFY_TOKEN` | the string you invented |

6. Click **Apply**

**The token on Meta's API Setup page expires in 24 hours.** For anything that
has to keep working, use a System User token:
business.facebook.com → Business Settings → Users → System Users → Add →
Generate token → tick **both** `whatsapp_business_messaging` and
`whatsapp_business_management` → expiry **Never**.

The first build installs torch and sentence-transformers and takes several
minutes.

---

## 3. Build the index — once, from the shell

`render.yaml` deliberately does **not** run `ingest.py` in the build. A build
writes to the ephemeral filesystem, not the mounted disk, so the index would
vanish on the next restart — and rebuilding on every deploy re-embeds 31 chunks
for no reason.

Once the first deploy is live:

1. Open the service in the Render dashboard
2. Click the **Shell** tab
3. Run:

```bash
python ingest.py
```

**Check the two lines it prints before anything else:**

```
store    -> /var/data/chroma
embedder -> SentenceTransformerEmbeddingFunction
```

`store` must be under `/var/data`, or the index is on the ephemeral disk.

`embedder` must say `SentenceTransformerEmbeddingFunction`. If it says
`DefaultEmbeddingFunction  <-- FALLBACK`, torch did not install and the index
has been built with the 128-token ONNX model. The bot will still answer, which
is why this is worth checking: the only symptom is handing off to legal aid
more often than it should. Fix the build, then re-run `ingest.py`.

Until this runs the service is healthy but cannot answer a question — retrieval
raises "Collection does not exist".

---

## 4. Verify

```
https://<service>.onrender.com/health
```

Expect `"ok": true`. That is the whole public answer: the endpoint returns
detail only to a local request with no `X-Forwarded-*` headers, and every
request through Render's proxy carries them.

For the detail, use the Shell tab, where the request really is local:

```bash
curl -s http://127.0.0.1:$PORT/health
```

`"groq_key"` and `"whatsapp_token"` should report `environment` — on Render
they come from the dashboard, not a `.env` file.

Then, also from the Shell tab:

```bash
python query.py --test
```

Compare against the sentence-transformers baseline — case 1 ≈ 0.77, case 3
≈ 0.75, case 4 ≈ 0.72, case 8 ≈ 0.78. A whole-table shift downward means the
fallback encoder built the index.

**Restart persistence.** Dashboard → **Manual Deploy** → **Restart service**.
After it comes back, `/health` from the Shell tab should still report the
same `cases_logged`
count, and `python tracker.py` should list the same case IDs. The index should
still be there — `python ingest.py` should not need re-running.

---

## 5. The Meta webhook — left alone deliberately

The webhook still points at the ngrok tunnel. That stays as the working
fallback until this deployment is proven. When you want to switch it:

1. Meta dashboard → your app → **WhatsApp** → **Configuration**
2. **Callback URL**: `https://<service>.onrender.com/meta`
3. **Verify token**: the same `WHATSAPP_VERIFY_TOKEN` you set in Render
4. **Verify and save**

Meta GETs the URL once and expects the challenge echoed back. If it says
"callback URL could not be validated", the verify tokens do not match.

---

## Notes

- **Region** is set to `singapore`, the closest of Render's regions to
  Ludhiana. Change it in `render.yaml` if you would rather be elsewhere.
- **Disk size** is 1 GB. The index is a few MB and `cases.db` grows slowly;
  1 GB is the smallest Render offers and is far more than needed.
- **Local runs are unaffected.** `CHROMA_PATH` and `CASES_DB_PATH` default to
  the project folder when unset, which is exactly how they behaved before.
- `.python-version` pins 3.14.5 to match the machine the pins were measured on.
  `requirements.txt` pins `torch==2.13.0+cpu` from the PyTorch CPU index —
  plain `torch` on Linux pulls the CUDA build, several GB for a box with no
  GPU. The wheel
  `torch-2.13.0+cpu-cp314-cp314-manylinux_2_28_x86_64.whl` was confirmed to
  exist before pinning.
