# Resume update — Factory Accident Support Bot

Everything below is drawn from measurements in this repo, re-verified 25 Dec
2026. Nothing here is rounded up or softened. If an interviewer pushes on any
number, §6 tells you exactly where it came from.

**Project span:** August 2026 – December 2026 (solo).

---

## 1. Pick your length

### One line (dense resume, you have ~2 lines per project)

> **Factory Accident Support Bot** — RAG legal-information assistant for
> families of industrial-accident victims. Replaced similarity-threshold
> filtering with deterministic metadata gates after measuring that a *repealed*
> statute retrieved at rank #1 with the highest score in the suite (0.786).
> Python, FastAPI, ChromaDB, Meta WhatsApp Cloud API · 3.5k LOC · 6 test suites.

### Three bullets (most common — use this one)

> **Factory Accident Support Bot** | Python, FastAPI, ChromaDB, sentence-transformers, Groq · Aug–Dec 2026
>
> - Built a retrieval-augmented assistant answering compensation, FIR and
>   post-mortem questions for families of factory-accident victims, grounded
>   solely in a curated 31-chunk corpus of verified, in-force Indian law
>   (Code on Social Security 2020, BNSS 2023, OSHWC Code 2020).
> - Demonstrated that similarity scores cannot enforce legal validity — a
>   **repealed** statute retrieved at **rank #1 (0.786)**, and an off-topic
>   query scored **higher** than a valid one (0.653 vs 0.598) — and replaced
>   threshold filtering with deterministic metadata gates applied **before**
>   similarity ranking.
> - Added a deterministic post-generation validator that eliminated fabricated
>   legal-aid contact details from model output (**3 of 6 answers → 0**) and cut
>   answer length from 165–268 to 87–144 words.

### Five bullets (project-focused resume, or a portfolio page)

Use the three above, then add:

> - Engineered the WhatsApp delivery path on Meta's Cloud API: HMAC-SHA256
>   webhook signature verification, delivery-receipt filtering to prevent an
>   infinite self-reply loop, per-sender locking, and a SQLite case tracker
>   storing provenance only (no message content). Found and fixed two
>   concurrency bugs in which colliding writes from different senders generated
>   a duplicate case ID and killed the background reply thread outright — so the
>   affected family received no reply at all.
> - Blocked a compensation calculator **in code** after finding the governing
>   section delegates the minimum amount and wage ceiling to Government
>   notifications absent from the Act — the system explains the method and
>   refuses to state a total rather than guess.

---

## 2. If the project is already on your resume

Three things are worth adding that probably aren't there yet:

1. **The validator result** (3 of 6 → 0 fabricated contacts). This is the
   single most concrete safety number you have.
2. **The deliberate refusal** (compensation calculator). Shipping a refusal is
   a maturity signal most student projects can't offer.
3. **Scale and rigour markers**: 3,659 lines of Python — 2,759 across 9
   application modules plus 900 across 6 test suites — and 101 assertions
   passing. (Quote the split, not a single total: an interviewer who adds
   "15 modules" and "6 suites" will notice the 15 already includes the 6.)

Drop anything vague like "built an AI chatbot" or "integrated an LLM" — those
describe a weekend project. The measurements are what distinguish this.

---

## 3. Skills line / ATS keywords

> Python · FastAPI · RAG (Retrieval-Augmented Generation) · ChromaDB · vector
> search · sentence-transformers · embeddings · LLM integration · prompt
> engineering · Groq API · REST APIs · webhooks · HMAC-SHA256 · SQLite ·
> concurrency · uvicorn · unit testing

Honest framing of the model work: you did **retrieval, routing, prompt design
and output validation**. You did not train or fine-tune a model. Say so if
asked — it costs you nothing and guessing wrong here is how people get caught.

---

## 4. The 60-second verbal answer

When someone says "tell me about this project":

> It's a legal-information assistant for families of factory-accident victims in
> Ludhiana. The governing constraint was that in a legal crisis, a confidently
> wrong answer is worse than no answer — so most of the engineering is machinery
> to make that hold, because asking a model nicely doesn't.
>
> The thing I'd point to is this: I'd assumed a similarity threshold could tell
> whether a retrieved passage was usable. It can't. I measured a chunk from the
> **repealed** Factories Act retrieving at rank #1 with the highest score in my
> whole test suite — 0.786. And an off-topic question about the weather scored
> *higher* than a real compensation question. The overlap is in rank order, so
> no amount of rescaling fixes it.
>
> So I moved legal status out of the scoring path entirely — metadata gates run
> **before** similarity, and a repealed chunk is dropped regardless of how well
> it scores. Then I added a deterministic validator on the output, which took
> fabricated legal-aid phone numbers from three of six answers down to zero.
>
> It's not deployed. It can't be until a lawyer signs off on the corpus — that's
> a hard prerequisite, not a to-do.

