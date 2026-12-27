# GitHub About text

Paste one of these into the **About** box on the repository page (click the gear
icon beside "About" on the right-hand side of the GitHub repo page).

GitHub's About field has a **350 character limit**. Character counts are given
below.

## Live link

**There is none.** The project has never been deployed. Leave the "Website"
field blank, or point it at the guide:

```
https://github.com/<your-username>/<your-repo>/blob/main/docs/PROJECT_GUIDE.md
```

Replace `<your-username>` and `<your-repo>` with your actual values. Leaving the
Website field empty is also fine and is more honest than linking a page that is
not a live demo.

## Recommended (263 characters)

```
WhatsApp legal-aid RAG bot for families of factory-accident victims. Metadata gates drop repealed law that ranks #1 by similarity (0.786); a deterministic output validator cut fabricated contact details from 3/8 answers to 0/8. Not deployed: pending legal review.
```

## Shorter (142 characters)

```
Legal-aid RAG bot that refuses rather than guesses: metadata gates drop repealed law ranking #1 by similarity. Fabricated contacts 3/8 to 0/8.
```

## Safety-angle version (224 characters)

```
A RAG assistant whose safety is deterministic, not prompt-based: 4 regex output checks cut fabricated contacts from 3/8 to 0/8, and metadata gates drop repealed law that similarity ranks first. Confidence intervals included.
```

## Systems-angle version (205 characters)

```
WhatsApp legal-aid bot: FastAPI, ChromaDB, Groq. HMAC webhook verification, sliding-window rate limiting, per-sender ordering, 101 passing assertions across 6 suites, no orchestration framework and no SDK.
```

## Suggested repository topics

Add these in the same About dialog, in the "Topics" field:

```
rag  retrieval-augmented-generation  chromadb  sentence-transformers  fastapi
groq  llm-safety  ai-safety  whatsapp-bot  legal-tech  python  vector-search
hallucination-mitigation  indian-law
```

## What not to put in the About line

| Avoid | Why |
|---|---|
| "100% accurate" | 8 of 8 has a 95% interval of 67.6% to 100%, and the set was not held out |
| "Eliminated hallucinations" | Only contact details were measured, n=8, upper bound 32.4% |
| "Production-ready" | Never deployed, never sent a real message, no legal sign-off |
| "AI-powered legal advice" | Nothing in the system verifies that the advice is legally correct |
