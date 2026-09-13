# Goals vs. delivered — 3 September 2026

Compared against the two planning documents:

- **A** — `Chatbot Factory Workers Safety.pdf` — the original brief
- **B** — `factory_safety_bot_pipeline.md` — the 4-day build plan

Legend: ✅ done · 🔶 partial · 🔴 not built · ⛔ blocked externally

---

## Headline

**The one flow B told you to build works end-to-end on a real phone.**

On 3 Sep a real WhatsApp message from a real handset produced the settlement
warning with a case ID, routed entirely offline — no retrieval, no model call.
That was B's Day-2 goal and A's most important protective feature.

The knowledge base and safety layers went **well beyond** both documents. The
delivery surfaces beyond WhatsApp text did not get built.

---

## A's core requirements

| Requirement (A) | Status | Notes |
|---|---|---|
| Multilingual WhatsApp interface | 🔶 | WhatsApp **working**. English only — see the language blocker below |
| Voice-first (Bhashini) | 🔴 | Not built. Bhashini shelved; Whisper is the plan |
| Knowledge: Factories Act / OSHWC | ✅ **Exceeded** | Rebuilt from gazette texts after finding the Act was repealed |
| Knowledge: Employees' Compensation | ✅ **Exceeded** | Replaced with Code on Social Security Ch. VII |
| Knowledge: IPC / FIR procedure | ✅ **Exceeded** | Replaced with BNSS/BNS 2023; added s.194 inquest, absent from A |
| PPCB complaint filing | 🔴 | Out of scope for the pilot flow |
| Punjab Labour Dept directory | 🔶 | Structure exists; only DLSA Ludhiana verified |
| Legal aid services (DLSA) | ✅ | Verified and in use on every handoff |
| Union contacts (Ludhiana) | 🔴 | Not collected |

## A's four conversation flows

| Flow | Status |
|---|---|
| "My husband died…" → rights → FIR → calculator → legal aid | 🔶 Rights ✅, legal aid ✅, **calculator deliberately off**, FIR *status* checking not built |
| "The owner offered us money to sign a paper" | ✅ **Exceeded** — offline keyword pre-empt, pre-approved text, never reaches the model. **Proven on a real phone** |
| "We don't know what gas killed him" → RTI → PPCB | 🔴 Not built |
| "The factory has no FIR yet" → escalation to SP/DCP | ✅ Built, answering from **s.173(4) BNSS** — not the repealed CrPC section the source material cited |

## A's "agentic" behaviours

| Behaviour | Status |
|---|---|
| Flags manipulation / settlement pressure | ✅ Two independent layers — offline keywords, then classifier |
| Connects to real humans when out of depth | ✅ Every uncertain path ends at verified legal aid |
| Reasons about the specific situation | 🔶 Handles contractor/thekedar (s.85) and the ESI fork. Doesn't ask clarifying questions yet |
| Proactive 48-hour FIR nudge | 🔴 Not built — B deferred it explicitly |

## A's document generation

| | Status |
|---|---|
| RTI applications, complaint letters, legal notices, FIR draft | 🔴 **Deliberately not built** |

Both this session and your partner independently argued against it: a
generated document a family actually *files* is a bigger liability step than a
generated answer, and the output validator does not cover documents. It waits
for the legal partner.

---

## B's 4-day plan

| Day | Goal | Status |
|---|---|---|
| **1** | Knowledge base + RAG core | ✅ **Exceeded** — 31 chunks, all from primary gazette sources |
| **1** | Retrieval confidence gate as "single most important safety mechanism" | 🔶 **Superseded** — built, measured, found insufficient; replaced with metadata gating + output validation |
| **2** | WhatsApp end-to-end | ✅ **Working on a real phone** |
| **2** | Voice in/out (Bhashini) | 🔴 Not built |
| **2** | Intent classifier | ✅ 6 labels, 22/22 on required cases |
| **3** | Settlement-trap flow | ✅ **Exceeded** |
| **3** | Case tracker (SQLite) | ✅ Working — `LDH-1002` issued live |
| **3** | Document drafting (RTI) | 🔴 Deferred, see above |
| **4** | Full test pass incl. out-of-scope | ✅ 8/8 pipeline, 22/22 routing |
| **4** | Tests in Hindi and Punjabi | 🔴 English only |
| **4** | **Legal partner reviews 15–20 transcripts** | ⛔ **Not done — hard prerequisite before any real family** |
| **4** | Deploy to Render/Railway | 🔴 Runs locally only |

---

## Built that neither document asked for

These came out of measurement, not the plan:

1. **A source audit before writing any code** — found 2 of 5 sources were
   repealed law, one wasn't the Act it claimed to be, one was a blog citing
   five repealed sections.
2. **Metadata gating before similarity** — legal status decides what the model
   sees, evaluated before any score.
3. **A deterministic output validator** — contacts never come from the model;
   every figure and citation must appear verbatim in retrieved law.
   Fabricated contacts went 3-of-6 → **zero**.
4. **Provenance on every answer** — route, chunks, rules fired, so a reviewer
   grades sources rather than prose.
5. **A refusal log** — every refusal recorded as evidence of a corpus gap.
6. **A web chat client** — same pipeline, shows the trace, needs no WhatsApp.
7. **The ESI-vs-compensation fork** — absent from both documents, and it
   decides which office a family goes to.

---

## Still blocked, and why

| Item | Blocker | Who unblocks it |
|---|---|---|
| **Compensation calculator** | The Code delegates both the minimum amount (s.76(1)(a)) and the wage ceiling (s.76(3)) to notifications not in the Act | Lawyer / labour-law practitioner |
| **Citing the settlement provision** | Old blanket protection repealed; likely s.89 + s.74(7) but unconfirmed | Legal partner |
| **Answers in Hindi/Punjabi** | The validator checks the **English** answer. Machine-translating would put unchecked text in front of a family — a mistranslated deadline bypasses every safety layer | Trusted translator + legal sign-off |
| **Anything reaching a real family** | Transcript review | Legal partner |
| **Contacts beyond DLSA** | Nobody has phoned them | You |
| **Always-on availability** | Runs on your laptop | Deployment |

---

## Honest scorecard

**Ahead of plan:** knowledge-base rigour, retrieval safety, output validation,
intent routing, provenance, test coverage, the ESI fork. Precisely the parts A
calls *"the biggest risk to get right."*

**On plan:** WhatsApp delivery, settlement flow, case tracker, FIR escalation.

**Behind plan:** voice, document generation, Hindi/Punjabi, deployment, legal
review.

B's own closing line remains the fair summary:

> *Shipping one flow that's genuinely safe and grounded beats five flows that
> might mislead someone in a legal crisis.*

One flow is genuinely safe, grounded, and now **delivered to a real phone**.
The rest are not built — and two of them deliberately so.