---

## 5. Do not write these

| Don't say | Why |
|---|---|
| "Deployed" / "in production" / "live" | It isn't, and it hasn't served a real family. Hosting runs on demand. |
| "Used by N families" / any user count | Zero. Legal partner sign-off is an absolute blocker. |
| "Provides legal advice" | It provides legal *information* and says so in every answer. The distinction is legally meaningful. |
| "99% accurate" / any invented accuracy figure | You never measured accuracy. You measured routing, grounding and refusal behaviour. |
| "Trained a model" / "fine-tuned" | You didn't. Retrieval, routing and validation only. |
| "Real-time" | ~3s per answer, ~15s cold start. Just say that; it's fine. |

**One number to handle carefully.** The intent classifier scored **22/22** with
zero misroutes — but **14** of those 22 cases are few-shot examples inside the
classifier's own prompt, so scoring them measures recall of the prompt, not
generalisation. On a held-out set it scored 9/10. **Volunteer this before
you're asked.** Raising it yourself reads as rigour; having it extracted from
you reads as padding. If you'd rather not explain it in a 30-second skim, put
"zero misroutes on a held-out intent set" on the resume and keep 22/22 for the
conversation.

---

## 6. Where every number comes from

| Claim | Source |
|---|---|
| 2,759 lines across 9 application modules | `cat $(ls *.py \| grep -v ^test_) \| wc -l`, 27 Dec 2026 |
| 900 lines across 6 test suites | `wc -l test_*.py` |
| 101 assertions passing | printed PASS lines: `test_gate` 13, `test_classify` 5, `test_ratelimit` 12, `test_whatsapp` 16, `test_meta` 27, `test_server` 28. Measured 27 Dec 2026, all six suites green. `test_classify` contributes only its offline keyword cases; the billed LLM matrix is opt-in behind `LIVE_CLASSIFIER=1` and is not counted here. |
| 9/10 on the held-out intent set | `NOTES_engineering_log.md:687` — a *separate* set from the 22, not a subset |
| Peak RSS 126 MB | `DEPLOY_RENDER.md:6` |
| 31 chunks, 10 corpus files, ~14,100 words | `chunk_manifest.json`, `knowledge_base/` |
| Repealed chunk rank #1 at 0.786 | `CLAUDE.md` → Measured results |
| Weather 0.653 vs real question 0.598 | same |
| Fabricated contacts 3 of 6 → 0 | `TASK1_ANSWERS.md` (before) vs `TASK_A_ANSWERS.md` (after) |
| Answer length 165–268 → 87–144 words | same pair |
| 22/22 intent routing | `CLAUDE.md` → Measured results; see the caveat in §5 |
| 8/8 pipeline cases | `CLAUDE.md` → Measured results (re-runnable: `py -3.14 query.py --test`) |
| Two concurrency bugs, duplicate case ID, dead reply thread | `tracker.py:44-56` — the failure mode is written out in the comment above `_write_lock` |
| ONNX 128-token window, margin 0.048 → 0.006 | `ingest.embedder()` docstring; `DEPLOY_RENDER.md` |

---

## 7. Supporting material you already have

If a recruiter or interviewer asks to see more:

- `PROJECT_EXPLAINED.md` — the full technical explainer (7,400 words)
- `demo.html` — self-contained static replay of the recorded runs, no server
  needed; can go on free static hosting permanently
- `share_demo.bat` — live demo plus a public link, when you're there to run it
- `Factory_Accident_Support_Bot.pptx` — 10-slide deck
- `LEGAL_PARTNER_CHECKLIST.md` — what a lawyer must sign off, which is itself
  evidence you understood the limits of what you built

---

## 8. What would most strengthen this entry next

Not resume work, but worth knowing:

- **A public URL that survives your laptop being shut.** Right now the live
  demo needs you present. The measured blocker is PyTorch not fitting a free
  tier, not memory (peak RSS 126 MB) — so precomputing the 31 corpus vectors
  locally and shipping only a query-time encoder is a plausible path to free
  always-on hosting. It changes the retrieval path, so it would need measuring
  against the known baseline before you could trust it.
- **The WhatsApp end-to-end milestone.** The credentials are configured and the
  adapter is tested; the gap is a callback URL and a possibly-expired token.
  "Delivered over WhatsApp to a real handset" would be a stronger line than
  anything currently in §1.
