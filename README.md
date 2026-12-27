# Factory accident support bot — Ludhiana, Punjab

A WhatsApp assistant for families of factory-accident victims. Voice-first,
Hindi/Punjabi/English. Helps a grieving family understand their legal rights,
avoid being pressured into a bad settlement, and reach real legal aid.

**Read [`PROGRESS_SUMMARY.md`](PROGRESS_SUMMARY.md) first** — it is the whole
story in one page.

**Status:** knowledge base built and verified, retrieval and safety layers
working, routing built. Not deployed — no WhatsApp, no voice, and two legal
blockers remain before it goes near a real family.

The design rule: the bot answers **only** from a curated knowledge base of
verified law, and hands off to a human whenever it isn't certain. In a legal
crisis a confidently wrong answer is worse than no answer.

---

## Layout

    knowledge_base/
      01_compensation_ss_code_2020.md   SS Code Ch. VII + Sixth Schedule
      02_fir_bnss_2023.md               BNSS/BNS - FIR, s.194 inquest
      03_esi_fork_and_settlement.md     settlement flow (index: false)
      04_contacts_ludhiana.md           referral directory - VERIFY BY PHONE
      05_employer_duties_oshwc.md       OSHWC Code 2020
      06_factories_act_repealed.md      repealed - kept to explain the repeal
      07_oshwc_central_rules.md         Central sphere, dropped for Ludhiana
      08_intent_classification.md       routing spec (index: false)
      09_output_validation.md           validator spec (index: false)

    ingest.py               chunker, metadata, retrieval gates, Chroma writer
    classify.py             intent classification and routing
    query.py                retrieval, prompt assembly, output validator
    groq_client.py          shared transport: rate limiting, retry, typed failure
    server.py               WhatsApp webhook (FastAPI)
    whatsapp.py             Twilio transport: signatures, sending, splitting
    settlement_keywords.txt trigger vocabulary - edit this, not the code
    demo.html               interactive walkthrough of eight recorded runs

    test_gate.py            tests for the retrieval gate
    test_classify.py        routing tests + confusion matrix
    test_ratelimit.py       rate limiting, retry, and transport failure
    test_whatsapp.py        signature verification and message splitting
    test_server.py          webhook end to end (needs the full stack)
    metadata_schema.md      field definitions + Rules 1-7
    LEGAL_PARTNER_CHECKLIST.md   what a lawyer needs to sign off

## The pipeline

Order is the safety design, not an implementation detail:

    intent classification        keyword pre-empt, then classifier
      -> settlement pressure     fixed text, never reaches RAG
      -> out_of_scope            handoff, retrieval and LLM never called
      -> retrieve top-K
      -> hard metadata gates     repealed law dropped before similarity
      -> similarity threshold    a floor, not a relevance gate
      -> answer model
      -> output validator        what reaches the user, checked deterministically

## Run it

No dependencies needed for the parsing and routing layers:

```bash
python ingest.py --dry-run
```

```bash
python test_gate.py
```

```bash
python test_classify.py
```

```bash
python test_ratelimit.py
```

For live retrieval, install into a Python with wheels available (3.11 or 3.12
— 3.14 has no wheels for these yet) and embed the corpus:

```bash
py -3.11 -m pip install chromadb sentence-transformers
```

```bash
py -3.11 ingest.py
```

```bash
py -3.11 query.py --test
```

Answer generation additionally needs a Groq key. Without one the pipeline still
runs end to end and reports exactly where it stopped:

```bash
export GROQ_API_KEY=...
```

### Two things that will bite you

- **Re-run `ingest.py` after any corpus edit.** It rebuilds the index rather
  than upserting, on purpose: a chunk deleted from the corpus for a safety
  reason must actually leave the index.
- **Similarity scores do not transfer between embedders.** Every score recorded
  in the task write-ups was measured under sentence-transformers. Chroma's
  bundled ONNX fallback truncates at 256 tokens and scores materially lower on
  this corpus, so `MIN_SIMILARITY` has to be recalibrated if you run on it.

## WhatsApp

Copy `.env.example` to `.env` and fill it in. Never commit `.env`.

```bash
py -3.11 -m pip install fastapi uvicorn python-multipart httpx
```

```bash
py -3.11 -m uvicorn server:app --port 8010
```

Expose port 8010 publicly (ngrok, or the Twilio CLI) and paste `<public-url>/whatsapp`
into the Twilio sandbox's "When a message comes in" field. Check
`http://localhost:8010/health` first — it reports whether the credentials are the
right shape before a message arrives. Ask it on the laptop, not through the public
URL: over a tunnel the endpoint answers `{"ok": true}` and nothing more.

Two things about this layer are deliberate:

- **The webhook acknowledges immediately and answers out of band.** Twilio gives
  a webhook about fifteen seconds; this pipeline can take longer, because the
  free tier allows one or two answers a minute and requests queue rather than
  collide. So it sends the holding message, then the answer, as separate
  outbound messages.
- **Each message is answered on its own, with no conversation history.** That is
  a safety decision. The design rests on the model seeing nothing but retrieved,
  verified law; feeding earlier turns back in would put unverified text — the
  family's own guesses, anything a stranger forwarded them — into the context an
  answer is built from. What *is* remembered is which message IDs were handled,
  so a Twilio retry cannot produce a second answer.

## The demo

`demo.html` replays eight recorded runs side by side — what the family would
have received when the safety rules lived in the prompt, versus after a
deterministic validator was added — with the pipeline trace for each. Open it
in any browser; it has no dependencies and makes no network calls.

## Before anything reaches a family

1. Clear the two remaining `UNVERIFIED_BLOCKER`s in `01_` — the notified
   minimum under s.76(1)(a) and the wage ceiling under s.76(3). **The
   compensation calculator stays off until then, enforced in code.**
2. Get a lawyer to confirm s.89 (with s.74(7)) as the basis for the
   settlement warning. It ships uncited until they do.
3. Phone every contact in `04_` and set `verified_by_call`.
4. Have a native Punjabi/Hindi speaker extend `settlement_keywords.txt`.
5. Run the full confusion matrix in `test_classify.py` against a live key.
