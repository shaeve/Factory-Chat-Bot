# Requirements vs. plan vs. what exists

Three documents, compared against the working system as of **20 August 2026**.

| | Document | What it is |
|---|---|---|
| **A** | `Chatbot Factory Workers Safety.pdf` | The original brief. What the product should eventually be. |
| **B** | `factory_safety_bot_pipeline.md` | A 4-day build plan cut down from A. What to build first. |
| **C** | This repository | What actually runs today. |

Short version: **C is far deeper than B on safety and correctness, and far thinner
than B on delivery surfaces.** Nothing reaches a real family yet, by design and by
blocker.

---

## The finding that reframes the brief

Document A names the legal sources the bot should draw on:

> Factories Act, 1948 / OSHWC Code 2026 — Employees' Compensation Act — IPC
> sections for negligence / FIR filing procedures

**Three of those four are no longer law, and the fourth is misnamed.**

| Named in the brief | Actual position |
|---|---|
| Factories Act, 1948 | **Repealed** 21 Nov 2025 |
| Employees' Compensation Act | **Repealed** 21 Nov 2025 — replaced by Code on Social Security 2020, Ch. VII |
| IPC sections for negligence | **Replaced** by Bharatiya Nyaya Sanhita 2023; FIR procedure now BNSS 2023 |
| "OSHWC Code 2026" | The Code is **Act 37 of 2020**, not 2026 |

The brief also never mentions **s.194 BNSS** — the inquest and post-mortem
provision that governs a factory death, and the most time-critical thing a
grieving family needs to be told in the first hours.

A build that had followed A literally would have produced a bot citing repealed
statutes, fluently and with confidence, to people in a legal crisis. That is the
exact failure A itself names as the biggest risk:

> The agent must never give confident wrong legal advice.

Everything below follows from taking that sentence seriously enough to audit the
sources before writing retrieval code.

---

## Feature-by-feature

Legend: **✅ done** · **🔶 partial** · **🔴 not built** · **⛔ blocked externally**

### Knowledge base and correctness

| Requirement (A) | Plan (B) | Status | Notes |
|---|---|---|---|
| Curated legal knowledge base | Day 1 — chunk, embed, store | ✅ **Exceeded** | 28 chunks rebuilt from gazette texts. Every source audited against its original before use. |
| RAG over legal documents | ChromaDB + `all-MiniLM-L6-v2` | ✅ | As specified. Index rebuilds from source so a chunk deleted for a safety reason actually leaves the index. |
| — | Retrieval confidence gate as "single most important safety mechanism" | 🔶 **Superseded** | Built, measured, found **insufficient**. See below. |
| — | — | ✅ **Beyond both** | Metadata gates (7 rules) filter on legal status *before* similarity. |
| — | — | ✅ **Beyond both** | Deterministic output validator between the model and the user. Not in A or B. |
| Punjab Labour Dept, DLSA, union contacts | Day 1 | 🔶 | DLSA Ludhiana verified and in use. Union and Labour Dept contacts not yet phoned, so withheld by rule. |
| PPCB complaint filing | — | 🔴 | Out of scope for the pilot flow. |

**Why the confidence gate was superseded.** B calls the similarity threshold the
single most important safety mechanism. Measurement disagreed:

- An off-topic question ("what is the weather in Ludhiana") scored **0.653** —
  higher than three legitimate questions, including "how much exactly will we
  get" at **0.598**. The bands are inverted, so no threshold satisfies both.
- The repealed Factories Act chunk retrieved at **rank #1, 0.786** — the highest
  score in the whole suite. A confidence gate passes it happily, because it is
  genuinely the most relevant text. It is simply no longer law.

So the threshold was demoted to a floor against nonsense, and two mechanisms it
cannot provide were built instead: metadata filtering before similarity, and a
validator after generation.

### Conversation flows

