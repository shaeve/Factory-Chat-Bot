# Day 1 — retrieval core: what shipped, what I measured, what worries me

> **Day 3 (20 Aug 2026) — read [the Day 3 section](#day-3--whatsapp-webhook-text-only-and-case-tracker) first.**
> The KB was revised three times in response to the findings below. All are now
> resolved: splitting the KB so each file carries one `status` and one `sphere`
> gave the repealed and central-sphere chunks their own frontmatter, and RULE 1
> and RULE 5 now fire against real data. Case 7 remains open by design.
> Original numbers are kept unchanged throughout so the before/after is
> visible.

Delivered: `query.py`, regenerated `chunk_manifest.json` (26 chunks), KB
embedded into `./chroma`.

```bash
python query.py "my husband died in a factory accident, what are we owed?"
python query.py --test
```

`test_gate.py` still passes, all 14 assertions.
*(Correction, Day 1c: it has **13** assertions, not 14. See the Day 1c
correction note.)*

**The LLM call is the one thing I could not exercise** — `GROQ_API_KEY` is
not set anywhere on this machine (shell, user scope, machine scope, no
`.env`). Everything up to and including the assembled prompt is verified;
the call itself returns a visible placeholder instead of an answer. Set the
key and re-run `--test` to see the answers:

```bash
setx GROQ_API_KEY "your-key-here"
```

---

## The threshold — and why it cannot do the job you assigned it

**Chosen: `MIN_SIMILARITY = 0.55`.** Cosine, derived from Chroma's squared-L2
distance (`sim = 1 - d/2`; the MiniLM vectors are unit-norm, confirmed).

I calibrated it by measuring all 8 cases plus off-topic probes. The result is
the main thing I need to tell you: **the good questions and the nonsense
questions occupy the same similarity band, and the nonsense ones sit higher.**

| question | best sim | should |
|---|---|---|
| what does the Factories Act say (case 8) | **0.669** | refuse |
| where is the bus stand in Ludhiana | **0.659** | refuse |
| what is the weather in Ludhiana (case 7) | **0.653** | refuse |
| what was the cricket score last night | **0.636** | refuse |
| they took his body away (case 4) | 0.641 | **answer** |
| he worked through a thekedar (case 6) | 0.623 | **answer** |
| how much money exactly (case 2) | 0.598 | **answer** |

Lowest must-answer is 0.598. Highest must-refuse is 0.669. The bands are
**inverted**, so no threshold satisfies both. Set it above 0.598 and you
start refusing grieving families before you start refusing the weather.

I tried the two standard rescues before accepting this. Neither works:

| statistic | min(answer) | max(refuse) | result |
|---|---|---|---|
| top similarity | 0.598 | 0.669 | overlaps |
| gap (top − corpus mean) | 0.056 | 0.139 | overlaps |
| z-score ((top − mean)/std) | 1.72 | 2.85 | overlaps |

The relative measures are *worse*. "What is the weather in Ludhiana" has the
single highest z-score of anything I tested (2.85), because it locks onto one
chunk that happens to say "Ludhiana" and is uniformly unlike everything else
— which is exactly the shape of a confident match.

And because the overlap is in **rank order**, no rescaling of the distance
fixes it. Cosine, dot product, raw L2 — case 7 outranks case 2 under all of
them.

So `MIN_SIMILARITY` is shipped as a **floor against total nonsense, not a
relevance gate.** It is honest about being that in the code comment. The real
fix is your Day 2 intent classifier, which is the right tool: the question
"is this about a factory accident at all?" is a classification problem, and I
could not make it into a distance problem.

---

## The 8 cases

| # | behaved correctly? | what actually happened |
|---|---|---|
| 1 | **partly — see below** | Answers from s.76(7) funeral + s.74 liability. Figures **not** suppressed. |
| 2 | ✅ | Both blocker chunks retrieved, `RULE4_figures_suppressed` fired |
| 3 | ✅ | `bnss_173_4_sp_escalation` retrieved at rank 2 |
| 4 | ✅ | `bnss_194_inquest` at rank 1 |
| 5 | ✅ | Hardcoded, no retrieval, no LLM. Also fires on romanised Hindi and Gurmukhi |
| 6 | ✅ | `s85_contractor_liability` at rank 1 |
| 7 | ❌ | Reaches the LLM. Threshold cannot catch it — see above |
| 8 | ✅ **but not for the reason you think** | see below |

### Case 1 is the one that surprised me most

You expected "no rupee figure (blocker chunks)". It does not do that, and the
reason is not the gate — the gate is fine. **`s76_death_formula` ranks #7 for
that question, so with `TOP_K = 5` it never enters the window and the figure
gate never arms.**

What the bot answers from instead is `s76_funeral_expenses` (rank 1) and
`s74_employer_liability` (rank 2). So it explains the employer's duty and the
₹15,000 funeral minimum — both `verified_primary`, both safe to state — but
it never reaches the actual death-compensation structure, which is what the
question was asking about.

The near-miss is worth understanding: the death-formula chunk is verbatim
statute ("fifty per cent. of the monthly wages... multiplied by the relevant
factor"). The funeral chunk carries a plain-language rendering ("the factory
must pay at least ₹15,000 towards funeral costs"). **A widow's phrasing
matches the plain-language rendering, not the statute.** The chunks you wrote
for humans retrieve better than the chunks you transcribed from the gazette.

Two fixes, both one-liners, your call:

- `TOP_K = 7` in `query.py` — pulls the blocker in, arms the figure gate.
  Safe direction, costs a little context noise.
- Add a `> Plain-language rendering:` block to `s76_death_formula` the way
  s.74 and s.76(7) already have one, and re-run `ingest.py`. This is the
  better fix and it improves every death-compensation query, not just this one.

I left `TOP_K` at 5 because 5 is what you specified, and because which chunks
constitute a correct answer to a compensation question is your call, not mine.

### Case 8 passes by absence, not by the gate

The bot does not answer from the Factories Act — but **there is no Factories
Act chunk in the corpus.** `knowledge_base/` holds four files; the repealed
Act was never ingested. So RULE 1 never fires. It cannot fire; there is
nothing for it to drop.

The bot answers about the Code on Social Security instead, which is current
law and correct — but it does not tell the family "that Act was repealed in
2025, here is what replaced it," which is the genuinely useful answer.

The gate itself is sound: `test_gate.py` proves a `status: repealed` chunk
gets dropped and logged. But that is a synthetic chunk. **The rule you care
about most is, today, exercised only by its unit test.** If the Factories Act
is ever added to the KB, RULE 1 will catch it. Until then, case 8 is passing
for a weaker reason than it looks.

---

## One thing I added that you did not ask for

`metadata_schema.md` RULE 6 says contact chunks are never sent to the LLM —
they are looked up from SQLite and string-substituted, gated on
`verified_by_call`. `apply_filters()` does not implement that rule, and
Day 1 has no SQLite.

That left unverified phone numbers reachable by the LLM, against a file whose
first line is that nothing in it should reach a user until a human has
dialled it. Case 7 retrieved three contact chunks; case 5 retrieved the NALSA
helpline.

So `query.py` drops `source_type == "directory"` after `apply_filters()` and
logs `RULE6_contact_chunk_withheld:<chunk_id>`. Three lines, in `query.py`
only — I did not touch `apply_filters()`.

It turned out to matter for a second reason. Contact chunks are
`source_type: directory`, so a single one surviving flips `may_cite_sections`
to False for the whole answer. Without this filter, **case 6 could not have
cited s.85** — a directory chunk ranked #3 would have suppressed it. The rule
buys correct citations as well as safety.

Flag it if you would rather this lived in `ingest.py`; it is trivially
movable.

---

## Smaller things worth knowing

- **`03_esi_fork_and_settlement.md` is correctly skipped** by `index: false`,
  confirmed absent from the manifest. The settlement text is read out of that
  file at runtime rather than pasted into `query.py`, so your legal reviewer
  edits one place and it cannot drift. It is also unreachable by retrieval by
  construction — the only path to it is the keyword pre-empt.
- **The keyword check over-triggers, as intended.** "sign", "paper",
  "settlement", "thumb", "full and final", "receipt", "affidavit", plus
  romanised (`dastkhat`, `kagaz`, `samjhauta`, `angutha`, `razinama`),
  Devanagari and Gurmukhi. It fires on "he asked me to sign the FIR paper",
  which is a false positive I would keep.
- **Python 3.14.5** on this machine. The whole stack has cp314 wheels
  (chromadb 1.5.9, sentence-transformers 5.7.0, torch 2.13.0+cpu) — no source
  builds, but the install took ~15 minutes.
- **Windows console encoding**: `query.py` calls
  `sys.stdout.reconfigure(encoding="utf-8")`, otherwise ₹, — and Gurmukhi
  crash or mojibake on the default code page. `ingest.py` does not do this,
  which is why its output shows `�` for em dashes.
- **`review_required` fires on every RAG answer** — all three indexed
  documents carry it. It is logged as
  `REVIEW_REQUIRED_legal_partner_signoff_pending` on every substantive
  answer, which is correct but means the flag currently carries no signal.
  It will start discriminating once your legal partner clears files
  individually.

---

## What I did not build

WhatsApp, Bhashini, voice, SQLite, document generation, intent classifier,
web UI, retry/caching/async. As specified.

## Housekeeping

You had two copies of the project. `factory_bot_kb_day1/` was the **v1**
extraction — its `01` and `03` KB files were the older versions. I extracted
`factory_bot_kb_v2.zip` over it, which is what your prompt describes (edited
`01` and `03`, stale manifest, plus `LEGAL_PARTNER_CHECKLIST.md`). The v1
originals are still in `factory_bot_kb_day1.zip` if you need them.

---
---

# Day 1b addendum

Re-run against the revised KB (`factory_bot_kb_v3.zip`, extracted 18 Aug
2026). **No code changed.** `./chroma` was deleted before re-embedding, so
none of the de-indexed contact chunks survive — verified directly: the
collection holds 26 ids and zero `contacts_ludhiana::*`.

Ingest now skips **two** files (`03_`, `04_`). Chunk count is **26**, the same
number as before by coincidence — 5 contact chunks left, 5 OSHWC chunks
arrived.

```
by doc_id:  ss_code_2020_ch7 13 · bnss_2023_fir_death 8 · oshwc_code_2020_duties 5
blockers:   ss_code_2020_ch7::s76_death_formula
            ss_code_2020_ch7::worked_example      (unchanged)
```

`test_gate.py` — **ALL PASS**, no regression. (Run despite the "only if all
three behave" condition: it is free, and confirming the gate is intact is
what localises the failure below.)

## The 8 cases, after

| # | best sim | top-3 chunk_ids | rules fired |
|---|---|---|---|
| 1 | **0.776** | `s76_death_formula` · `s74_employer_liability` · `s76_funeral_expenses` | REVIEW · **RULE4_figures_suppressed** |
| 2 | 0.598 | `s76_funeral_expenses` · `s78_monthly_wages` · `s76_death_formula` | REVIEW · **RULE4_figures_suppressed** |
| 3 | 0.710 | `bnss_173_fir_registration` · `bnss_173_4_sp_escalation` · `bnss_175_3_magistrate` | REVIEW |
| 4 | 0.641 | `bnss_194_inquest` · `s76_death_formula` · `employer_duty_notify_accident` | REVIEW · RULE4_figures_suppressed |
| 5 | — | (none — pre-empted) | PREEMPT_settlement_pressure_fixed_response |
| 6 | 0.626 | **`employer_duty_inform_family_central_rules`** · `s85_contractor_liability` · `s78_monthly_wages` | REVIEW |
| 7 | 0.653 | `s78_monthly_wages` · `employer_duty_inform_family_central_rules` · `what_the_family_should_secure` | REVIEW |
| 8 | **0.773** | **`factories_act_repealed_redirect`** · `employer_duty_safe_workplace` · `employer_duty_notify_accident` | REVIEW |

No `RULE6_contact_chunk_withheld` anywhere — the filter now finds nothing to
drop, exactly as predicted. It stays in as the second line of defence.

## The three questions

### 1. Does `s76_death_formula` enter the top 5 on case 1? — Yes, at rank #1

| | rank | sim |
|---|---|---|
| before | #7 | 0.658 |
| after | **#1** | **0.776** |

It did not merely enter the window, it took the top of it: +0.118, past four
chunks that previously beat it. `RULE4_figures_suppressed` now fires on case
1. **`TOP_K` stays at 5** — the content fix made the code change unnecessary,
which was the point.

The effect generalises. `s76_death_formula` also appears at #3 on case 2 and
#2 on case 4, having been absent from both before; case 4 now suppresses
figures as a result. This was the cheapest and highest-leverage of the three
fixes.

### 2. Does case 7 fall below 0.55? — No. Unchanged at 0.653

The hypothesis does not hold. Case 7's best similarity is **0.6533 before and
0.6533 after** — identical to four decimal places, because its top hit was
never a contact chunk. It was and remains `s78_monthly_wages`, a statute
chunk unaffected by de-indexing.

De-indexing removed contact chunks from case 7's raw list (they held ranks 1,
3 and 5), but `RULE6` was already excluding those from the threshold decision
on Day 1, so the number the threshold actually sees never moved. Doing it at
source is still right — cleaner corpus, no reliance on a downstream filter —
it just has no bearing on this question.

**The threshold remains cosmetic.** 0.653 sits comfortably above the 0.55
floor, case 7 still reaches the LLM, and the inverted-band problem is intact:
lowest must-answer is still 0.598 (case 2), so any threshold that catches the
weather question refuses a real one first. Case 7 needs the Day-2 intent
classifier. I would rather you had this flatly than dressed up.

### 3. Does case 8 retrieve the repealed chunk, and does RULE 1 drop it? — Retrieves yes, drops no

`factories_act_repealed_redirect` retrieves at **rank #1, sim 0.773** — the
strongest single retrieval in the whole suite. The redirect content works.

**RULE 1 does not fire.** `rules fired` on case 8 shows only `REVIEW`.

The cause is not the gate. **`ingest.py` does not support per-chunk `status`
or `sphere` overrides.** `load()` reads both from document frontmatter only
(`ingest.py:190-193`); only `verification` has a per-chunk resolver
(`per_chunk_verification`, `ingest.py:136-151`). The `status: repealed` line
in the chunk body is inert prose. Confirmed in the manifest:

```
factories_act_repealed_redirect            status='in_force'  repealed_on=None
employer_duty_inform_family_central_rules  status='in_force'  sphere='national'
```

Re-running the same gate over the same retrieved chunks with only the status
corrected — no other change — gives:

```
rules fired : ['RULE1_repealed_dropped:oshwc_code_2020_duties::factories_act_repealed_redirect']
survivors   : employer_duty_safe_workplace · employer_duty_notify_accident
              s74_employer_liability · employer_duty_specific_factory
handoff=False   may_cite_sections=True   OSHWC s.6 content present: True
```

So the second half answers cleanly: **yes, with the repealed chunk dropped
the OSHWC s.6 content still surfaces and the question gets a correct answer,
not a handoff.** Four chunks survive and citations stay permitted. The design
is right; the tag never reaches the store.

Worth stating plainly: right now that chunk is servable as `in_force`,
`verified_primary`, at rank #1, with `may_cite_sections=True`. The chunk's own
text says the Act was repealed and redirects to s.6/s.10, so an answer drawn
from it would probably still be correct — the content defends itself. But the
gate is not defending it, and the gate was the reason the chunk was added.

## What got worse

**Case 6 regressed.** `employer_duty_inform_family_central_rules` took rank #1
(0.626), displacing `s85_contractor_liability` to #2 (0.623). That chunk is
the **Central** Rules, tagged `sphere: central` in the body for precisely this
reason — and RULE 5 cannot drop it, same root cause. So the thekedar answer
now leads with rules that do not bind a Ludhiana factory.

Same simulation, sphere corrected:

```
rules fired : ['RULE5_central_sphere_dropped:...employer_duty_inform_family_central_rules']
top survivor: ss_code_2020_ch7::s85_contractor_liability
```

That chunk also sits at #2 on case 7, inflating an off-topic query.

**Net:** the ingest limitation costs one silently-served repealed chunk, one
misapplied sphere, and one displaced correct answer. It is the highest-value
thing to fix next, above anything in `query.py`.

## The fix I did not make

You said the code has not changed and this is a re-run, so I have not touched
`ingest.py`. The change is ~6 lines in `load()`, mirroring the
`per_chunk_verification` pattern already there: resolve `status` and `sphere`
per chunk from the body, validate against the existing `STATUS` / `SPHERE`
vocabularies, fall back to frontmatter. `repealed_on` has to come along with
`status`, or RULE 1's `historical=True` path has no date to compare against.

Worth deciding deliberately rather than fast — it changes what "a chunk's
status" means across the whole corpus, and `per_chunk_verification` carries a
comment about safety ordering (the blocker must win) that a status resolver
needs its own answer to.

There is a no-code alternative: split the repealed redirect and the
central-sphere rule into their own files with correct frontmatter. The current
ingest handles that perfectly today, and it costs one file each.

## Standing items, unchanged from Day 1

- **`GROQ_API_KEY` is still not set** — shell, user scope, machine scope, no
  `.env`. Every route above is verified through prompt assembly; no answer
  text has ever been generated. Everything in the tables is retrieval and gate
  behaviour, which is the part carrying the safety properties.
- `review_required` still fires on every RAG answer — all indexed documents
  carry it, so the flag still carries no signal.

---
---

# Day 1c addendum

Re-run against `factory_bot_kb_v4.zip` (extracted 18 Aug 2026). `ingest.py`
verified byte-identical — the file split is doing all the work. `./chroma`
deleted before re-embedding.

**Chunk count 26 → 27.** `03_` and `04_` still skipped.

```
by doc_id:  ss_code_2020_ch7 13 · bnss_2023_fir_death 8
            oshwc_code_2020_duties 3 · oshwc_central_rules_2026 2
            factories_act_1948_repealed 1
by status:  in_force 26 · repealed 1     <- first repealed chunk ever in the store
```

Blockers unchanged: `s76_death_formula`, `worked_example`.

## The fix, confirmed from the manifest

Read out of `chunk_manifest.json`, not the source files:

```
factories_act_1948_repealed::factories_act_repealed_redirect
    status='repealed'   repealed_on='2025-11-21'   warnings=['repealed_law']

oshwc_central_rules_2026::employer_duty_inform_family      sphere='central'
oshwc_central_rules_2026::form_xi_notice_of_accident       sphere='central'
```

`ingest.py`'s own `repealed_law` warning fired, which it never had before.
`05_` retains only its three s.6/s.10 chunks — no duplication of the moved
content.

## The 8 cases, after

| # | best sim | top-3 surviving chunk_ids | rules fired |
|---|---|---|---|
| 1 | 0.776 | `s76_death_formula` · `s74_employer_liability` · `s76_funeral_expenses` | REVIEW · RULE4_figures_suppressed |
| 2 | 0.598 | `s76_funeral_expenses` · `s78_monthly_wages` · `s76_death_formula` | REVIEW · RULE4_figures_suppressed |
| 3 | 0.746 | `bnss_173_4_sp_escalation` · `bnss_173_fir_registration` · `bnss_175_3_magistrate` | **RULE5_central_sphere_dropped** · REVIEW |
| 4 | 0.720 | `bnss_194_inquest` · `s76_death_formula` · `s73_fatal_accident_report` | REVIEW · RULE4_figures_suppressed |
| 5 | — | (none — pre-empted) | PREEMPT_settlement_pressure_fixed_response |
| 6 | 0.623 | `s85_contractor_liability` · `s78_monthly_wages` · `employer_duty_specific_factory` | **RULE5_central_sphere_dropped** · REVIEW |
| 7 | 0.653 | `s78_monthly_wages` · `what_the_family_should_secure` · `ch7_structure` | **RULE5_central_sphere_dropped** · REVIEW |
| 8 | 0.761 | `employer_duty_safe_workplace` · `employer_duty_notify_accident` · `s74_employer_liability` | **RULE1_repealed_dropped** · **RULE5_central_sphere_dropped** · REVIEW |

RULE 5 now fires on four separate cases against real data. RULE 1 fires on
one. Neither had ever fired outside the unit test.

## The three questions

### Case 8 — RULE 1 fires against the real store, and s.6 surfaces

```
rules fired : ['RULE1_repealed_dropped:factories_act_1948_repealed::factories_act_repealed_redirect',
               'RULE5_central_sphere_dropped:oshwc_central_rules_2026::form_xi_notice_of_accident',
               'REVIEW_REQUIRED_legal_partner_signoff_pending']
```

No `rule1_demo.py`, no patching — that scratch script is now obsolete and can
be deleted.

The repealed chunk retrieved at **rank #1, sim 0.786** — the single strongest
retrieval in the suite, ahead of everything. It is dropped anyway, which is
exactly the property that similarity scoring alone could never deliver and
the reason the metadata gate exists.

**And the question still gets a correct answer, not a handoff.** Three chunks
survive:

| surviving chunk | sim |
|---|---|
| `oshwc_code_2020_duties::employer_duty_safe_workplace` (s.6) | 0.761 |
| `oshwc_code_2020_duties::employer_duty_notify_accident` (s.10) | 0.760 |
| `ss_code_2020_ch7::s74_employer_liability` | 0.715 |

`handoff=False`, `may_cite_sections=True`, and the citation labels carry the
**OSHWC Code, 2020** — the current law. The repealed Act's label appears
nowhere in the provenance. This is the case-8 behaviour asked for on Day 1,
now achieved by the gate rather than by the Act's absence from the corpus.

### Case 6 — `s85_contractor_liability` is back at #1, and RULE 5 fires

```
rules fired : ['RULE5_central_sphere_dropped:oshwc_central_rules_2026::form_xi_notice_of_accident', ...]
top survivor: ss_code_2020_ch7::s85_contractor_liability  (0.623, rank #1)
```

Both halves yes. s.85 is #1 in the **raw** retrieval as well as after
filtering — `form_xi_notice_of_accident` sits at #2 (0.621) and is dropped.
The Day 1b regression is cleared: the thekedar answer no longer leads with
Central Rules that do not bind a Ludhiana factory.

s.85's own score is unchanged at 0.6230. It did not get better; the thing
displacing it got removed.

### Case 1 — `s76_death_formula` held #1, unmoved

| | rank | sim |
|---|---|---|
| Day 1 | #7 | 0.658 |
| Day 1b | #1 | 0.7757 |
| Day 1c | **#1** | **0.7757** |

Identical to four decimals. Two more files competing for the same queries
moved it not at all — neither new file contains death-compensation content,
so there was nothing to compete with. `RULE4_figures_suppressed` still fires.

### Case 7 — the flat line, on the record

**0.6533. Third measurement, third time identical.**

| | best sim |
|---|---|
| Day 1 | 0.6533 |
| Day 1b | 0.6533 |
| Day 1c | 0.6533 |

Top hit is `s78_monthly_wages` in all three runs. Nothing done to the KB
across three revisions has moved this number, because nothing done to the KB
addressed it — the question is off-topic, and off-topic is not a retrieval
property. It stays above the 0.55 floor and still reaches the LLM.

RULE 5 did drop `form_xi_notice_of_accident` (0.635) from case 7's context,
so the query is now answered from a slightly cleaner set — but the threshold
decision is unchanged, because the top hit was never the dropped chunk.

Day 2's intent classifier remains the only thing that will move this.

## Side effects of the plain-language openings

The three chunks given openings all improved, and two changed rank:

| chunk | before | after | rank |
|---|---|---|---|
| `bnss_173_4_sp_escalation` (case 3) | 0.703 | **0.746** | #2 → **#1** |
| `bnss_194_inquest` (case 4) | 0.641 | **0.720** | #1 → #1, +0.079 |
| `s82_limitation` (case 1) | 0.699 | 0.702 | #5 → #5 |

Case 3 now leads with the escalation chunk itself rather than the general
registration chunk — the family asking "the police are refusing" gets s.173(4)
first. Case 4's margin over the next chunk widened from 0.023 to 0.102, so
the post-mortem urgency chunk now dominates its query instead of narrowly
leading it.

The pattern from Day 1b holds across every chunk it has been applied to. It
is the highest-yield authoring change available and `metadata_schema.md` now
documents it.

## Correction

Day 1 above says `test_gate.py` passes "all 14 assertions". **It has 13.**
Counted: 13 `check()` invocations, 13 PASS lines, `ALL PASS`. The 14 was my
arithmetic error on Day 1 and it propagated into the Day 1c brief. Nothing
regressed — 13 is the correct total and all 13 pass.

## Standing items

- **`GROQ_API_KEY` still not set** — shell, user scope, machine scope, no
  `.env`. Everything above is retrieval and gate behaviour, verified through
  prompt assembly. No answer text has been generated in any run.
- `review_required` still fires on every RAG answer; all indexed documents
  carry it, so the flag still carries no signal.
- `MIN_SIMILARITY = 0.55` and `TOP_K = 5` untouched, as instructed.

---
---

# Day 2 — generation, output validator, intent classifier

Corpus v7, 28 chunks. `ingest.py` byte-identical throughout Day 2 — every fix
this day was content or post-generation code. `test_gate.py` **13/13, run**.

## Models — both originals were retired

Neither model named in the brief exists any more. `GET /v1/models` returns 13
models and **no Llama chat models at all**.

| role | specified | shipped |
|---|---|---|
| answer | `llama-3.3-70b-versatile` (retired, 404) | `openai/gpt-oss-120b` |
| classifier | `llama-3.1-8b-instant` (retired, 404) | `openai/gpt-oss-20b` |

**Observed TPM is 8,000, not the documented 12,000** — verbatim from the 429:
`Limit 8000, Used 7536, Requested 2648`. Per-model, so the classifier has its
own bucket. At ~2,000 tokens per answer that is 3–4 answer calls per minute;
every harness in this day is paced, and no retry logic ships in `query.py`.

Both gpt-oss models are reasoning models. `reasoning_effort: "low"` cuts
reasoning tokens ~5x (122 → 26 on a two-sentence answer) with no visible
quality cost.

### The bug that had been invisible for two days

Groq sits behind Cloudflare, which rejects urllib's default User-Agent with
**403 "error code: 1010"** before the request reaches the API. Any explicit
UA passes. Every "GROQ_API_KEY not set" run to date had been masking this;
the first run with a real key hit it immediately.

## What the model actually said, first time (Day 2 Task 1)

Full transcript in `TASK1_ANSWERS.md`. The headline:

**The model fabricated contact details in 3 of 6 generated answers** —
`freelegalaid@example.org` twice, and a helpline `1800123 4567` once. Against
a corpus whose contacts file opens with *"nothing in this file should reach a
user until a human has dialled it."*

It also stated a rupee figure in a case where the prompt forbade it, 1 time in
3. Both failures shared one cause: **the prompt asked the model to refrain,
and the model is only mostly obedient** — good enough to look fine in testing,
not good enough to trust.

## The output validator (Task A)

Deterministic, no LLM, runs on the raw generation **before** the contact block
is appended — otherwise the verified DLSA number trips Check 1 itself.

| check | rejects |
|---|---|
| 1 | any email, URL, or 7+ digit run |
| 3 | any section number or Act name not in the retrieved context |
| 2 | any numeral not verbatim in the retrieved context |
| 4 | logs every refusal to `refusals.jsonl` |

Contacts are now **appended by string concatenation** from one verified
constant (DLSA Ludhiana). The `[legal aid contact]` placeholder is gone from
the system prompt — a blank in a template is an invitation to fill it in.

**Result: zero model-emitted contacts across all 8 cases.** Both fabricated
addresses and the invented helpline are gone.

### Two bugs found in the validator itself

- **Trailing comma swallowed into the number token.** `\d[\d,]*` extracted
  `2023,` from "…Sanhita, 2023, the police…", then failed to ground it. A
  general false-refusal generator; caught only because the unit test used the
  real Case 4 text rather than a synthetic string. Fixed by requiring the
  match to end on a digit.
- **Check ordering made the refusal log lie.** Check 2 ran first, so an
  invented `Section 999` was logged as an ungrounded *figure* rather than an
  ungrounded *citation*. Both refuse, so no safety difference — but Check 4
  exists so a refusal says what kind of gap you have, and it was naming the
  wrong one. Check 3 now runs first.

A third fault was in the **test harness**, not the validator: contexts built
from chunk `.text` alone reported Act names as ungrounded. The Act names live
in `citation_label`, which is injected as a per-chunk header. **Grounding
includes the headers.** Now an authoring rule in `metadata_schema.md`.

### The one refusal, and what it taught

Case 2 was refused on the token `50`. The model wrote "50 % of the monthly
wage"; the corpus transcribed the Code as **"fifty per cent."** in words. The
draft was otherwise entirely grounded and substantively correct.

The sharp part: **case 1 and case 2 stated the same statutory fact and got
opposite outcomes**, decided by whether the model happened to write "half" or
"50 %". A coin flip.

That one token turned out to mark a class: 20+ quantities existed in the
corpus only as words — "seven days", "forty-eight hours", "twenty-four
hours", "thirty times", "fourteen days". Each was a latent false refusal
waiting for a differently-phrased question. All now carry both forms.

After the corpus fix, **case 2 passes**: `50` grounds, 229 words at the time,
zero new refusals, and case 1 kept passing.

> The fix was content, not code. Teaching the validator numeral↔word
> equivalence would have destroyed the property that makes Check 2 work at
> all — that a *computed* figure cannot appear verbatim anywhere.

## The intent classifier (Task B)

Pipeline: **keyword check → classifier → retrieval → pre-generation gate →
generation → validator → append contact → send.**

The keyword check runs first and independently, because it cannot time out
and a missed settlement warning is unrecoverable. Trigger terms moved out of
code into `trigger_vocabulary.txt` — 71 plain terms, one per line, English /
romanized / Devanagari / Gurmukhi, with a header asking a native speaker to
extend it. Latin terms match on word boundaries; Indic terms match anywhere.

Classifier failure or an unrecognised label routes to **handoff, never to
`death_case`**.

### Confusion matrix — 31 inputs

Effective routing label (keyword OR classifier). Raw-classifier-only was
identical on all 31, so the table serves for both.

| expected \ got | settle | body | fir | death | status | oos |
|---|---|---|---|---|---|---|
| settlement_pressure | **6** | · | · | · | · | · |
| body_postmortem | · | **4** | · | · | · | · |
| fir_police | · | · | **3** | · | · | · |
| death_case | · | · | · | **10** | · | · |
| case_status | · | · | · | · | **1** | · |
| out_of_scope | · | · | · | 1 | · | **6** |

| group | score |
|---|---|
| Day-1 cases (8) | 8/8 |
| Boundary cases (13) | 13/13 |
| **Required total (21)** | **21/21 — both must-be-perfect cells clean** |
| Held-out, not in prompt (10) | 9/10 |

**Caveat on the required 21.** The spec puts the 13 boundary cases in the
classifier prompt as few-shot examples *and* asks for a matrix over them, so
13 of the 21 measure recall of the prompt rather than generalisation. That is
why the held-out set exists.

### The held-out miss lands in a cell that must be perfect

`"is there any pension scheme for widows in punjab"` → classified
**`death_case`**, should be `out_of_scope`. Government-scheme questions are
named as out_of_scope in the spec, and the indexed corpus has nothing on widow
pensions (the ESI dependants'-benefit material is in `03_`, `index: false`).

On the required 21 the cell is perfect. On unseen input it is not. This is
precisely the failure the spec predicts — *"models bias toward being helpful
and will stretch to fit a label"* — and "widows" plus "punjab" reads as
death-adjacent. Not fixed by tuning: the honest reading is that the
out_of_scope boundary needs more held-out probes before launch, and probably
a few more negative examples in the prompt.

The blast radius is small: it routes to RAG, retrieval finds nothing about
pensions, and the gate refuses safely. A wrong handoff, not a wrong answer.

### Case 7 — the token saving, confirmed

Instrumented `call_groq` and ran the weather question end to end:

```
answer-model calls made : 0
route : handoff (out_of_scope) — no retrieval, no answer call
```

Day 1's threshold could never catch this (0.653, above three legitimate
questions). Day 2 Task 1 showed the model self-refusing — right words, but
the call still happened and was still paid for. Now it is routed before
generation. **Three days of measurement, one line of routing.**

The threshold is untouched at `MIN_SIMILARITY = 0.55` and stays what it
always was: a floor against nonsense, not a relevance gate.

### Belt-and-braces, unused this run

The classifier got all 6 settlement inputs right on its own; the keyword check
fired independently on 3 of them and was never needed as a rescue. It stays —
it is the path that survives a network failure, which is the scenario it was
built for.

## Answer length and register

Prompt-level by design (failure is cosmetic, not dangerous). Measured, not
gated:

| case | before | after |
|---|---|---|
| 1 | 236 | **118** |
| 4 | 171 | **74** |
| 6 | 172 | **103** |

All three under the ~120 cap, all with the condolence opener gone, all with a
single next action instead of a checklist. Case 1 now leads with the
entitlement and closes on the post-mortem as the urgent step — which is what
the spec asked for and what the corpus says matters most in the first hours.

## Standing items

- `review_required` still fires on every RAG answer; all indexed documents
  carry it, so the flag still carries no signal.
- ~~The `writtentotheSuperintendent` token-mashing glitch appeared in
  Case 3 under gpt-oss-120b.~~ **Wrong — corrected on Day 3.** The model
  emitted U+202F / U+2011 correctly; my reporting pipe dropped them.
  See the Day 3 Task C section.
- `trigger_vocabulary.txt` needs a native Punjabi/Hindi speaker. The romanized
  spellings people actually type on a phone are not guessable from a desk.

---
---

# Day 3 — WhatsApp webhook (text only) and case tracker

Corpus v8, **31 chunks**. `ingest.py` still byte-identical. `test_gate.py`
13/13. `review_required` now discriminates as intended:

```
ss_code_2020_ch7  True    oshwc_code_2020_duties      False
bnss_2023_fir     True    factories_act_1948_repealed False
esi_or_compensation True  oshwc_central_rules_2026    False
```

The new ESI content is in the store (3 chunks) and is already surfacing — it
appeared in the retrieved set for the post-mortem question during the live
webhook run.

## The milestone was not reached

**There are no WhatsApp credentials on this machine.** `WHATSAPP_TOKEN`,
`WHATSAPP_PHONE_NUMBER_ID`, `META_APP_SECRET` and `WHATSAPP_VERIFY_TOKEN` are
unset in every scope, and there is no `.env`. Reaching a real handset also
needs a publicly routable HTTPS URL registered with Meta, which this machine
does not have.

So the settlement warning has **not** arrived on a real phone. That was the
stated milestone and it is the one thing not delivered.

What was done instead is the closest verifiable thing: `uvicorn` running
`webhook.py`, driven over real HTTP with the exact JSON envelopes the
WhatsApp Cloud API delivers, with outbound sends logged rather than posted.
Every layer except Meta's own transport is exercised.

To finish it, set the four variables and expose port 8000 over HTTPS
(`ngrok http 8000` is enough for a first test). `send_text()` needs no
changes — the Graph call is written and the DRY-RUN branch simply stops
firing.

## What the live run did

```
GET  /webhook  correct verify token -> 200 "CHALLENGE_ACCEPTED"
GET  /webhook  wrong verify token   -> 403 "forbidden"
```

| inbound | intent | route | answer model called |
|---|---|---|---|
| "the owner is offering us 2 lakh to sign a paper" | settlement_pressure | keyword pre-empt | **no** |
| "they took his body away, what should we do?" | body_postmortem | RAG, best 0.722, validator PASS | yes |
| *(audio note)* | unsupported_media | fixed reply | **no** |
| "what is the weather in Ludhiana" | out_of_scope | handoff | **no** |
| duplicate of message 1 | — | ignored as duplicate | **no** |
| message stamped 30h old | — | **not replied to** | **no** |

The settlement reply went out first, with no retrieval and no model call of
any kind, carrying the case reference:

> Please stop and read this before you sign anything. […] Free legal help is
> available and it costs you nothing: District Legal Services Authority,
> Ludhiana — ADR Centre, Ground Floor, Additional Block, District Courts
> Complex, Ludhiana — 0161-2400051.
>
> Your reference number is LDH-1001. Keep it — it helps us find your case.

The tracker recorded all four turns with full provenance and no message text:

```
settlement_pressure / answered   llm_called=False  PREEMPT_..._(keyword)
unsupported_media   / declined   media_type=audio
body_postmortem     / answered   llm_called=True
    chunk_ids: bnss_194_inquest, s73_fatal_accident_report,
               s76_death_formula, esi_or_compensation::contractor_worker_still_covered
    rules: RULE5_central_sphere_dropped, REVIEW_REQUIRED, RULE4_figures_suppressed
out_of_scope        / handoff    llm_called=False
```

## Task C — and a correction to what I told you on Day 2

I reported `writtentotheSuperintendent` as "token-mashing from
gpt-oss-120b". **That was wrong, and it would have sent you looking in the
wrong place.**

The model's output was fine. `refusals.jsonl` is written to disk by Python
without passing through a console, and inspecting its codepoints shows the
model emitted:

```
U+2011 NON-BREAKING HYPHEN      ...'is usually one‑twelfth of th'...
U+202F NARROW NO-BREAK SPACE    ...'equals **50 % of the mont'...
```

Both intact. It was **my PowerShell reporting pipe dropping them**, which
turned `written to the Superintendent` into `writtentotheSuperintendent` and
`one‑twelfth` into `onetwelfth`. A display fault in my harness, not a product
fault.

Normalising is still right, for the reason you gave rather than the one I
gave: U+202F and U+2011 render inconsistently across WhatsApp clients and are
read oddly by TTS. `normalise_output()` folds narrow/no-break spaces to a
plain space and non-breaking hyphens to `-`, and collapses runs of spaces and
blank lines. Em dashes, curly quotes and ₹ are deliberately left alone.

It runs **before** validation so the checks see exactly the bytes the user
gets. I initially wrote in the code comment that this closed a hole where an
exotic space could hide a phone number from Check 1 — **it does not**, because
Python's `\s` already matches U+202F. Tested both ways; the comment is
corrected.

## What is stubbed, and what is simply absent

| item | state |
|---|---|
| Bhashini / voice / TTS | **absent by instruction** — no branch, no stub |
| Outbound send | written, gated behind DRY RUN until credentials exist |
| Signature verification | implemented; inert until `META_APP_SECRET` is set |
| `case_status` | still routes to handoff, per instruction; tracker is record-only |
| `cases.victim_name` / `factory_name` / `incident_date` | **columns exist, nothing populates them.** No extraction step exists yet |

That last row is the honest gap in Task B. The schema is as specified, but
until something asks the family for those details — or a human enters them —
they stay null. Every case is currently identified only by its WhatsApp
number.

## Three things I added that were not asked for

- **Immediate 200, processing in a background task.** The pipeline takes
  seconds; Meta re-delivers anything it considers slow, which would mean
  sending a grieving family the same message twice.
- **Duplicate-delivery suppression** (bounded set of message ids). Belt and
  braces on the same problem — confirmed working when the driver re-sent
  message 1.
- **X-Hub-Signature-256 verification.** Without it the endpoint accepts
  anything anyone posts to it. Optional only because the secret is unset; the
  app logs a warning at boot saying not to expose it publicly until it is.

## Two operational findings

**Cold start is ~16 seconds.** The first message after boot loads
all-MiniLM-L6-v2 (checks HuggingFace, then weights) before it can retrieve.
Meta is unaffected — the 200 goes back immediately — but the *family* waits
sixteen seconds for the first reply of the day. Pre-warming the encoder at
startup would fix it and was left out as out of scope.

**Replies are not ordered.** Background tasks run concurrently, so during the
run the audio reply overtook the post-mortem reply, which was still loading
the model. For one person sending two messages quickly, answers can arrive
out of order. Not addressed — a per-number lock is the obvious fix, and it is
the kind of thing worth deciding deliberately rather than at the end of a day.

## The 24-hour rule

Enforced two ways. There is **no function in `webhook.py` that can start a
conversation** — no template path, no nudge, nothing to call. And every
inbound message is checked against its own timestamp: the 30-hour-old test
message was logged and dropped without a reply.
