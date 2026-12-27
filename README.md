# Factory Accident Support Bot

A WhatsApp assistant for families of factory-accident victims in Ludhiana,
Punjab. It answers questions about compensation, FIRs, post-mortems and
settlement pressure using only a curated corpus of verified, in-force Indian
law, and hands off to a human whenever it is not certain.

The design rule that explains nearly every decision in this repository:

> In a legal crisis, a confidently wrong answer is worse than no answer.

Most of the engineering here is machinery to make that rule hold, because asking
a language model nicely does not.

**Live link:** none. This has never been deployed and has never sent a message to
a real family. It is blocked on legal sign-off, which is the one limitation no
engineering change can address. See [Limitations](#limitations).

**Full documentation:** [`docs/PROJECT_GUIDE.md`](docs/PROJECT_GUIDE.md). About
51,000 words covering the basics from zero, every design decision, every bug, the
evaluation with confidence intervals, and 72 interview questions with answers.

---

## Screenshot

![The web demo, showing an answer with its pipeline trace](docs/screenshot.png)

The left pane is the conversation. The right pane is the pipeline trace: the
route taken, the rules that fired, and every retrieved chunk with its similarity
score. A viewer can see *why* an answer was produced or withheld, which is the
whole point.

To capture this image yourself: run `run_demo.bat`, click the example button
"what does the Factories Act say the factory must do", wait for the answer, then
press `Win` + `Shift` + `S`, drag a box around the browser window, and save the
result as `docs/screenshot.png`.

---

## What it actually does

Three paths, chosen by intent before anything else happens.

| You send | It does | Time |
|---|---|---|
| "the owner is offering us 2 lakh to sign a paper" | Fixed text a legal reviewer wrote. No retrieval, no language model, no network call at all. | 118 ms |
| "what is the weather in Ludhiana" | Hands off with a real phone number. Retrieval and the answer model are never called. | 365 ms |
| "what does the Factories Act say the factory must do" | Retrieves, drops the repealed Act, answers from the 2020 Code that replaced it, validates the output. | 1,577 ms |

Measured on the live server, 27 December 2026.

## Results

| Result | Value |
|---|---|
| Test assertions | **101 pass, 0 fail** across 6 suites |
| Intent routing confusion matrix | **22 of 22**, zero misroutes |
| Settlement-pressure misroutes | **0 of 4** |
| Out-of-scope questions reaching the model | **0 of 3** |
| Pipeline cases behaving as specified | **8 of 8** |
| Fabricated contact details, prompt rules only | **3 of 8** answers |
| Fabricated contact details, with the validator | **0 of 8** |
| Answer length | **87 to 144** words, down from 165 to 268 |

### The two measurements that are the argument of the project

**A repealed statute ranks first by similarity.** On the question "what does the
Factories Act say the factory must do", the highest-scoring passage in the entire
knowledge base is the Factories Act 1948, at **0.786 cosine similarity**. That is
the highest score anywhere in the test suite, for any question. The Act was
repealed in November 2025. The embedding model worked perfectly and the most
relevant passage was the one that must never be used.

No similarity threshold can fix that, because the dangerous chunk scores
*highest*. So metadata gates run **before** the score is consulted.

**Similarity cannot decide scope.** "What is the weather in Ludhiana" scores
**0.668** against this legal corpus. "How much money will we get exactly", which
must be answered, scores **0.608**. The off-topic question scores higher, and
both are above the 0.55 floor. The bands are inverted, so no threshold separates
them, and scope gets a classifier instead.

### How the results improved

| Stage | Fabricated contacts | Answer length | What changed |
|---|---|---|---|
| Prompt rules only | 3 of 8 | 165 to 268 words | Safety rules written into the system prompt |
| Deterministic validator added | 0 of 8 | 116 to 265 words | Regex checks on contact details, figures and citations; contact appended after validation |
| Length rules tightened | 0 of 8 | **87 to 144 words** | Explicit word ceiling and one next action per answer |

The validator is about forty lines of pattern matching. No model judges the
model.

### Confidence ranges

The sample sizes are small, so the headline numbers come with bounds.

| Result | 95% Wilson interval |
|---|---|
| 101 of 101 assertions | 96.3% to 100% |
| 22 of 22 routing | 85.1% to 100% |
| 8 of 8 pipeline | 67.6% to 100% |
| 0 of 8 fabrications | 0% to 32.4% |

A 0-of-8 fabrication rate is consistent with the validator catching nothing and
eight lucky draws. The mechanism is sound because a regular expression either
matches a digit run or it does not, but the evidence for it is thin. To claim
under 1% would need about 300 clean cases.

## Features

- **Metadata gating before similarity scoring.** Seven rules on `status`,
  `source_type`, `sphere` and `verification`, applied to candidates before the
  score is read. Repealed law cannot rank its way into an answer.
- **Two-layer intent classification.** An offline keyword pre-empt over 80
  trigger phrases, then an LLM classifier over six labels. The keyword layer
  works with the network down, because a signature cannot be un-signed.
- **A settlement-pressure path that never touches a model.** The one intent whose
  harm is irreversible gets 205 words of pre-approved text, no retrieval and no
  generation.
- **A deterministic output validator.** Four checks on the generated answer:
  contact details, figures that do not appear verbatim in the retrieved source,
  section numbers that are not in the source, and refusal logging. A failed check
  discards the whole answer.
- **A compensation-figure block enforced in code.** Two provisions are marked
  `UNVERIFIED_BLOCKER`, which sets `may_state_figures = False`. The bot explains
  the method and refuses to state a total.
- **A full provenance trace with every answer.** The route, the rules that fired,
  and every retrieved chunk with its score.
- **Two WhatsApp transports.** Meta Cloud API (primary) and Twilio (fallback),
  both with signature verification against the published algorithms.
- **No orchestration framework and no vendor SDK.** No LangChain, no LlamaIndex,
  no Groq SDK. The API client is about forty lines of standard-library `urllib`,
  because the safety here is the ordering of operations and a framework hides it.

## Quick start

```
run_demo.bat
```

Double-click it, or run it from the project folder. It starts the server and
opens `http://localhost:8010` once the server actually answers. Loading the
embedding model takes up to about 30 seconds on a cold start.

```
share_demo.bat
```

The same, plus an ngrok tunnel, printing a public https link. It is a separate
file on purpose: `run_demo.bat` exposes nothing, and putting the laptop on the
public internet should be a deliberate double-click rather than a side effect.

### Running it by hand

**Use the interpreter that has `chromadb`.** On this machine that is `py -3.14`.
A Python 3.11 is installed but it is uv-managed, the `py` launcher will not
select it, and it has `fastapi` without `chromadb`, so under it the server starts,
serves the page, and then fails on every question at retrieval. That reads as a
broken bot rather than a missing wheel.

```
py -3.14 -m pip install -r requirements.txt
```

```
py -3.14 ingest.py
```

```
py -3.14 -m uvicorn server:app --port 8010
```

Re-run `ingest.py` after any corpus edit. It rebuilds rather than upserts,
deliberately: a chunk deleted for a safety reason must actually leave the index.

### Tests

All five offline suites should pass.

```
py -3.14 test_gate.py
```

```
py -3.14 test_classify.py
```

```
py -3.14 test_ratelimit.py
```

```
py -3.14 test_whatsapp.py
```

```
py -3.14 test_meta.py
```

`test_server.py` needs the full stack. It sets its own fake WhatsApp credentials
and a temporary database, so it never touches the real ones or posts to Meta.

The live classifier matrix is billed and non-deterministic, so it is opt-in:

```
set LIVE_CLASSIFIER=1 && py -3.14 test_classify.py
```

Without that flag the LLM-decided cases report as skipped, except any case
expecting `settlement_pressure`, which still fails if the offline keyword layer
misses it. That one is never hidden behind a skip.

## Settings

Copy `.env.example` to `.env` and fill it in yourself. `.env` is gitignored and
must never be committed. A value already present in the environment wins over the
file, which has bitten before: a revoked key set with `setx` silently beat a
working key in `.env`.

| Setting | Default | What it does |
|---|---|---|
| `GROQ_API_KEY` | none | Required for answers. Retrieval and routing work without it. |
| `GROQ_MODEL` | `openai/gpt-oss-120b` | The answer model. |
| `GROQ_CLASSIFIER_MODEL` | `openai/gpt-oss-20b` | The intent classifier. |
| `CHROMA_PATH` | `./chroma_store` | Where the vector index lives. Resolved to an absolute path. |
| `CASES_DB_PATH` | `./cases.db` | The case tracker database. |
| `WHATSAPP_ACCESS_TOKEN` | none | Meta Cloud API. A System User token, not a 24-hour API Setup token. |
| `WHATSAPP_PHONE_NUMBER_ID` | none | Meta Cloud API. |
| `WHATSAPP_APP_SECRET` | none | Used to verify webhook signatures. |
| `WHATSAPP_VERIFY_TOKEN` | none | Used once, when Meta first calls the webhook. |
| `TWILIO_ACCOUNT_SID` | none | Twilio fallback. |
| `TWILIO_AUTH_TOKEN` | none | Twilio fallback. |
| `SEND_HOLDING_MESSAGE` | `1` | Send "one moment, I am checking this" before the slow part. |
| `LIVE_CLASSIFIER` | unset | Set to `1` to run the billed classifier matrix. |

Check `http://localhost:8010/health` before expecting a message to work. It
reports whether each credential is the right shape without printing any value.
Ask it on the laptop, not through the tunnel: over a tunnel it answers
`{"ok": true}` and nothing more, because the credential summary is not for the
public internet.

The webhook path is `/meta` for the Meta Cloud API and `/whatsapp` for Twilio.

## Layout

```
knowledge_base/
  01_compensation_ss_code_2020.md   SS Code Ch. VII and Sixth Schedule
  02_fir_bnss_2023.md               BNSS and BNS: FIR, s.194 inquest
  03_esi_fork_and_settlement.md     settlement flow (index: false)
  04_contacts_ludhiana.md           referral directory, VERIFY BY PHONE
  05_employer_duties_oshwc.md       OSHWC Code 2020
  06_factories_act_repealed.md      repealed, kept to explain the repeal
  07_oshwc_central_rules.md         Central sphere, dropped for Ludhiana
  08_intent_classification.md       routing spec (index: false)
  09_output_validation.md           validator spec (index: false)
  10_esi_or_compensation.md         which compensation route applies

config.py               loads .env, one source of truth
ingest.py               chunker, metadata, the 7 gate rules, Chroma writer
classify.py             intent routing: keyword layer, then classifier
query.py                retrieval, prompt assembly, output validator, CLI
groq_client.py          shared transport: rate limiting, retry, typed failure
server.py               FastAPI: web chat, /meta and /whatsapp webhooks
meta_whatsapp.py        Meta Cloud API transport (primary)
whatsapp.py             Twilio transport (fallback)
tracker.py              case IDs and the event log (SQLite)
settlement_keywords.txt trigger vocabulary, edit this rather than the code
chat.html               the web demo surface
demo.html               static replay of the recorded runs, no server needed

test_gate.py            the retrieval gate
test_classify.py        routing and the confusion matrix
test_ratelimit.py       rate limiting, retry, transport failure
test_whatsapp.py        Twilio signatures and message splitting
test_meta.py            Meta signatures, parsing, delivery-receipt filtering
test_server.py          both webhooks end to end (needs the full stack)

run_demo.bat            start the server and open the browser
share_demo.bat          the same, plus an ngrok tunnel
render.yaml             Render blueprint (written, not deployed)
docs/PROJECT_GUIDE.md   the full guide
metadata_schema.md      field definitions and Rules 1 to 7
LEGAL_PARTNER_CHECKLIST.md   what a lawyer needs to sign off
```

## The pipeline

Order is the safety design, not an implementation detail.

```
intent classification        keyword pre-empt, then classifier
  -> settlement pressure     fixed text, never reaches RAG
  -> out_of_scope            handoff, retrieval and the model never called
  -> retrieve top-5          ChromaDB, all-MiniLM-L6-v2, local
  -> metadata gates          legal status read BEFORE similarity
  -> similarity floor        a floor against nonsense, not a relevance gate
  -> answer model            Groq, gpt-oss-120b
  -> output validator        checks what reaches the USER, deterministically
  -> contact appended        by code, after validation, never in the prompt
```

The gates sit before the score so a repealed passage cannot score its way
through. The score sits before the model so a weak context is never written
from. The validator sits after the model because that is the only place you can
check what the user will actually read.

## Two things that will bite you

- **Re-run `ingest.py` after any corpus edit.** It rebuilds rather than upserting,
  on purpose: a chunk deleted from the corpus for a safety reason must actually
  leave the index.
- **Similarity scores do not transfer between embedders.** Every score recorded
  here was measured under sentence-transformers. Chroma's bundled ONNX fallback
  truncates at **128 tokens**, and 28 of the 31 chunks are longer than that, so
  only about a third of the corpus gets embedded. Scores land at 0.24 to 0.55
  there against 0.60 to 0.78 under sentence-transformers, and the safety margin
  drops from 0.048 to 0.006. Every test still passes, which is what makes it
  dangerous. `MIN_SIMILARITY` is calibrated per embedder.

## Limitations

Stated plainly, because the project's argument depends on being honest about
them.

- **Nothing verifies that the legal advice is correct.** The validator checks
  that a cited section number appears in the retrieved text. That is a syntax
  check, not a truth check. An answer that cites section 6 accurately but
  describes its effect wrongly passes every check in the system. **Only a lawyer
  addresses this, and none has signed off.**
- **The evaluation set is not held out.** The corpus was tuned against the eight
  test questions. One chunk was rewritten specifically because it ranked seventh
  on one of them. Performance on those questions overestimates performance on
  unseen ones.
- **English output only.** The validator checks the English answer, and
  machine-translating after validation would put unchecked text in front of a
  family. The users read Punjabi and Hindi more comfortably, so the people most
  in need of this get the least usable version. That is an access failure, not a
  feature.
- **No conversation memory.** Each message is answered on its own. "What about
  the other thing?" cannot work. This is deliberate: the design rests on the
  model seeing nothing but retrieved verified law, and earlier turns are
  unverified text, including anything a stranger forwarded the family.
- **No compensation total.** Section 76 sets the formula, but the minimum amount
  under s.76(1)(a) and the wage ceiling under s.76(3) live in government
  notifications that are not in the Act and have not been found. The bot explains
  the method and refuses to state a total. Enforced in code.
- **One process, in-memory state.** The retry de-duplication set and the
  per-sender locks do not survive a restart or a second worker. Roughly three
  questions a minute on Groq's free tier.
- **The classifier is a non-deterministic network call on the critical path**,
  measured on 22 examples the author wrote. Everything downstream of it is
  deterministic and testable. It is not.
- **Never spoken to an affected family.** The reasoning about tone, literacy and
  message length is inference from context, not research. The most likely way
  this is wrong is tone, and that cannot be told from here.

## Before anything reaches a family

1. Clear the two remaining `UNVERIFIED_BLOCKER`s in `01_`: the notified minimum
   under s.76(1)(a) and the wage ceiling under s.76(3). The compensation
   calculator stays off until then, enforced in code.
2. Get a lawyer to confirm the basis for the settlement warning. It ships uncited
   until they do.
3. Phone every contact in `04_` and set `verified_by_call`.
4. Have a native Punjabi or Hindi speaker extend `settlement_keywords.txt`.
5. Run the full confusion matrix against a live key.
6. Get legal sign-off. Non-negotiable, and the only item on this list that
   changes what the project is.