| Flow (A) | Plan (B) | Status |
|---|---|---|
| "My husband died in a factory accident" → rights → FIR status → calculator → legal aid | The one flow to build | 🔶 Rights explainer and legal aid referral ✅. Calculator **deliberately off** (see blockers). FIR *status* checking not built. |
| "The owner offered us money to sign a paper" | Day 3, hardcoded | ✅ **Exceeded** — keyword pre-empt runs offline before any network call, then pre-approved text lifted byte-for-byte from a reviewed file. Never reaches the model. |
| "The factory has no FIR yet" → police escalation | Stub to handoff | ✅ Built and answering from **s.173(4) BNSS**, not the repealed CrPC section the source material cited. |
| "We don't know what gas killed him" → RTI → PPCB | Stub to handoff | 🔴 Not built. |
| — | — | ✅ **Beyond both** — post-mortem/inquest flow (s.194 BNSS), the most time-critical case, absent from A entirely. |

### Delivery surfaces

| Requirement (A) | Plan (B) | Status |
|---|---|---|
| WhatsApp Business API | Day 2 | 🔶 **Built, unconfigured.** Webhook, signature verification, retry, rate limiting, message splitting — all built and tested. Blocked only on a **free Meta app signup that was never completed**: `.env` has no `WHATSAPP_*` values at all, so `meta_whatsapp.py` has never run with credentials. Twilio is a separate, genuine dead end (below), but it is the fallback, not the working path. |
| Voice-first, Hindi/Punjabi/English | Day 2, Bhashini ASR + TTS | 🔴 Not built. Speech-to-text is available on the existing Groq key (Whisper) and would cover input. **Output stays blocked deliberately** — see below. |
| Simple web link alternative | Not in B | ✅ **Beyond both** — web chat client on the same pipeline, with the provenance trail shown beside each answer. |
| Case tracker + case ID | Day 3, SQLite | ✅ **Built.** `tracker.py`, two tables as specified. A case ID (`LDH-1001`) is issued on the first message and returned in the reply. Every turn logs the intent label, route, validator outcome and the `chunk_id`s used — the provenance a legal partner grades at sign-off. `case_status` still routes to handoff by design; the tracker is the record, not yet a lookup feature. |
| SMS/WhatsApp status updates | Day 3 | 🔴 Not built. |
| Document generation (RTI, complaints, notices, FIR draft) | Day 3, one RTI template | 🔴 Not built — and I would argue against it before a lawyer is involved. A generated document a family actually *files* is a larger liability step than a generated answer, and the current validator does not cover it. |
| Deploy to Render/Railway | Day 4 | 🔴 Runs locally. |

### The "agentic" behaviours A asks for

| Behaviour (A) | Status |
|---|---|
| Flags manipulation — detects settlement pressure, responds protectively | ✅ Two independent layers: an offline keyword list, then a classifier. Zero misroutes across 22 test cases. |
| Connects to real humans when the situation exceeds the AI | ✅ Every uncertain path ends in the same verified legal-aid contact. |
| Reasons about the specific situation (registered? contracted work?) | 🔶 Handles the contractor/thekedar case via s.85. Does not yet ask clarifying questions. |
| Escalates proactively — 48-hour FIR nudge | 🔴 Not built. B explicitly deferred this. |

### Testing and sign-off

| Requirement | Status |
|---|---|
| Full test pass, incl. deliberately out-of-scope questions (B, Day 4) | ✅ 8/8 pipeline cases; 22/22 intent routing, zero misroutes; out-of-scope never reaches retrieval or the model. |
| Tests in Hindi and Punjabi (B, Day 4) | 🔴 English only. Keyword list has Devanagari and Gurmukhi entries, unreviewed by a native speaker. |
| Legal partner sanity-checks 15–20 transcripts (A and B) | ⛔ **Not done. The hard prerequisite before anything reaches a real family.** |

---

## What exists that neither document asked for

These came out of measurement, not the brief.

1. **A source audit before any code.** Two of five collected sources were
   repealed law; one was a 2-page FAQ, not the Act, which omitted factory
   workers from its coverage list; one was a law-firm blog citing five repealed
   sections.
2. **Metadata gating before similarity.** Legal status, source type, sphere and
   per-fact verification decide what the model may see — evaluated before any
   score is considered.
