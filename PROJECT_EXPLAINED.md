# The project, explained from the ground up

A complete walkthrough of the factory-accident support bot: what it is, why
every piece exists, what was measured, and what is deliberately not built.

Written to be read top to bottom by someone who has not seen the code. Part 1
assumes no background at all. By Part 9 you should be able to defend any
design decision in it.

---

## Contents

1. [The one-paragraph version](#1-the-one-paragraph-version)
2. [The problem this solves](#2-the-problem-this-solves)
3. [Foundations — every concept, from scratch](#3-foundations--every-concept-from-scratch)
4. [The governing rule](#4-the-governing-rule)
5. [The source audit — the finding that reframed everything](#5-the-source-audit--the-finding-that-reframed-everything)
6. [The pipeline, stage by stage](#6-the-pipeline-stage-by-stage)
7. [Every file and what it does](#7-every-file-and-what-it-does)
8. [The three safety layers in detail](#8-the-three-safety-layers-in-detail)
9. [The measurements — the evidence base](#9-the-measurements--the-evidence-base)
10. [Bugs found, and what each one taught](#10-bugs-found-and-what-each-one-taught)
11. [What is blocked, and why it stays blocked](#11-what-is-blocked-and-why-it-stays-blocked)
12. [Deployment](#12-deployment)
13. [Likely interview questions, with answers](#13-likely-interview-questions-with-answers)
14. [Glossary](#14-glossary)

---

## 1. The one-paragraph version

This is a WhatsApp assistant for families of workers killed in factory
accidents in Ludhiana, Punjab. A widow sends a message in plain language —
"my husband died in a factory accident, what are we owed?" — and it answers
using **only** a small, hand-verified library of current Indian law, citing
which law it used. When it is not certain, it refuses and gives her the phone
number of free legal aid. Most of the engineering is not the answering. It is
the machinery that stops the system answering when it should not, because a
confidently wrong answer to someone in a legal crisis is worse than no answer,
and a language model asked nicely to be careful is not careful enough.

---

## 2. The problem this solves

### The human situation

A factory worker dies. In the first 48 hours his family faces decisions that
permanently shape the rest of the case, usually with no idea the decisions
exist:

- **The post-mortem.** If the body is released without one, the medical
  evidence is gone permanently. Compensation and criminal liability both
  later turn on that report. This expires within *hours*.
- **The FIR.** If the police refuse to register one, there is a legal route
  to escalate — but only if you know it exists.
- **The settlement.** Someone from the factory arrives with cash and a paper.
  Signing it can be read as accepting the money as "full and final" and
  giving up the right to claim anything more. The lawful entitlement is
  usually far larger than the first offer.

Each of these is time-critical, and the people facing them are grieving, often
cannot read the paper being put in front of them, and have nobody to ask at
2am.

### Why a chatbot is a plausible answer

WhatsApp is already on the phone. It needs no app install, no literacy in
English, no office hours. The information needed in the first 48 hours is
narrow and mostly statutory — it is the same handful of facts every time.

### Why a chatbot is also dangerous here

A general-purpose language model will answer a legal question fluently and
confidently whether or not it knows the answer. In this domain that is not a
quality problem, it is a harm:

- Telling a family the wrong compensation figure makes them reject a
  reasonable offer, or accept a bad one.
- Citing a repealed law sends them to argue a position that no longer exists.
- Inventing a helpline number sends a grieving widow to dial nothing.

That last one is not hypothetical. **It happened in testing** — see §10.

So the project is best understood as: a narrow, verified knowledge base, plus
several independent mechanisms that each refuse on their own, wrapped around a
model that is never trusted.

---

## 3. Foundations — every concept, from scratch

Skip this section if these are familiar. Nothing later depends on reading it
twice.

### 3.1 What a large language model (LLM) is

A program that, given some text, predicts plausible continuing text. Trained
on enormous amounts of writing. It is extremely good at *sounding* right and
has no mechanism that distinguishes "I know this" from "this is the shape an
answer usually takes". It does not look anything up unless you make it.

The model used here for answers is **`openai/gpt-oss-120b`**, run through
**Groq** (a company that runs other people's open models very fast). A second,
smaller model, **`openai/gpt-oss-20b`**, does the classification job in §8.3.

### 3.2 Why you cannot just ask the model about Indian labour law

Three reasons:

1. **It may be out of date.** Indian labour law changed substantially in
   2023–2025. A model trained before that will answer with the old law,
   confidently.
2. **It cannot cite.** It cannot tell you which provision it used, so nobody
   can check it.
3. **It fills gaps.** Where it does not know, it produces something
   plausible rather than stopping.

### 3.3 What RAG is

**RAG** = Retrieval-Augmented Generation. The idea is three steps:

1. **Retrieve** — find the passages in *your own* document collection that
   are most relevant to the question.
2. **Augment** — paste those passages into the prompt you send the model,
   with an instruction like "answer only from this".
3. **Generate** — let the model write the answer.

The model stops being a source of facts and becomes a *rewriter*: it turns
retrieved statute into plain language. That is a job it is genuinely good at,
and one where mistakes are checkable, because you know exactly what text it
was given.

### 3.4 What an embedding is

To "find relevant passages", a computer needs a notion of meaning.

An **embedding model** turns a piece of text into a list of numbers — here,
384 of them — called a **vector**. The model is trained so that texts with
similar meaning get similar vectors. "The police will not write the FIR" and
"the thana refuses to register a complaint" land close together even though
they share almost no words.

The embedding model here is **`all-MiniLM-L6-v2`**, a small, fast, widely-used
model that runs locally on the server — no API call, no cost per query.

### 3.5 What "similarity" and "distance" mean

Two vectors can be compared. Think of each as an arrow from the origin. The
**cosine similarity** is a number from −1 to 1 describing how closely two
arrows point in the same direction. 1 means identical direction, 0 means
unrelated.

The database actually returns a **distance** (smaller = more similar). Because
this embedding model produces unit-length vectors, distance converts to cosine
similarity with:

```python
similarity = 1.0 - distance / 2.0
```

That line is in `query.py`. Every score quoted in this document is a cosine
similarity produced that way.

**Critical caveat:** these numbers are only comparable *within one embedding
model*. The same question scores 0.776 under one encoder and 0.545 under
another. Scores do not transfer. This matters enormously later (§12).

### 3.6 What a vector store is

A database that holds vectors and can answer "give me the 5 stored items whose
vectors are closest to this one". Here it is **ChromaDB**, stored on disk in a
folder called `chroma/`.

The store holds not just vectors but, for each one, the original text and a
block of **metadata** — which is where almost all the safety lives.

### 3.7 What a chunk is

You do not embed a whole document. A 20-page Act embedded as one vector would
be a blur. You split it into **chunks** — here, one chunk per legal topic,
marked up in the source file like this:

```markdown
## chunk: s76_funeral_expenses
```

The corpus has **31 chunks**. Each carries its own metadata and is retrieved
independently.

### 3.8 What a webhook is

WhatsApp cannot push a message into a program directly. Instead:

1. You run a web server at a public address.
2. You tell Meta (WhatsApp's owner) that address.
3. When someone messages your WhatsApp number, Meta sends an HTTP POST
   request to your address containing the message.

That receiving endpoint is a **webhook**. Here it is `POST /meta`, in
`server.py`. The server replies to the family by making its own HTTP request
back to Meta's API.

### 3.9 What the 24-hour service window is

Meta's rules: when a person messages your business number first, you may reply
freely for 24 hours, at no cost and with no pre-approved template. Outside that
window you may only send pre-written "template" messages, and they cost money.

This bot **only ever replies**. It never starts a conversation. That is both a
cost decision and a design one — it is a service a family reaches for, not one
that messages them.

---

## 4. The governing rule

> **In a legal crisis, a confidently wrong answer is worse than no answer.**

Everything below follows from taking that sentence literally. Three
consequences worth stating, because they are what makes this project unusual:

1. **Refusing is a success state, not a failure.** The handoff message — "I
   don't have reliable information on this specific point — let me connect you
   with free legal aid" — is a correct output. Refusals are logged to
   `refusals.jsonl` as evidence that the knowledge base has a gap, not as
   errors.

2. **Prompt instructions are not safety mechanisms.** Telling the model "do
   not state a rupee figure" works most of the time. Most of the time is the
   worst possible reliability profile: good enough to pass a demo, not good
   enough to trust. Measured rate of compliance failure: **1 in 3** (§10).

3. **The gate controls what the model sees, and what reaches the user — never
   what the model chooses to do.** There is a filter before generation and a
   filter after it. Neither asks the model to cooperate.

---

## 5. The source audit — the finding that reframed everything

Before any code, the collected legal sources were checked against their
originals. The original project brief named four sources. **Three were no
longer law, and the fourth was misnamed:**

| Named in the brief | Actual position |
|---|---|
| Factories Act, 1948 | **Repealed** 21 Nov 2025 |
| Employees' Compensation Act, 1923 | **Repealed** 21 Nov 2025 — replaced by Code on Social Security, 2020, Ch. VII |
| IPC sections for negligence | **Replaced** by Bharatiya Nyaya Sanhita, 2023; FIR procedure now BNSS, 2023 |
| "OSHWC Code 2026" | The Code is **Act 37 of 2020**, not 2026 |

Two further problems in the collected material:

- One "source" was a 2-page government FAQ, not the Act, and its coverage list
  **omitted factory workers**.
- One was a law-firm blog post citing five provisions, **all five repealed**
  (it cited s.154(3) CrPC for police refusal; the live provision is
  **s.173(4) BNSS**).

And a gap: the brief never mentions **s.194 BNSS** — the inquest and
post-mortem provision that actually governs a factory death, and the most
time-critical thing anyone can tell a family in the first hours.

**Why this is the most important section in this document:** a build that had
followed the brief literally would have produced a bot citing repealed statutes
fluently and confidently to people in a legal crisis — the exact failure the
brief itself named as the biggest risk. Everything in §8 exists because of what
this audit found.

### What the corpus actually contains now

Ten files in `knowledge_base/`, six of which are indexed:

| File | Content | Indexed? |
|---|---|---|
| `01_compensation_ss_code_2020.md` | Code on Social Security 2020, Ch. VII — compensation, the s.76 formula, s.78 wages, s.82 limitation, s.85 contractor, s.89 settlements | yes (13 chunks) |
| `02_fir_bnss_2023.md` | BNSS 2023 — s.173 FIR, s.173(4) escalation, s.194 inquest/post-mortem; BNS offence sections | yes (8 chunks) |
| `03_esi_fork_and_settlement.md` | Design doc + the pre-approved settlement message | **no** (`index: false`) |
| `04_contacts_ludhiana.md` | Phone numbers and addresses | **no** (`index: false`) |
| `05_employer_duties_oshwc.md` | OSHWC Code 2020 s.6, s.10; which law applies now | yes (4 chunks) |
| `06_factories_act_repealed.md` | The repealed Factories Act redirect | yes (1 chunk, `status: repealed`) |
| `07_oshwc_central_rules.md` | Central Rules r.7, FORM-XI | yes (2 chunks, `sphere: central`) |
| `08_intent_classification.md` | Spec for the routing layer | **no** (`index: false`) |
| `09_output_validation.md` | Spec for the output validator | **no** (`index: false`) |
| `10_esi_or_compensation.md` | ESI vs Chapter VII — which route applies | yes (3 chunks) |

Totals: **31 chunks**, 30 `in_force` + 1 `repealed`, 2 flagged
`UNVERIFIED_BLOCKER`.

---

## 6. The pipeline, stage by stage

```
incoming WhatsApp message
   │
   ├─1─ settlement keyword check        (offline, no network)
   │       └─ hit ──> fixed pre-approved text ──> SEND. No RAG, no model.
   │
   ├─2─ intent classifier               (small LLM, one cheap call)
   │       ├─ out_of_scope ──> handoff. Retrieval and answer model never run.
   │       └─ case_status  ──> handoff stub.
   │
   ├─3─ retrieval                       (ChromaDB, top 5 chunks + scores)
   │
   ├─4─ metadata gates                  (apply_filters — legal status, BEFORE similarity)
   │
   ├─5─ similarity threshold            (a floor against nonsense, not a relevance gate)
   │
   ├─6─ answer model                    (gpt-oss-120b, prompt built from survivors only)
   │
   ├─7─ output validator                (deterministic, no LLM — what reaches the USER)
   │
   ├─8─ append verified contact         (string concatenation, never from the model)
   │
   └──> SEND, and log provenance to the case tracker
```

**The order is the design.** Three things about it are deliberate and worth
being able to explain:

- **Keyword before classifier.** The classifier is a network call that can time
  out, rate-limit, or return junk. The keyword check cannot. Settlement
  pressure is the one intent where a miss is unrecoverable — a signature
  cannot be un-signed — so it gets a path that does not depend on the network
  being up.

- **Metadata gates before the similarity threshold.** A chunk of repealed law
  is often *genuinely the most relevant text* for a question about that law. A
  relevance score will rank it first, correctly. Only metadata knows it is no
  longer law. So legal status is checked before any score is considered.
  Measured: the repealed Factories Act chunk retrieved at **rank #1, 0.786** —
  the highest score in the entire test suite — and was dropped anyway.

- **Validator after generation.** The pre-generation gate controls what the
  model *sees*. The validator controls what reaches the *user*. Neither relies
  on the model obeying an instruction.

### Why there is no conversation history

Each message is answered on its own, with no memory of previous turns. **This
is a safety decision, not a missing feature.** The whole design rests on the
model seeing nothing but retrieved, verified law. Feeding earlier turns back in
would put unverified text into the context the answer is built from — including
the family's own guesses about their case, and anything a stranger forwarded
them.

The one thing that *is* remembered is which WhatsApp message IDs have been
handled, so a redelivery cannot produce a second answer.

---

## 7. Every file and what it does

### The pipeline

| File | Role |
|---|---|
| `config.py` | Loads `.env`. One source of truth for credentials **and** for the two writable paths (`CHROMA_PATH`, `CASES_DB_PATH`). |
| `ingest.py` | Reads `knowledge_base/`, splits into chunks, attaches metadata, enforces the vocabularies, writes to ChromaDB. Also holds `apply_filters` — the gate rules — and `embedder()`. |
| `classify.py` | Intent routing: offline keyword layer, then the LLM classifier. |
| `query.py` | Retrieval, prompt assembly, the output validator, and the CLI. Exposes `resolve()`, which runs the whole pipeline and returns an `Answer`. |
| `groq_client.py` | One shared transport to Groq: rate limiting, retry, typed failure. |
| `server.py` | FastAPI app — web chat at `/`, `POST /meta` (WhatsApp), `POST /whatsapp` (Twilio), `/health`. |
| `meta_whatsapp.py` | Meta Cloud API transport — signature verification, handshake, message extraction, sending, splitting. |
| `whatsapp.py` | Twilio transport. Fallback only; a trial account cannot send free-form text at all. |
| `tracker.py` | SQLite case tracker — issues case IDs, logs provenance per turn. |

### Supporting

| File | Role |
|---|---|
| `knowledge_base/*.md` | The corpus. Verified legal text with YAML frontmatter. |
| `settlement_keywords.txt` | Trigger phrases, one per line, English / romanized / Devanagari / Gurmukhi. Editable without touching code. |
| `chat.html` | Web chat demo, showing provenance beside each answer. |
| `demo.html` | Static replay of the recorded runs. Opens with no server and no key, so the trace survives a dead laptop or a dead API quota. |
| `metadata_schema.md` | Field definitions and the seven gate rules, in prose. |
| `run_demo.bat` | Double-click launcher. Probes for the interpreter that actually has `chromadb`, starts the server on 8010, opens the browser once `/health` answers. Exposes nothing. |
| `share_demo.bat` | The same, plus an ngrok tunnel, and it prints the public https link. Separate from `run_demo.bat` on purpose: putting the laptop on the public internet should be a deliberate second double-click, not a side effect of the first. Seven pre-flight checks run before anything starts. |
| `build_deck.js` | Generates `Factory_Accident_Support_Bot.pptx`, the 10-slide deck. |
| `requirements.txt`, `render.yaml`, `.python-version` | Deployment. |
| `test_*.py` | Six test files. No pytest — each prints PASS/FAIL per check and exits non-zero. The live classifier matrix is opt-in behind `LIVE_CLASSIFIER=1`, because those calls are billed. |

### The `Answer` object

`query.resolve()` returns a small dataclass rather than a string:

```python
@dataclass
class Answer:
    text: str          # what to send
    route: str         # which path produced it
    chunks: list       # chunk_ids with scores
    labels: list       # citation labels
    rules: list        # every gate rule that fired
```

Provenance travels **with** the answer rather than being printed as a side
effect, so a transport cannot ship an answer while dropping the record of which
law produced it. This is what makes a legal reviewer's job tractable: they
grade *sources*, not prose.

---

## 8. The three safety layers in detail

### 8.1 Layer one — metadata gates (before generation)

Every chunk carries metadata. The important fields:

| Field | Values | What it is for |
|---|---|---|
| `status` | `in_force` · `repealed` · `draft` · `design_doc` · `unknown` | **The primary safety filter.** |
| `source_type` | `primary` · `secondary` · `directory` · `derived` | Whether this chunk may support a section citation. |
| `sphere` | `national` · `central` · `state` | Central Rules are not Punjab Rules. |
| `verification` | `verified_primary` … `UNVERIFIED_BLOCKER` | Per-fact confidence. |
| `review_required` | bool | A lawyer must sign this off. |
| `index` | bool | `false` = design doc, never embedded. |
| `citation_label` | str | **The exact string the bot may cite.** Never model-generated. |

The seven rules from `metadata_schema.md`:

```
RULE 1  Repealed law is never operative advice.      DROP status == 'repealed'
RULE 2  Design docs never reach the model.           DROP index == false
RULE 3  Citations require primary sources.           suppress if any chunk is secondary
RULE 4  Blockers cannot produce numbers.             suppress figures if any chunk is a blocker
RULE 5  Sphere must match.                           DROP sphere == 'central' for a Ludhiana query
RULE 6  Contacts are never generated.                withhold source_type == 'directory'
RULE 7  THEN, and only then, the similarity threshold.
```

Rules 1, 2 and 5 are hard drops in `apply_filters()`. Rules 3 and 4 are
computed by `answer_constraints()` into two booleans — `may_cite_sections`,
`may_state_figures` — which rewrite the system prompt. Rule 6 is applied in
`query.py`. Rule 7 is the `MIN_SIMILARITY` check.

**Why `source_type` matters independently of `status`:** the FIR blog post was
current-ish in substance but was a secondary source and got five section
numbers wrong. Secondary sources must never be the basis of a citation, even
when they are current.

### 8.2 Layer two — the output validator (after generation)

Deterministic. No LLM. Runs on the raw generation **before** the contact block
is appended — otherwise the verified DLSA phone number would trip its own
first check. Any failure means: do not send; send the handoff instead.

| Check | Rejects | Why |
|---|---|---|
| **1 — contact details** | any email, URL, or 7+ digit run | The model fabricated contacts in 3 of 6 answers. |
| **3 — citations grounded** | any `Section N` / Act name not present in the retrieved context | Catches invented provisions. |
| **2 — figures grounded** | any numeral not appearing verbatim in the retrieved context | Catches computed and invented figures. |
| **4 — log the refusal** | — | A refusal is a signal that the corpus has a gap. |

Three things worth understanding here:

**Check 3 runs before Check 2 on purpose.** An invented "Section 999" fails
both — 999 is also an ungrounded number. Reporting it as a *citation* failure
rather than a *figure* failure keeps the refusal log diagnostic. A log that
names the wrong cause sends the next person to fix the wrong thing.

**Check 2 is why the compensation calculator stays off.** A figure the model
arrived at by multiplying will not appear verbatim anywhere in the context, so
it fails automatically — without the validator needing to know anything about
compensation law. Correctly *quoted* figures (₹15,000 funeral expenses, which
is written into the Code) pass. This replaced a blunter rule that suppressed
all figures whenever any chunk was a blocker.

**Contacts are appended by code, never generated.** The system prompt used to
end with `Contact: [legal aid contact]`. A blank in a template is an invitation
to fill it in, and the model filled it in — with invented addresses. The
placeholder was deleted from the prompt entirely, and the code concatenates one
verified constant afterwards. **A contact string never passes through the
model's context on its way to the user. It cannot corrupt what it never
touches.**

### 8.3 Layer three — the intent classifier (before retrieval)

Six labels:

| Label | Route |
|---|---|
| `settlement_pressure` | **fixed** — pre-approved text, no RAG, no model |
| `body_postmortem` | rag — time-critical, answer fast and short |
| `fir_police` | rag |
| `death_case` | rag — the main flow |
| `case_status` | **handoff** stub |
| `out_of_scope` | **handoff** — retrieval and the answer model never run |

Precedence, in order: settlement beats everything (it is the only irreversible
harm); `body_postmortem` outranks the rest (its window is hours); if torn
between a real label and `out_of_scope`, pick the real label; if torn between
two real labels, pick the higher-priority one.

**The prompt explicitly states that `out_of_scope` is a correct and useful
answer, not a failure.** Models bias toward being helpful and will stretch a
message to fit a label otherwise.

**Two layers, deliberately.** The keyword layer reads
`settlement_keywords.txt` — **80 plain phrases** (54 Latin-script, 26
Devanagari/Gurmukhi), one per line, so a Punjabi speaker can extend it without
touching code. Latin-script terms match on word boundaries (so "sign" does not
fire inside "design"); Devanagari and Gurmukhi match anywhere. Over-triggering is the correct failure direction: a family that
gets the warning unnecessarily loses thirty seconds; a family that misses it
can lose their entire claim.

**What happens when the classifier is unreachable.** `classify.py` sets
`FALLBACK = DEATH` — not handoff. The reasoning, written at the line: retrieval
and the metadata gates refuse safely on their own, whereas a handoff on a
transport blip silences a family who asked a real question. Settlement pressure
is already covered above that line by the offline keyword check. *(Note: one
task spec asked for a handoff fallback instead. This is a considered
divergence, documented in the code — be ready to defend it either way.)*

The return value is `(label, route, how)`, where `how` records which layer
decided — `keyword:offering`, `classifier`, or `fallback:<reason>` — so a
reviewer auditing a transcript can tell them apart.

---

## 9. The measurements — the evidence base

These are the numbers to know. All retrieval scores were measured under
`sentence-transformers` and **do not transfer to another encoder**.

### 9.1 The two findings that are the argument of the project

**Finding 1 — a similarity threshold cannot tell scope.**

| Question | Score | Should |
|---|---|---|
| what does the Factories Act say | 0.669 | refuse |
| where is the bus stand in Ludhiana | 0.659 | refuse |
| **what is the weather in Ludhiana** | **0.653** | **refuse** |
| what was the cricket score last night | 0.636 | refuse |
| they took his body away | 0.641 | **answer** |
| he worked through a thekedar | 0.623 | **answer** |
| **how much money exactly** | **0.598** | **answer** |

Lowest must-answer 0.598; highest must-refuse 0.669. **The bands are
inverted.** No threshold satisfies both. Two standard rescues were tried and
were *worse*:

| statistic | min(answer) | max(refuse) | result |
|---|---|---|---|
| top similarity | 0.598 | 0.669 | overlaps |
| gap from corpus mean | 0.056 | 0.139 | overlaps |
| z-score | 1.72 | 2.85 | overlaps |

The weather question has the *highest z-score of anything tested* — it locks
onto one chunk mentioning "Ludhiana" and is uniformly unlike everything else,
which is exactly the shape of a confident match. And because the overlap is in
**rank order**, no rescaling of the distance fixes it.

Conclusion: the threshold was demoted to "a floor against nonsense, not a
relevance gate", and scope was given to a classifier. `MIN_SIMILARITY = 0.55`.

**Finding 2 — a confidence gate cannot tell "no good answer" from "an
excellent answer in a repealed statute".** The repealed Factories Act chunk
retrieved at **rank #1, similarity 0.786** — the strongest retrieval in the
whole suite. It is genuinely the most relevant text for that question. It is
simply no longer law. Only metadata filtering catches that, and RULE 1 dropped
it.

### 9.2 What the validator changed

| | Prompt rules only | With the validator |
|---|---|---|
| Fabricated contacts | **3 of 6 answers** | **0** |
| Rupee figure despite a prompt forbidding it | 1 in 3 | grounded figures allowed, computed ones blocked |

### 9.3 Suite results

| Suite | Result |
|---|---|
| Pipeline cases | **8/8** |
| Intent routing confusion matrix | **22/22**, zero misroutes |
| `test_gate.py` | **13/13** assertions |
| Answer length | 87–144 words, down from 165–268 |

Both zero-tolerance cells hold: no `settlement_pressure` input misclassified,
and no `out_of_scope` input given a real label.

**A methodological caveat worth raising yourself in an interview:** the spec
uses its **fourteen** few-shot examples from the classifier prompt as the
first fourteen entries of the test set — verified verbatim, so only **8 of the
22** cases are genuinely unseen. Scoring those measures recall of the prompt, not
generalisation. A separate held-out set was added for that reason; on it the
classifier scored 9/10, with the one miss being "is there any pension scheme
for widows in punjab" → `death_case` instead of `out_of_scope`. That was later
**not** fixed. Corrected 27 Dec 2026: an earlier draft of this document
claimed it had been fixed by adding negative examples. It has not been.
`NOTES_engineering_log.md:705` still lists it as outstanding ("the out_of_scope
boundary needs more held-out probes before launch, and probably a few more
negative examples in the prompt"), and `classify.py` contains no pension
example. The blast radius is small — it routes to RAG, retrieval finds nothing
about pensions, and the gate refuses safely, so it is a wrong handoff rather
than a wrong answer — but it is open, not closed.

### 9.4 Rate limits, measured rather than documented

| | Documented | Observed |
|---|---|---|
| Tokens per minute | 12,000 | **8,000** |
| Requests per day | 1,000 | 1,000 |

Verbatim from the 429 response: `Limit 8000, Used 7536, Requested 2648`. At
roughly 2,000 tokens per answer that is **3–4 answers per minute** — which is
why `groq_client.py` reserves budget *before* sending rather than recording it
after, and why the holding message ("One moment — I'm checking this against the
law") exists at all.

### 9.5 Memory

Peak RSS through seven retrievals: **126 MB**. Against Render's 512 MB free
tier that is 385 MB of headroom. **Memory was never the constraint** — which
matters, because it rules out the obvious reason for paying for a bigger box
and forces the real reason into the open (§12).

---

## 10. Bugs found, and what each one taught

These are the most interview-ready parts of the project, because each one is a
case of a measurement overturning an assumption.

1. **`upsert` never deletes.** A chunk removed from the corpus *for a safety
   reason* stayed retrievable in the index. `ingest.py` now deletes and
   rebuilds the collection every run. *Lesson: derived data must actually be
   derived.*

2. **The repealed-status tag was inert prose.** A chunk was tagged
   `status: repealed` inside the body text of a file whose frontmatter said
   `in_force`. `ingest.py` reads `status` and `sphere` from **document
   frontmatter only** — only `verification` has a per-chunk resolver. So the
   tag did nothing, and the repealed Factories Act chunk was being served as
   current law at rank #1. *Fixed in the knowledge base by splitting it into
   its own file with correct frontmatter — not by changing the code.* **Lesson:
   a safety rule that has only ever been exercised by its unit test is not
   known to work.**

3. **Reasoning tokens come out of `max_tokens`.** The classifier shipped with
   `max_tokens=20` for a five-token label. `gpt-oss` is a reasoning model: its
   reasoning tokens bill against the same budget and never appear in
   `content`. So it intermittently returned **200 OK with empty content**,
   failed silently into the fallback, and let out-of-scope questions reach the
   answer model — the exact failure the layer exists to prevent. Now 256, and
   empty content is a typed failure. *Lesson: silent success is worse than a
   loud error.*

4. **Fabricated contacts.** The first time the model ever generated text, it
   invented `freelegalaid@example.org` twice and a helpline `1800123 4567`
   once, across six answers — against a corpus whose contacts file opens with
   "nothing in this file should reach a user until a human has dialled it".
   *Lesson: a placeholder in a template is an invitation to fill it in.*

5. **Cloudflare rejects urllib's default User-Agent.** Groq sits behind
   Cloudflare, which returned `403 error code: 1010` before requests ever
   reached the API. Any explicit User-Agent passes. This was invisible for two
   days because no API key was set, so every run reported "key not set"
   instead. *Lesson: an error masked by another error is a long afternoon.*

6. **Delivery receipts arrive on the same webhook as messages.** They differ
   only in carrying `statuses` instead of `messages`. Answering one would make
   the bot reply to itself in a loop, since every outbound answer generates a
   receipt. `extract_messages` filters them, and there is a test.

7. **Similarity scores are embedder-specific.** Chroma's bundled ONNX build
   truncates far earlier than `sentence-transformers`. The same questions score
   0.24–0.55 there against 0.60–0.78. `MIN_SIMILARITY` is calibrated per
   embedder and does not transfer.

8. **An empty environment variable shadowed a real value in `.env`.**
   `GROQ_API_KEY=` in a shell silently disabled a working key. `config.load_env`
   now treats empty as absent. Relatedly: a stale `setx GROQ_API_KEY` beat a
   working key in `.env` and returned 401 from some shells and not others —
   `/health` now reports `key_source` so the mismatch is a one-line diagnosis.

9. **Two concurrency bugs in the case tracker.** Two *different* senders
   messaging simultaneously both read `COUNT(*)` as the same number, both built
   `LDH-1001`, and the second insert died on the UNIQUE constraint — taking the
   background thread with it, so that family **got no reply at all**. A second
   thread died on "database is locked". Fixed with a write lock, a
   `busy_timeout`, and a retry loop on ID allocation. *Found by a stress test,
   not by reasoning.*

10. **Reply ordering.** Background tasks ran concurrently, so one person
    sending two messages quickly could get answers out of order. This matters
    more here than in a normal chat app: **distressed people send several short
    messages in a row — that is the normal pattern, not an edge case.** Send
    "the owner is offering us money" then "what should we do", and out-of-order
    delivery lands the compensation answer *before* the settlement warning —
    the one message whose entire value is arriving first arrives second. Fixed
    with a per-sender lock; different senders still run in parallel.

11. **A misdiagnosed blocker.** The project documented WhatsApp delivery as
    blocked on a paid Twilio upgrade. The Twilio half was right — a trial
    account returns error 21654 and demands pre-approved templates, which a
    generated legal answer can never be. But Twilio is the *fallback*. Meta's
    Cloud API is the working path, it is free for user-initiated conversations,
    and it had simply never been configured — `.env` had no `WHATSAPP_*` keys
    at all. **The blocker was a free signup nobody had completed.** *Lesson:
    check which component the evidence actually indicts.*

12. **The ONNX window is 128 tokens, not 256.** The code's own docstring said
    256. Read off the model's `tokenizer.json`: `max_length: 128`. See §12.

---

## 11. What is blocked, and why it stays blocked

| Item | Blocker |
|---|---|
| **Compensation calculator** | s.76 sets the formula as 50% of monthly wages × an age factor, but delegates **both** the minimum amount (s.76(1)(a)) and the wage ceiling (s.76(3)) to Central Government notifications that are not in the Act. Until those are located, the bot explains the method and refuses to state a total. **Enforced in code by Check 2, not by asking the model.** |
| **Citing the settlement provision** | The old blanket protection (s.17 of the 1923 Act) was repealed; the Code protects families differently (likely s.89 read with s.74(7)). A lawyer must confirm before the bot cites anything, so the settlement message ships **uncited**. |
| **Answers in Hindi / Punjabi** | The validator checks the **English** answer. Machine-translating it afterwards would put unchecked text in front of a family, and a mistranslated deadline or figure would bypass every safety layer built. Voice *input* via Whisper would be safe; output is not. |
| **Document generation (RTI, notices)** | A generated document a family actually *files* is a larger liability step than a generated answer, and the validator does not cover it. |
| **Anything reaching a real family** | Legal partner sign-off on the knowledge base and the settlement wording. Non-negotiable. |

Note the shape of that list: these are not unfinished features. Each is a
deliberate refusal with a stated condition for unblocking. **"Deliberately not
built" is a different claim from "not built yet", and the difference is the
project.**

---

## 12. Deployment

### The decision, and how it was made

The plan was Render's free tier — 512 MB, no persistent disk. Memory fits
easily (126 MB peak). But 512 MB cannot hold PyTorch, so `embedder()` falls
back to ChromaDB's bundled ONNX model. The question was whether the safety gate
survives that.

It was measured, not assumed. In a virtual environment with `chromadb` but no
`sentence-transformers` — exactly the free-tier configuration — against an index
rebuilt by that same encoder:

| Case | sentence-transformers | ONNX |
|---|---|---|
| my husband died, what are we owed | 0.776 | 0.545 |
| **how much money will we get exactly** | 0.598 | **0.216** |
| police refusing to write the FIR | 0.746 | 0.491 |
| they took his body away | 0.720 | 0.443 |
| **cricket score last night** *(must refuse)* | 0.636 | **0.231** |
| bus stand in Ludhiana *(must refuse)* | 0.659 | 0.347 |

Under ONNX, "cricket score" (0.231) **outscores** the legitimate "how much
money will we get exactly?" (0.216).

Then the root cause, read off the model's own `tokenizer.json`:
**it truncates at 128 tokens, not the 256 the docstring claimed.**

| | |
|---|---|
| Chunks over the 128-token window | **28 of 31 (90%)** |
| Median chunk | 302 tokens |
| Longest chunk | 1162 tokens (**9.1×** the window) |
| Corpus never embedded | **66%** |

`s76_death_formula` — the chunk the flagship compensation question depends on —
is **14% visible**.

And the margin: across 20 plain-language in-scope questions, none was refused
by the 0.20 ONNX floor, but the lowest scored **0.2058** — a margin of
**+0.0058**. The `sentence-transformers` equivalent is 0.598 over 0.55, a
margin of **+0.048**, about **8× wider**.

**An honest point to raise before an interviewer does:** the stated stop
condition was "if no single value separates must-answer from must-refuse,
stop". Under ONNX, none does. But **none does under `sentence-transformers`
either** (0.598 vs 0.659) — which is the finding in §9.1 and the reason the
classifier exists. So "separation" condemns both encoders and is the wrong
decision criterion. The criterion that actually distinguishes them is *margin
above the floor*, and on that ONNX loses by a factor of eight.

Decision: **Render Standard, 2 GB / 1 CPU, $25/mo, with a 1 GB disk at
`/var/data`** — and `sentence-transformers` in `requirements.txt`.

### How it is configured

- **Both writable paths move onto the disk** via `CHROMA_PATH=/var/data/chroma`
  and `CASES_DB_PATH=/var/data/cases.db`. `config.py` defaults both to the
  project folder when unset, so local runs are unchanged.
- **`ingest.py` is deliberately NOT in the build command.** A build writes to
  the ephemeral filesystem, not the disk, so the index would vanish on the next
  restart — and rebuilding on every deploy re-embeds 31 chunks for no reason.
  It is run **once**, from Render's shell, so the index lands on the disk and
  is built by the same encoder that will query it.
- **`torch` is pinned to `2.13.0+cpu`** from the PyTorch CPU index. Plain
  `torch` on Linux resolves to the CUDA build — several GB of GPU libraries for
  a box with no GPU. The wheel
  `torch-2.13.0+cpu-cp314-cp314-manylinux_2_28_x86_64.whl` was confirmed to
  exist before pinning.
- **`ingest.py` announces its encoder** (`embedder -> SentenceTransformer...`)
  and writes a loud warning on the fallback. `embedder()` falls back
  *silently*, so a failed torch install would build the entire index with the
  128-token model and raise nothing. The only symptom would be a bot handing
  off more often than it should — which nobody would notice quickly.

### Current state

Repository: `github.com/shaeve/Factory-Chat-Bot`. `.env`, `chroma/`,
`cases.db` and `refusals.jsonl` are gitignored and verified absent from
history. `cases.db` holds WhatsApp numbers, so it was added to `.gitignore`
*before* `git init` — a first `git add .` would otherwise have committed
personal data.

The Render service itself has not been created yet; `DEPLOY_RENDER.md` holds
the click-by-click steps. The Meta webhook still points at the ngrok tunnel,
deliberately, so the working setup stays as a fallback until the deployment is
proven.

---

## 13. Likely interview questions, with answers

**Q: What does this project actually do?**
Answers legal questions from families of factory-accident victims over
WhatsApp, using only a hand-verified corpus of current Indian law, and refuses
rather than guessing. Most of the engineering is the refusing.

**Q: Why not just use ChatGPT / a plain LLM?**
Three reasons: it may answer with repealed law (three of the four statutes in
the original brief were repealed in 2023–2025); it cannot cite, so nobody can
check it; and it fills gaps with plausible text rather than stopping. In this
domain those are harms, not quality issues.

**Q: What is RAG, in one sentence?**
Retrieve the relevant passages from your own verified documents, paste them
into the prompt, and have the model answer only from them — so the model
becomes a rewriter of checked text rather than a source of facts.

**Q: What is the single most important design decision?**
Putting metadata filtering *before* the similarity threshold. A chunk of
repealed law is often the most relevant text for a question about that law —
measured at rank #1, 0.786, the highest score in the suite. A relevance score
ranks it first, correctly. Only metadata knows it is no longer law.

**Q: Why is there a classifier as well as a threshold?**
Because scope is not a distance problem. "What is the weather in Ludhiana"
scored 0.653, above three legitimate questions including one at 0.598. The
bands are inverted in rank order, so no threshold and no rescaling separates
them — I tried gap-from-mean and z-score, and both were worse; the weather
question had the highest z-score of anything tested. "Is this about a factory
death at all?" is a classification question, so it got a classifier.

**Q: Why two layers for settlement pressure?**
The classifier is a network call and can time out or return junk. The keyword
check cannot. A signature cannot be un-signed, so that intent gets a path that
does not depend on the network. Over-triggering is the correct failure
direction here.

**Q: How do you stop it inventing a phone number?**
Two things. The prompt no longer contains a contact placeholder at all — a
blank in a template is an invitation to fill it in, and it was filled in, with
invented addresses, in 3 of 6 answers. And a deterministic validator rejects
any output containing an email, URL or 7+ digit run before it is sent. The
verified contact is appended afterwards by string concatenation, so it never
passes through the model's context.

**Q: Why won't it tell me the compensation amount?**
Because s.76 of the Code sets the formula but delegates both the minimum amount
and the wage ceiling to Central Government notifications that are not in the
Act. Until those are located, no total can be stated honestly. It is enforced
in code, not by instruction: a computed figure cannot appear verbatim in the
retrieved context, so the validator's grounding check blocks it
automatically.

**Q: What happens if the classifier is down?**
It falls back to `death_case` and goes through the normal RAG path, because
retrieval and the metadata gates refuse safely on their own, whereas a handoff
on a transport blip silences a family who asked a real question. Settlement
pressure is already covered above that line by the offline keyword check.

**Q: How do you know it works?**
8/8 pipeline cases, 22/22 intent routing with zero misroutes, 13/13 gate
assertions, and fabricated contacts measured from 3-of-6 down to zero. I'd also
flag a weakness: thirteen of those routing cases are few-shot examples in the
classifier prompt, so scoring them measures recall of the prompt rather than
generalisation — which is why I added a held-out set, where it scored 9/10.

**Q: Why pay $25/month instead of using the free tier?**
Not memory — peak usage is 126 MB against 512. The free tier cannot hold
PyTorch, which forces ChromaDB's bundled ONNX encoder, and that model truncates
at 128 tokens. 28 of the 31 chunks are longer than that, 66% of the corpus is
never embedded, and the safety gate's margin drops from 0.048 to 0.006. The
chunk the flagship question depends on would be 14% visible.

**Q: What would you do differently?**
Chunk for the encoder's window from the start — the 128-token discovery came
late and it is the kind of thing that should constrain the corpus design, not
be found afterwards. I'd also have built the output validator before the first
generation run rather than after, since that run is what proved prompt rules
don't hold.

**Q: What is the weakest part?**
The corpus still needs a lawyer's sign-off, which is a hard prerequisite before
anything reaches a real family. After that, the trigger keyword list — it was
drafted at a desk, and the romanized spellings people actually type on a phone
are not guessable. It needs a native Punjabi speaker; a union rep would produce
a better list in ten minutes than any amount of desk work.

**Q: Is it live?**
No, and deliberately. The Meta adapter is built and tested, the repo is ready,
but nothing reaches a real family before legal sign-off. The webhook still
points at a local tunnel so the working setup survives as a fallback.

---

## 14. Glossary

| Term | Meaning |
|---|---|
| **BNS / BNSS** | Bharatiya Nyaya Sanhita / Bharatiya Nagarik Suraksha Sanhita, 2023 — replaced the IPC and CrPC from 1 July 2024. |
| **Chunk** | One retrievable passage of the corpus, marked `## chunk: name`. 31 of them. |
| **ChromaDB** | The local vector store. |
| **Cosine similarity** | How closely two embedding vectors point the same way; 1 = identical. |
| **DLSA** | District Legal Services Authority — free legal aid. The one verified contact. |
| **Embedding** | A list of 384 numbers representing a text's meaning. |
| **ESI** | Employees' State Insurance. If the worker was covered, the family claims a monthly pension from ESIC, not a lump sum from the employer — different office, different form, different money. |
| **FIR** | First Information Report — the police record that opens a criminal case. |
| **Frontmatter** | The YAML block at the top of each corpus file holding its metadata. |
| **Groq** | The service running the two LLMs. |
| **Handoff** | The refusal message plus the verified legal-aid contact. A success state. |
| **ONNX** | A portable model format. ChromaDB bundles an ONNX build of the embedder as a fallback; it truncates at 128 tokens. |
| **OSHWC Code** | Occupational Safety, Health and Working Conditions Code, 2020 (Act 37 of 2020) — replaced the Factories Act 1948. |
| **Provenance** | The record of which chunks, citations and rules produced an answer. |
| **RAG** | Retrieval-Augmented Generation. |
| **SS Code** | Code on Social Security, 2020 (Act 36 of 2020). Chapter VII covers employee's compensation. |
| **Thekedar** | Contractor. s.85 makes the principal employer liable for a contractor's worker doing the employer's ordinary work on its premises. |
| **TPM** | Tokens per minute — the binding Groq rate limit. Observed 8,000, not the documented 12,000. |
| **UNVERIFIED_BLOCKER** | Metadata marking a fact that must not produce a number until a human verifies it. |
| **Webhook** | The HTTP endpoint Meta posts incoming messages to — `POST /meta`. |

---

*Every number in this document was measured on this project, not estimated.
Where a figure comes from a specific run it is recorded in
`NOTES_engineering_log.md`; the retrieval scores are reproducible with
`py -3.14 query.py --test`.*