3. **A deterministic output validator.** Contact details never come from the
   model; every figure and section citation must appear verbatim in the
   retrieved law. Fabricated contacts went from 3-of-6 answers to zero.
4. **Provenance on every answer.** Route, chunks, scores and rules fired, so a
   reviewer grades sources rather than prose.
5. **A refusal log.** Every refusal recorded as evidence of a gap in the corpus.
6. **A shared LLM transport.** Rate limiting, retry and typed failures for both
   the answer model and the classifier — added after the classifier was found
   failing silently and intermittently.

---

## Blocked, and why it stays blocked

| Item | Blocker |
|---|---|
| **Compensation calculator** | The Code sets the death formula as 50% of monthly wages × an age factor, but delegates **both** the minimum amount (s.76(1)(a)) and the wage ceiling (s.76(3)) to Central Government notifications that are not in the Act. Until located, the bot explains the method and refuses to state a total. Enforced in code. |
| **Citing the settlement provision** | The old blanket protection was repealed. The Code protects families by a different mechanism (likely s.89 with s.74(7)). A lawyer must confirm before the bot cites anything. |
| **Answers in Hindi/Punjabi** | The validator checks the *English* answer. Machine-translating it would put unchecked text in front of a family — a mistranslated deadline or figure would bypass every safety layer built. Needs a translator a lawyer trusts. |
| **WhatsApp delivery** | **Meta app not yet created — free, no payment involved.** `.env` contains no `WHATSAPP_*` values, so the Meta adapter has never run with credentials. See the correction below. |
| **Anything reaching a real family** | Legal partner sign-off on the knowledge base and the settlement wording. |

---

## Correction — WhatsApp was never blocked on money

An earlier version of this document said WhatsApp delivery was "unblocked by a
paid upgrade, nothing else." **That was wrong**, and it is the kind of wrong
that stops work for the wrong reason.

The Twilio half of the diagnosis is correct and is kept below as a recorded
dead end. The inference drawn from it was not: Twilio is the *fallback*
transport. `meta_whatsapp.py` is the working one — `.env.example` has said so
all along — and it has **never run with credentials**, because `.env` contained
no `WHATSAPP_*` keys at all. Not empty ones. Absent.

| | Twilio (fallback) | Meta Cloud API (the working path) |
|---|---|---|
| Free-form text on a trial/free tier | **No** — error 21654, templates only | **Yes**, inside the 24-hour service window |
| Cost for user-initiated conversations | Metered | **Free, and uncapped since Nov 2024** |
| Setup | Paid upgrade to send freely | Free signup; test number allows 5 verified recipients |

So the blocker is a **free signup that was not completed**, not a payment. The
four keys are now present and empty in `.env`; filling them is the whole
remaining step.

### The token expiry trap

The access token on Meta's **API Setup** page **expires in 24 hours.** It will
work the day it is generated and fail silently the next morning — which, for
anything demoed on a fixed date, is the worst possible failure shape.

For a demo, generate a **System User token** instead:

1. `business.facebook.com` → **Business Settings** → **Users** → **System Users**
2. **Add**, then **Generate token**, and select the app
3. Tick **both** `whatsapp_business_messaging` **and**
   `whatsapp_business_management`
4. Set expiry to **Never**

`.env` now carries this warning inline at the `WHATSAPP_ACCESS_TOKEN` line,
rather than only in `.env.example` where it was easy to miss.

---

## Honest scorecard

**Ahead of plan:** knowledge base rigour, retrieval safety, output validation,
intent routing, provenance, test coverage. The parts A calls "the biggest risk to
get right".

**Behind plan:** every delivery surface except the web client. No voice, no case
tracker, no document generation, no deployment, no Hindi or Punjabi, no legal
review.

**Deliberately not built:** document generation and translated legal answers.
Both are larger liability steps than the current validator covers, and both
should wait for the legal partner rather than the next sprint.

B's own closing line is the fair summary of where this landed:

> Shipping one flow that's genuinely safe and grounded beats five flows that
> might mislead someone in a legal crisis.

One flow is genuinely safe and grounded. Four are not built.
