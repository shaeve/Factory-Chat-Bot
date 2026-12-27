# Factory Accident Support Bot: project guide

A WhatsApp assistant for families of factory-accident victims in Ludhiana,
Punjab. It answers questions about compensation, FIRs, post-mortems and
settlement pressure using only a curated set of verified, in-force Indian law,
and hands the family to a human whenever it is not certain.

This guide is written so that after reading only this file you can explain the
project from the basics to full depth, and answer questions about it in an
interview or viva.

---

## How to read this guide

**Every factual claim is marked with where it came from.** This matters because
the project has been running since August 2026 and some of its own notes have
gone stale. The marks are:

| Mark | Meaning |
|---|---|
| `[run]` | I ran this on 27 December 2026 and watched the output. The number here is what it printed. |
| `[code]` | Read directly out of the source files. The file and line are given. |
| `[saved]` | Read from a result file committed in the repo (`live_run.json`, `TASK1_ANSWERS.md`, `TASK_A_ANSWERS.md`, `refusals.jsonl`). It was measured earlier, not now. |
| `[unverified]` | Stated somewhere in the project but not checked, or not checkable from here. Treat with care. |

Where a project note and the code disagree, this guide follows the code and
says so in the text. Section 12 lists every mismatch found.

**Three numbers that need care.** The corpus grew from 28 chunks to 31 after the
recorded runs in `TASK1_ANSWERS.md` and `TASK_A_ANSWERS.md` were captured, so
similarity scores shifted slightly. Where an older figure is quoted anywhere in
the project, this guide gives the current measured one next to it.

---

## Table of contents

| # | Section | What it covers |
|---|---|---|
| | [Read this first](#read-this-first) | Two pages. The whole project. |
| 1 | [Summary](#1-summary) | One minute, main results, spoken versions |
| 2 | [Problem statement](#2-problem-statement) | The problem, who has it, scope, non-goals |
| 3 | [Basics from zero](#3-basics-from-zero) | Every concept needed, including the maths |
| 4 | Models and algorithms | How each works, why chosen, alternatives |
| 5 | Data | Source, size, licence, quality, leakage |
| 6 | Training or fine-tuning | What was and was not trained, and why |
| 7 | Architecture | Diagram, components, data flow, file graph |
| 8 | Code walkthrough | Every file and important function |
| 9 | One real example, end to end | Actual output at each step |
| 10 | Evaluation | Metrics, formulas, baselines, what they miss |
| 11 | Design decisions and trade-offs | Each decision and what was given up |
| 12 | Challenges and bugs | Symptom, investigation, cause, fix, lesson |
| 13 | Improvements over time | First version to now, with numbers |
| 14 | Testing | What is tested and what is not |
| 15 | Frontend and design | The pages and a first-time user guide |
| 16 | Setup and deployment | Running it, every setting, host limits |
| 17 | Security, privacy, ethics, licences | Keys, user data, misuse, bias |
| 18 | Advantages, limitations, risks | Stated honestly |
| 19 | Future scope | Accuracy, scale, production path |
| 20 | Methods glossary | Every method, its proper name, where it lives |
| 21 | Interview questions | 60+, basic to advanced, with short answers |
| 22 | Resume material | A bank to draw from, with every number and term |
| 23 | Demo script | 3 to 5 minutes, and what to do if it breaks |
| 24 | Glossary and references | Terms in simple words, plus links |
| | [Answers to the section questions](#answers-to-the-section-questions) | All of them, at the end |
| | [Appendix: what was verified, and what was not](#appendix-verification) | How each claim was checked, the gaps, and where the code and the notes disagree |

Every claim marked `[run]` was measured on 27 December 2026 on the machine the
project lives on. Nothing in this guide is estimated or recalled.

---

<a name="read-this-first"></a>

# Read this first

## What it is

A question-answering bot for families whose relative has died in a factory
accident in Ludhiana. The family sends a WhatsApp message in plain language
("the owner is offering us 2 lakh to sign a paper", "the police are refusing to
write the FIR"). The bot replies with what the law actually says, in short
sentences, and gives them the phone number of free legal aid.

It is built on **RAG**, which stands for retrieval-augmented generation. That
means the system looks up relevant passages from a fixed document collection
first, then asks a language model to answer using only those passages. The model
is never allowed to answer from its own memory. Section 3 explains this properly.

## The one rule everything follows

> In a legal crisis, a confidently wrong answer is worse than no answer.

A widow told the wrong compensation figure, or sent to the wrong office, loses
months she does not have. So the bot refuses often and on purpose. Almost all
the engineering in this project exists to make that rule hold, because asking a
language model nicely to follow it does not work.

## Why it is not just "ChatGPT with documents"

Three measurements drove the design. All three were re-measured on 27 December
2026 and still hold.

**1. The most relevant chunk can be the most dangerous one.** On the question
"what does the Factories Act say the factory must do", the highest-scoring
passage in the entire collection is from the Factories Act 1948, which was
repealed on 21 November 2025. It scores 0.7863, higher than any other passage
for any other test question `[run]`. A system that simply picks the best match
would quote dead law to a grieving family with total confidence. This project
drops it before scoring is even consulted.

**2. Similarity cannot tell you whether a question is in scope.** "What is the
weather in Ludhiana" scores 0.6684 against this legal collection. "How much
money will we get exactly", which is a real question the bot must answer, scores
0.6078 `[run]`. The off-topic question scores **higher**. Both sit above the
0.55 floor `[code: query.py:59]`. So no threshold, however tuned, separates them.
Scope is decided by a separate classifier instead.

**3. Prompt rules are requests, not guarantees.** With the safety rules written
into the prompt and nothing else, the model invented fake contact details in 3
of the 8 recorded test cases, and stated a rupee figure the prompt had
explicitly forbidden `[saved: TASK1_ANSWERS.md]`. After a deterministic
validator was added that checks the generated text before it is sent, invented
contact details dropped to zero across all 8 `[saved: TASK_A_ANSWERS.md]`.

Those three facts are the argument of the project. Everything in the
architecture follows from them.

## The pipeline in one picture

```mermaid
flowchart TD
    A["Family's message"] --> B{"Intent classification<br/>classify.py"}
    B -->|settlement pressure| C["Fixed pre-approved text.<br/>Never reaches the model."]
    B -->|out of scope| D["Handoff to legal aid.<br/>Retrieval and model never called."]
    B -->|real legal question| E["Retrieve top 5 passages<br/>ChromaDB + all-MiniLM-L6-v2"]
    E --> F{"Metadata gates<br/>ingest.apply_filters"}
    F -->|"repealed, wrong sphere,<br/>design doc, contacts"| D
    F -->|survivors| G{"Similarity floor 0.55"}
    G -->|below| D
    G -->|above| H["Answer model<br/>Groq gpt-oss-120b"]
    H --> I{"Output validator<br/>query.validate_answer"}
    I -->|fails any check| J["Handoff, answer discarded,<br/>refusal logged"]
    I -->|passes| K["Answer, plus verified<br/>contact added by code"]
```

The order is the safety design, not an implementation detail. The metadata gates
sit **before** the similarity score so a repealed passage cannot score its way
through. The score sits **before** the model so a weak context is never written
from. The validator sits **after** the model because that is the only place you
can check what the user will actually read.

## The main results

| What was measured | Result | Source |
|---|---|---|
| Automated test assertions | **101 pass, 0 fail**, 18 skipped by design | `[run]` |
| Pipeline test cases, end to end | **8 of 8** behaved as specified | `[saved: live_run.json]` |
| Intent routing confusion matrix | **22 of 22**, no misroutes | `[run]` |
| Invented contact details, prompt rules only | **3 of 8** cases | `[saved: TASK1_ANSWERS.md]` |
| Invented contact details, with validator | **0 of 8** cases | `[saved: TASK_A_ANSWERS.md]` |
| Repealed-law passage on its own question | rank **#1**, score **0.7863**, dropped by gate | `[run]` |
| Off-topic vs real question | **0.6684** vs **0.6078**, inverted | `[run]` |
| Answer length, generated answers | **87 to 144 words**, from 165 to 268 before | `[saved]` |
| Knowledge base size | **31 passages** from 10 source documents | `[run]` |

## Status, honestly

The bot works end to end on a laptop. It is **not deployed and has never sent a
message to a real family.** Four things block that:

1. **No hosted instance.** It runs locally. Render's free tier was ruled out
   because it forces a weaker text encoder that leaves two thirds of the
   collection unreadable (section 16 explains).
2. **WhatsApp delivery is wired but untested.** Credentials are set and the
   right shape, but no real message has gone through `[code]`.
3. **Two legal blockers in the law itself.** The compensation formula is in the
   Act, but the minimum amount and wage ceiling are set by government
   notifications that are not in the Act and have not been found. Until they
   are, the bot explains the method and refuses to state a total. This is
   enforced in code, not by the prompt.
4. **A lawyer has not signed it off.** Non-negotiable.

## The live link

**There is none.** The project runs on a laptop. Start it with `run_demo.bat`,
which opens `http://localhost:8010`. For a live call there is an ngrok tunnel
option (`share_demo.bat`), but that only answers while the laptop and the tunnel
are both running, so it is not a link you can put on a resume.

---

<a name="1-summary"></a>

# 1. Summary

## The project in one minute

Families of factory-accident victims in Ludhiana face a legal process they have
never seen before, on the worst week of their lives, usually while an employer
is pressing them to sign a settlement. The information they need exists, but it
is spread across four separate Indian statutes, two of which replaced older acts
only in November 2025, so most advice online is now wrong.

This bot answers their questions over WhatsApp. It is a retrieval-augmented
generation system: it searches a collection of 31 verified passages of current
law, then has a language model write a short answer using only those passages.

The difference from a normal RAG chatbot is the safety machinery around it. Each
passage carries metadata saying whether the law is in force, whether the source
is a primary statute or someone's blog, which jurisdiction it applies to, and
whether each individual fact inside it has been verified. Hard rules filter on
that metadata **before** any relevance scoring happens. A separate classifier
decides whether a question is in scope at all. Messages about settlement
pressure skip the model entirely and get fixed pre-approved text, because the
harm there is irreversible: a signature cannot be un-signed. And every generated
answer is checked by a deterministic validator before it is sent, which catches
invented phone numbers, invented section numbers and unsupported figures.

When any of that fails, the bot says it does not know and gives the family the
phone number of the District Legal Services Authority.

## Main results

See the table in "Read this first" above. The three that matter most in an
interview:

- The highest-scoring passage in the whole collection, for the question it is
  most relevant to, is **repealed law**. Pure relevance ranking would quote it.
- An **off-topic question outscores a real one**, so no similarity threshold can
  decide scope.
- Prompt rules alone let the model invent contact details in **3 of 8** cases.
  A deterministic validator took that to **0 of 8**.

## Live link

None. Runs locally. See "Read this first" above.

## The 30-second spoken explanation

> It is a WhatsApp bot for families of factory-accident victims in Ludhiana. It
> answers legal questions about compensation and FIRs, but only from a curated
> set of verified, in-force law, and it hands off to a human whenever it is not
> sure.
>
> The interesting part is what I had to build to make that safe. I measured that
> the single most relevant passage for one of my test questions was from a
> repealed Act, scoring higher than anything else in the collection. And an
> off-topic question about the weather scored higher than a real question about
> compensation. So relevance scoring alone would have been actively dangerous. I
> replaced it with hard metadata filters that run before scoring, a separate
> intent classifier for scope, and a deterministic validator that checks the
> generated answer before it is sent. That last one took invented contact details
> from three of eight test cases down to zero.

## The 2-minute spoken explanation

> **The problem.** In Ludhiana there are thousands of small factories. When
> someone dies in an accident, the family has to deal with an FIR, a post-mortem
> and a compensation claim, usually within days, usually while the employer is
> offering cash to sign a paper. The law they need was rewritten in November
> 2025: the Factories Act 1948 and the Employees' Compensation Act 1923 were
> both repealed and replaced by new labour codes. So almost everything online is
> now wrong, including law-firm blog posts that still cite repealed sections.
>
> **What I built.** A WhatsApp bot that answers only from a curated collection of
> current law. It is RAG, so it retrieves passages first and then has a model
> write from them. I built the corpus myself from gazette sources after auditing
> the material I was given and finding that two of five sources were dead law,
> one was a blog post citing five repealed sections, and one was a FAQ page that
> actually omitted factory workers from its coverage list.
>
> **Why it is not a normal chatbot.** I measured three things that broke the
> obvious design. First, on the question "what does the Factories Act say", the
> top-scoring passage in my whole collection was the repealed Factories Act
> itself, at 0.786. Pure relevance would have quoted dead law confidently.
> Second, "what is the weather in Ludhiana" scored 0.668 while a real
> compensation question scored 0.608, so the bands are inverted and no threshold
> separates in-scope from out-of-scope. Third, with the safety rules only in the
> prompt, the model invented fake legal-aid email addresses in three of my eight
> test cases.
>
> **So the design is three gates, not one.** Metadata filters that drop repealed
> law, wrong jurisdiction and unverified figures, and they run before scoring is
> even looked at. A separate classifier that decides scope, with an offline
> keyword layer in front of it so that settlement-pressure messages are caught
> even if the network is down. And a deterministic output validator that checks
> the generated text for invented phone numbers, ungrounded section numbers and
> unsupported figures, and throws the answer away if any check fails. The
> verified contact number is added by code afterwards, so it never passes
> through the model and the model cannot corrupt it.
>
> **Where it stands.** 101 test assertions pass. Eight pipeline cases behave as
> specified, and the routing matrix is 22 of 22. It is not deployed, and it has
> never messaged a real family, because a lawyer has not signed it off and two
> figures in the compensation formula are set by government notifications I
> could not find. The bot refuses to state a total until they are, and that
> refusal is enforced in code rather than in the prompt.

## Questions on this section

1. Why can a similarity threshold not be used to decide whether a question is in
   scope? Give the measurement.
2. What is the single most dangerous passage in the knowledge base, and what
   stops it from being used?
3. The bot has never sent a message to a real family. Name two of the four
   things blocking that.

---

<a name="2-problem-statement"></a>

# 2. Problem statement

## The problem

Ludhiana is an industrial city in Punjab with a very large number of small
manufacturing units. When a worker dies in an accident there, the family has to
do several difficult things quickly, in a system they have never dealt with:

- Get an FIR registered, which the police sometimes resist, or register under a
  lighter section than the facts support.
- Understand the inquest and post-mortem process, which is the most
  time-critical step. The window is hours, not days. If the body is released and
  cremated without a post-mortem, the medical evidence of how the person died is
  gone permanently.
- Work out what compensation they are owed, from which law, and from whom. This
  is genuinely complicated: whether the worker was covered by state insurance or
  by employer's compensation changes the whole route, and a worker hired through
  a labour contractor (a *thekedar*) has a different chain of liability.
- Resist settlement pressure. Employers commonly offer cash quickly, with a
  paper to sign or a thumb impression to give, framed as "full and final".

They are doing all of this while grieving.

## Who has this problem

The direct users are family members of a worker who has died in a factory
accident in or near Ludhiana. Practically, that usually means a widow, a parent,
or an adult child. Important facts about them, which shaped the design:

- Many have low literacy, or read Punjabi and Hindi more comfortably than
  English.
- Many will have the message read aloud to them by a neighbour or relative, or
  will want it as audio.
- They are using WhatsApp on a phone, often a shared one. WhatsApp is the
  default messaging surface in the region, so the bot goes where they already
  are rather than asking them to install something.
- They are in the worst week of their life and cannot hold a long checklist.

A second, indirect user is the legal-aid volunteer or lawyer who picks up the
case after the handoff. They need to know what the family was already told and
on what legal basis, which is why provenance is logged.

## Why it matters

Three reasons, in order of how much they drove the design.

**1. A wrong answer here causes real, often irreversible harm.** If the bot
states a compensation figure that turns out to be too low, and the family
accepts a settlement on that basis, there is frequently no way back: a signed
"full and final" agreement is intended to be final. If the bot gives the wrong
office, the family loses days. If it cites a repealed section, a police station
can reject their complaint on that basis.

**2. The law changed recently and the internet has not caught up.** On 21
November 2025 the Factories Act 1948 and the Employees' Compensation Act 1923
were both repealed and replaced by the new labour codes `[code: knowledge_base
frontmatter]`. Most advice a family will find by searching is now wrong, and
some of it is wrong in a way that looks authoritative, for example a law firm's
blog post citing the correct-sounding but repealed criminal procedure sections.

**3. Nobody is going to proofread each answer.** A human-reviewed service does
not scale to a WhatsApp number that anyone can message at 2am. So the safety has
to be structural: built into what the system is allowed to do, not into a
reviewer's attention.

## Objectives

What the project set out to achieve, in the order the work actually happened:

1. Build a knowledge base of **current, in-force** law relevant to a factory
   death in Punjab, verified against primary gazette sources, with enough
   metadata attached that a machine can tell dead law from live law.
2. Make retrieval refuse safely. A passage that is repealed, or from the wrong
   jurisdiction, or whose figures are unverified, must not be able to influence
   an answer, no matter how relevant it looks.
3. Route by intent before retrieving, so that out-of-scope questions never reach
   the model, and settlement-pressure messages get fixed pre-approved words.
4. Check the generated answer deterministically before the family sees it.
5. Log enough provenance that a lawyer can audit which law produced which
   answer, without reading a transcript of what the family said.
6. Deliver over WhatsApp, which is where the users already are.

## Scope

**In scope.** Questions about:

- Compensation after a workplace death: the method, who is liable, deadlines.
- FIR registration and what to do when the police refuse or apply a light
  section.
- The body, the inquest, the post-mortem, and the time pressure around them.
- Settlement pressure: being asked to sign, take cash, or give a thumb
  impression.
- Whether the state insurance route or the employer's compensation route
  applies.
- Asking what is happening with the family's own case (routed to a human).

**Geographic scope** is Ludhiana district, Punjab. This is not cosmetic. Indian
labour law has a *sphere* concept: some rules are made by the Central Government
and apply only to establishments it controls, such as mines and railways, while
others apply through the state. A Central-sphere rule is wrong for a Ludhiana
garment factory, so the retrieval gate drops Central-sphere passages unless the
case is confirmed to be one `[code: ingest.py:302]`.

## What the project deliberately does not do

This list is as important as the scope, and most items are enforced in code
rather than left to the prompt.

| Not done | Why |
|---|---|
| **State a compensation total.** | The formula is in the Act (half of monthly wages, multiplied by an age factor), but the minimum amount and the wage ceiling are set by government notifications that are not in the Act and were not found. Without them any total would be a guess. The bot explains the method and refuses the number. Enforced in code `[code: ingest.py:316]`. |
| **Answer in Hindi or Punjabi.** | The output validator checks the English text. Machine-translating after validation would put unchecked words in front of a family. Voice *input* would be safe; output is not. |
| **Remember the conversation.** | Each message is answered on its own. Feeding earlier turns back in would put unverified text into the context an answer is built from, including the family's own guesses and anything a stranger forwarded them `[code: server.py:19]`. |
| **Generate a contact number.** | Contacts are looked up and pasted in by code after validation. They never enter the model's context, so the model cannot corrupt them `[code: query.py:117]`. |
| **Cite the settlement provision.** | The old protection was repealed and the new code protects families differently. A lawyer must confirm the basis before the bot cites anything, so the settlement warning currently ships uncited. |
| **Help with injury, or a missing worker.** | Nothing in the collection addresses those, so the classifier routes them out of scope and to a human. Improvising would be worse than a handoff `[code: classify.py:139]`. |
| **Handle voice notes, images or documents.** | It replies explaining it can only read typed messages, apologises for its own limit rather than the sender's, and gives the human number in the same breath `[code: server.py:65]`. |
| **Collect personal details.** | The database has columns for victim name, factory name and incident date, and they are deliberately never filled. They pair with document generation, which is not built. Collecting data because a column exists is the failure mode being avoided `[code: tracker.py:19]`. |

## Questions on this section

1. What is the *sphere* concept in Indian labour law, and why does it change what
   the bot is allowed to retrieve for a Ludhiana factory?
2. The bot can explain how compensation is calculated but refuses to state the
   total. What exactly is missing, and why is refusing better than estimating?
3. Why does the bot answer each message with no memory of previous ones? Name the
   specific risk.

---

<a name="3-basics-from-zero"></a>

# 3. Basics from zero

This section assumes no background. Every concept the project uses is explained
here, with the maths in small steps. If you already know RAG and embeddings, you
can skim to 3.6.

## 3.1 What a large language model is, and what it cannot be trusted with

A **large language model** (LLM) is a program trained on a very large amount of
text to predict what word comes next. Trained at scale, that simple objective
produces something that can write fluent, relevant prose and follow
instructions.

Two properties matter here.

**It is fluent whether or not it is right.** The model has no separate signal for
"I know this" and "I am making this up". It produces the most plausible
continuation either way. When it produces something false that reads as
confident, that is called a **hallucination**. In this project a hallucination
is not an annoyance, it is the main hazard: a fabricated phone number for a legal
aid office sends a grieving family to a number that does not exist.

**Its knowledge is frozen and undated.** A model is trained up to some cutoff. It
does not know what was repealed last November, and it cannot tell you which of
its beliefs are out of date. For this project that is disqualifying on its own,
because the relevant Indian law changed on 21 November 2025.

This is why the model here is never asked what the law says. It is only asked to
rewrite passages it is handed.

## 3.2 What RAG is

**RAG** means retrieval-augmented generation. It has two steps:

1. **Retrieve.** Search a fixed collection of documents for passages relevant to
   the question.
2. **Generate.** Give those passages to the language model and ask it to answer
   using only them.

The point is that the facts come from the collection, which you control and can
verify, and the model only supplies the writing. If the collection contains only
law you have checked against a gazette, then in principle the answer can only
contain law you have checked.

"In principle" is doing a lot of work in that sentence, and most of this project
is about the gap between the principle and what actually happens. The model can
still ignore the passages, blend in its own memory, or invent details that were
never in them. Sections 3.7 and 10 cover how that was measured and closed.

## 3.3 What an embedding is

To search by meaning rather than by keyword, you need to turn text into numbers.
An **embedding** is a list of numbers that represents a piece of text, arranged
so that texts with similar meanings get similar lists.

This project uses a model called **all-MiniLM-L6-v2** `[code: ingest.py:45]`,
which turns any piece of text into a list of **384 numbers**. That list is called
a **vector**. You can think of it as coordinates for the text in a space with 384
axes. Two texts about police refusing to register a complaint land near each
other in that space, even if they share no words.

A small worked example, using 3 numbers instead of 384 so it fits on a page.
Suppose the embedding model gave us:

| Text | Vector |
|---|---|
| "the police will not file my complaint" | (0.8, 0.5, 0.1) |
| "the thana is refusing to register an FIR" | (0.7, 0.6, 0.2) |
| "what is the weather today" | (0.1, 0.2, 0.9) |

The first two are close together. The third is far away. Nothing about the words
themselves did that, since "police" and "thana" share no letters. The embedding
model learned during training that they occur in similar contexts.

## 3.4 Measuring closeness: cosine similarity, step by step

The usual way to measure "close" for embeddings is **cosine similarity**. It
measures the angle between two vectors and ignores their length. Two vectors
pointing the same way score 1.0. At right angles, 0.0. Opposite, -1.0.

The formula is:

$$\text{cosine}(a, b) = \frac{a \cdot b}{\|a\| \, \|b\|}$$

Broken into steps, with the first two vectors from the table above,
$a = (0.8, 0.5, 0.1)$ and $b = (0.7, 0.6, 0.2)$:

**Step 1: the dot product** $a \cdot b$. Multiply matching positions, then add.

$$(0.8 \times 0.7) + (0.5 \times 0.6) + (0.1 \times 0.2) = 0.56 + 0.30 + 0.02 = 0.88$$

**Step 2: the length of each vector** $\|a\|$. Square each number, add, take the
square root.

$$\|a\| = \sqrt{0.8^2 + 0.5^2 + 0.1^2} = \sqrt{0.64 + 0.25 + 0.01} = \sqrt{0.90} = 0.9487$$

$$\|b\| = \sqrt{0.7^2 + 0.6^2 + 0.2^2} = \sqrt{0.49 + 0.36 + 0.04} = \sqrt{0.89} = 0.9434$$

**Step 3: divide.**

$$\text{cosine}(a, b) = \frac{0.88}{0.9487 \times 0.9434} = \frac{0.88}{0.8950} = 0.983$$

So 0.983, very close. Doing the same for the weather vector against the first
gives 0.307, which is far. That is the whole mechanism of semantic search.

### How this project actually gets that number

There is a wrinkle worth understanding, because it appears in the code.

ChromaDB, the database used here, measures distance by default using **squared
L2** distance, which is straight-line distance squared, not cosine similarity.
So the code converts `[code: query.py:224]`:

```python
def similarity(distance: float) -> float:
    return 1.0 - distance / 2.0
```

Why that works: all-MiniLM-L6-v2 produces **unit-norm** vectors, meaning every
vector has length exactly 1. When both lengths are 1, the squared distance and
the cosine are tied together exactly:

$$d^2 = \|a - b\|^2 = \|a\|^2 + \|b\|^2 - 2(a \cdot b) = 1 + 1 - 2\cos = 2 - 2\cos$$

Rearranging gives $\cos = 1 - d^2/2$, which is the line of code above. So the
similarity numbers quoted throughout this guide are genuine cosine similarities,
recovered from the distance the database reports.

**A worked check.** For the "husband died" question, the top passage came back
with similarity 0.7727 `[run]`. Working backwards, Chroma's reported distance
must have been $2 - 2(0.7727) = 0.4546$.

## 3.5 What a vector database does

A **vector database** stores embeddings and finds the nearest ones to a query
quickly. This project uses **ChromaDB**, running locally as a folder of files,
with no server.

The flow is:

1. Every passage in the knowledge base is embedded once, in advance, and stored
   with its metadata. That step is called **ingestion** and lives in `ingest.py`.
2. At question time, the question is embedded with the **same** model, and the
   database returns the nearest stored passages.

The "same model" part is not a detail. An index built with one encoder and
queried with another produces numbers that look fine and mean nothing. Section
12 covers the real bug this caused.

## 3.6 Chunking, and why it is a safety decision here

Documents are too long to embed whole, so they are split into **chunks**. Most
RAG systems split by character count with some overlap.

This project does not. It splits on explicit markers written into the source
files by hand `[code: ingest.py:191]`:

```
## chunk: s76_death_formula
```

Each chunk is one legal provision, with a name. That choice costs effort and
buys two things.

**Citations stay honest.** If a chunk is exactly "section 76, the death
compensation formula", then an answer built from it can name that section and the
claim is checkable. A chunk that straddles two provisions cannot be cited
precisely.

**Metadata can be per-provision.** This is the one that matters. A single source
file can contain one provision that has been fully verified and another whose
figures have not. Automatic splitting would mix them. Explicit chunking lets each
provision carry its own verification level, and lets the gate refuse at the level
of a single fact rather than a whole document.

Current size: **31 chunks from 10 source files** `[run]`. Four of the ten files
are marked `index: false` and are never embedded at all: two design documents,
the settlement flow, and the contacts directory `[run]`.

## 3.7 Metadata, and gating on it

Every chunk carries structured fields. The ones that control behaviour are:

| Field | What it says | Allowed values |
|---|---|---|
| `status` | Is this law in force? | `in_force`, `repealed`, `draft`, `design_doc`, `unknown` |
| `source_type` | What kind of source is this? | `primary` (the statute), `secondary` (commentary), `directory` (contacts), `derived` (project's own design) |
| `sphere` | Which government's rules? | `national`, `central`, `state` |
| `verification` | Has a human checked it? | `verified_primary`, `verified_secondary`, `derived`, `mixed`, `UNVERIFIED`, `UNVERIFIED_BLOCKER` |
| `index` | Should it be embedded at all? | true / false |

`[code: ingest.py:31-43]`

Unknown values are **rejected, not corrected**. A file whose `status` is a typo
is refused at ingest with an error rather than being defaulted to something
plausible `[code: ingest.py:232]`. The reasoning: a chunk that cannot be
classified is exactly the chunk you do not want silently entering a legal corpus.

**Gating** means filtering on these fields. The key design decision is *when*.
The gates run **before** the similarity score is consulted `[code:
ingest.py:286]`. A repealed passage is removed from consideration whatever it
scored. This is the direct answer to measurement 1 in "Read this first": the
repealed Factories Act chunk ranks #1 at 0.7863 and is dropped anyway.

The relevant code is short enough to read in full:

```python
for c in hits:
    if c.status == "repealed" and not historical:
        triggered.append(f"RULE1_repealed_dropped:{c.chunk_id}")
        continue
    if not c.index:
        triggered.append(f"RULE2_design_doc_dropped:{c.chunk_id}")
        continue
    if c.sphere == "central" and not confirmed_central_sphere:
        triggered.append(f"RULE5_central_sphere_dropped:{c.chunk_id}")
        continue
    kept.append(c)
```

Note that every drop is **recorded**, not just performed. The rule name and the
chunk that triggered it travel with the answer, which is what makes an audit
possible.

## 3.8 Intent classification

**Classification** means putting an input into one of a fixed set of categories.
Here the categories are six intents `[code: classify.py:47-54]`:

| Label | Meaning | Where it goes |
|---|---|---|
| `settlement_pressure` | Being pushed to sign, take cash, give a thumb impression | Fixed text. No retrieval, no model. |
| `body_postmortem` | The body, inquest, post-mortem, cremation | RAG |
| `fir_police` | Filing an FIR, police refusing, which section applied | RAG |
| `death_case` | Compensation, employer duty, contractor liability | RAG |
| `case_status` | Asking about their own case | Handoff to a human |
| `out_of_scope` | Anything else | Handoff to a human |

Two layers decide this, in order.

**Layer 1 is offline keyword matching**, for settlement pressure only. It reads
80 trigger phrases from a plain text file, 54 in English and 26 in Hindi or
Punjabi script `[run]`. No network call.

**Layer 2 is a language model classifier**, for everything else.

The keyword layer runs **before** the classifier, not instead of it. The reason
is in the code comment `[code: classify.py:20]`: the classifier is a network
call and can time out, rate-limit, or return junk; the keyword check cannot.
Settlement pressure is the one intent where a miss is unrecoverable, because a
signature cannot be un-signed, so it gets a path that does not depend on the
network being up.

There is a matching decision about what to do when the classifier fails. The
fallback is **not** "hand off to a human". It is `death_case`, which goes to RAG
`[code: classify.py:73]`. The reasoning: retrieval and the metadata gates refuse
safely on their own, whereas a handoff triggered by a transport blip silences a
family who asked a real question. Settlement pressure is already covered by the
layer above, so the risky case is not exposed by this choice.

## 3.9 Prompting, and why it is not enough

A **system prompt** is instructions given to the model before the user's
question. This project's prompt contains numbered rules: answer only from the
context, never write a phone number, do not state a rupee figure unless it
appears word for word in the context, keep it under 120 words, and so on `[code:
query.py:126]`.

Two of those rules are swapped in and out depending on what the gates allowed
`[code: query.py:479]`. If any surviving chunk is marked `UNVERIFIED_BLOCKER`,
the prompt gets the stricter version:

> Do NOT state any rupee amount or calculated figure.

Otherwise it gets the permissive one:

> You may repeat a rupee amount only if it appears verbatim in the CONTEXT.

This is real and it works most of the time. It is also not a guarantee, which
was measured: with these rules and nothing else, the model wrote a rupee figure
the prompt forbade, and invented contact details in 3 of 8 cases `[saved:
TASK1_ANSWERS.md]`. A prompt is a request.

## 3.10 Deterministic validation

**Deterministic** means the same input always produces the same output, with no
model involved. The output validator is a set of regular-expression checks run
on the model's text before anything is sent `[code: query.py:313]`.

There are four checks:

| Check | What it looks for | Why |
|---|---|---|
| CHECK1 | Any email, URL, or digit run of 7 or more digits | The model must never supply contact details. The real one is added by code afterwards. |
| CHECK3 | A section number or Act name that does not appear in the retrieved context | Catches invented citations. Runs before CHECK2 so an invented "Section 999" is reported as a citation failure, which keeps the refusal log diagnostic. |
| CHECK2 | Any number in the answer that does not appear verbatim in the context | Catches invented and calculated figures. |
| CHECK4 | Nothing. It logs the refusal to `refusals.jsonl`. | A refusal means the knowledge base has a gap, and that is evidence, not a win. |

Any failure means the answer is **discarded entirely** and the handoff is sent
instead. There is no partial send and no repair attempt.

Two details in there are worth knowing because they are easy to get wrong.

**Commas are excluded from the phone-number pattern** `[code: query.py:281]`. In
Indian money formatting, 15,000 is a rupee figure. If commas counted as
phone-like separators, that would read as a 5-digit run inside a longer one and
risk false positives on money. So the digit-run pattern allows spaces, brackets,
dots and hyphens, but not commas.

**Section numbers are compared as numbers, not as strings** `[code:
query.py:332]`. The corpus writes `s.85(4)`; a model writes `Section 85(4)`.
Refusing on notation would reject correct citations while missing the actual
risk, which is invention.

## 3.11 Rate limits and why they are in the design

The answer model runs on Groq's free tier, which allows roughly 30 requests and
8,000 tokens per minute per organisation `[code: groq_client.py:39]`. A **token**
is roughly four characters of English. Every prompt here carries five chunks of
statute, so tokens run out long before requests do.

Two consequences shaped the code.

**Budget is reserved before the request goes out**, not recorded after it returns
`[code: groq_client.py:70]`. Two messages arriving together would otherwise both
see an empty window and both fire.

**The models used here are reasoning models.** They generate hidden reasoning
before the answer, and those hidden tokens come out of the same `max_tokens`
budget without ever appearing in the response. This caused a real and subtle
bug, covered in section 12.

## 3.12 The specific technologies, named

| Thing | What it is | Where |
|---|---|---|
| **ChromaDB** 1.5.9 | Local vector database, stored as a folder | `chroma/` |
| **all-MiniLM-L6-v2** | Embedding model, 384 dimensions | via sentence-transformers 5.7.0 |
| **sentence-transformers** | Library that runs the embedding model | `requirements.txt` |
| **Groq** | API that runs open models fast | called over plain `urllib`, no SDK |
| **openai/gpt-oss-120b** | The answer model | `[code: query.py:86]` |
| **openai/gpt-oss-20b** | The classifier model, smaller so it stays off the answer model's quota | `[code: query.py:87]` |
| **FastAPI** 0.141.1 | Web framework serving the chat page and webhooks | `server.py` |
| **SQLite** | Case database, one file | `cases.db` |
| **Meta WhatsApp Cloud API** | Preferred message transport | `meta_whatsapp.py` |
| **Twilio** | Fallback transport, blocked on a trial account | `whatsapp.py` |

One deliberate absence: there is no LangChain, no LlamaIndex, and no Groq SDK.
Groq is called with about forty lines of standard-library `urllib` `[code:
groq_client.py]`. The stated reason is that the argument of the project is that
its moving parts are few and inspectable, and a framework would hide the exact
ordering that the safety depends on.

## Questions on this section

1. ChromaDB returns a squared L2 distance, but this project quotes cosine
   similarities. Why is `1 - distance/2` a valid conversion here, and what
   property of the embedding model does it depend on?
2. Why is the knowledge base chunked by hand on `## chunk:` markers instead of
   by character count? Give the safety reason, not the citation reason.
3. When the classifier fails, the fallback routes to `death_case` rather than to
   a human handoff. Explain why that is the safer choice here.

---

<a name="4-models-and-algorithms"></a>

# 4. Models and algorithms

Eight distinct pieces of machinery decide what the family reads. Three are
models. Five are plain algorithms. The project's claim is that the plain
algorithms carry the safety and the models only carry the language, so each is
described with what happens when it fails.

## 4.1 all-MiniLM-L6-v2, the embedding model

**What it is.** A sentence encoder. It takes a piece of text and returns 384
numbers that represent its meaning `[code: ingest.py:45]`.

**How it works.** It is a 6-layer transformer, a cut-down version of BERT. Text
is split into word pieces, each piece becomes a vector, the layers let every
piece look at every other piece, and the output vectors are averaged into one
vector for the whole text. That averaging step is called **mean pooling**. The
model was then trained on over a billion sentence pairs so that pairs meaning
the same thing end up close together. The output is **unit-norm**, which is the
property section 3.4 relies on to recover cosine similarity from the distance
Chroma reports.

**Why it was chosen.**

- It runs locally on a laptop CPU, so no text leaves the machine during
  retrieval. For a service handling what a grieving family types, that is worth
  real performance.
- It is small, roughly 90 MB, and loads in about 30 seconds cold and 14 seconds
  warm on this machine `[run, measured earlier in this project]`.
- It is free and has no rate limit, unlike an embedding API.

**Weaknesses, honestly.**

| Weakness | What it means here |
|---|---|
| **A 256-token input window, and the ONNX build truncates at 128.** | 28 of the 31 chunks are longer than 128 tokens. Median chunk is 300, longest 1160 `[run]`. On the fallback encoder only 33.5% of the corpus is ever embedded `[run]`. |
| **It is a general-purpose encoder, not a legal one.** | It has no idea that "repealed" is a fatal property. It will happily rank dead law first, which is exactly what it does. |
| **English only, in practice.** | The corpus is English. A Hindi or Punjabi question is embedded by a model that was not trained for it. |
| **384 dimensions is small.** | Less room to separate fine distinctions than a 768 or 1536 dimensional model. |

**Alternatives, and why not.**

| Alternative | Trade-off |
|---|---|
| `all-mpnet-base-v2` | Better quality, 768 dimensions, roughly 5x slower and 4x larger. Would have been a reasonable upgrade. Not tried, so this is honest speculation, not a measured claim `[unverified]`. |
| OpenAI `text-embedding-3-small` | Better on most benchmarks, but every question would leave the machine, and it costs money per query. Ruled out on privacy. |
| `bge-m3` or a multilingual encoder | Would handle Hindi and Punjabi questions properly. The real blocker is output, not input: the validator checks English, so multilingual retrieval would not give multilingual answers. |
| BM25 keyword search | Would actually have scored *worse* on the headline failure, because "Factories Act" appears literally in the repealed chunk. Keyword search makes the dead-law problem worse, not better. |

## 4.2 openai/gpt-oss-120b, the answer model

**What it is.** A 120-billion-parameter open-weight reasoning model, run through
Groq's API `[code: query.py:86]`.

**How it is used.** It is given a system prompt containing the retrieved
passages and numbered rules, plus the family's question, and asked to write a
short answer. Temperature is 0.2, which keeps it close to the most likely
wording rather than creative `[code: query.py:261]`. `reasoning_effort` is set
to `low`.

**Why it was chosen.** The original specification named
`llama-3.3-70b-versatile`, and `llama-3.1-8b-instant` for the classifier. Both
have been retired and `llama-3.1-8b-instant` now returns `model_not_found`
`[code: query.py:82]`. The gpt-oss pair replaced them because they were the
available models on the free tier with adequate instruction-following.

**The reasoning-model trap.** These models generate hidden reasoning tokens
before the visible answer. Those tokens come out of the same `max_tokens` budget
and never appear in the response. Setting `max_tokens` too low therefore returns
**HTTP 200 with empty content**, not an error. This caused a real bug, covered
in section 12. `reasoning_effort: low` cuts reasoning roughly fivefold, measured
at 122 tokens down to 26 on a two-sentence answer `[code: query.py:89]`.

**Weaknesses.**

- It does not reliably obey the prompt. Measured: it wrote a rupee figure the
  prompt forbade, and invented contact details in 3 of 8 cases `[saved:
  TASK1_ANSWERS.md]`. This is the single fact the validator exists for.
- It is not deterministic. The same question traced twice in this session gave
  83 words and then 90 words `[run]`.
- It is a shared free tier. 8,000 tokens per minute per organisation, and each
  prompt here is about 2,058 tokens `[run]`, so roughly three questions a minute
  before queuing.

**Alternatives.** A smaller model would be cheaper and faster but follows
instructions worse, which matters more here than fluency. A hosted frontier
model would follow instructions better but costs money per call and sends the
family's words to a third party. Neither was tried `[unverified]`.

## 4.3 openai/gpt-oss-20b, the classifier

**What it is.** The smaller sibling, used only to label intent `[code:
classify.py:35]`.

**How it works.** It gets a prompt listing the six labels with short
definitions, six ordering rules, and fifteen worked examples, then the message.
It must reply with exactly one label `[code: classify.py:113]`.

**Why a separate, smaller model.** Two reasons, both practical. It keeps the
classifier off the answer model's token quota, which is the tighter of the two.
And a label is a five-token output, so capacity spent on a 120b model would be
wasted.

**The parse is strict.** Anything that is not an exact label is treated as a
failure, not a guess `[code: classify.py:182]`:

```python
def _parse_label(raw: str | None) -> str | None:
    if not raw or raw.startswith("!"):
        return None
    token = raw.strip().strip(".`\"' ").lower()
    return token if token in LABELS else None
```

A chatty reply such as "This looks like settlement pressure" returns `None` and
goes to the fallback. Accepting a fuzzy match would be the obvious convenience
and the wrong call, because it hides the fact that the classifier is
misbehaving.

**Measured performance.** 22 of 22 on the labelled routing set, perfect diagonal
confusion matrix, zero settlement-pressure misroutes and zero out-of-scope
questions stretched into a real label `[run]`.

**Weakness.** 22 cases is a small set. The 95% confidence interval on 22 of 22
runs from 85.1% to 100% `[run]`, so the true accuracy could plausibly be 86%.
Section 10 covers this properly. It is also billed and non-deterministic, which
is why the live matrix is opt-in behind `LIVE_CLASSIFIER=1`.

**Alternatives.** A fine-tuned small classifier (for example DistilBERT) would
be deterministic, free to run and auditable, and with a few hundred labelled
messages would very likely beat this. It was not built because a few hundred
real labelled messages do not exist. That is the honest reason, and it is the
right first improvement (section 19).

## 4.4 The keyword pre-empt, a regular expression

**What it is.** A deterministic matcher over 80 trigger phrases, 54 ASCII and 26
in Indic script `[run]`, read from `settlement_keywords.txt`.

**How it works.** Latin phrases match on word boundaries, so "offering" does not
fire inside another word. Indic phrases match anywhere, because Devanagari and
Gurmukhi do not use spaces the same way and `\b` is unreliable `[code:
classify.py:82]`.

```python
_LATIN_RE = re.compile("|".join(rf"\b{re.escape(t)}\b" for t in _LATIN), re.I | re.U)
```

**Why it exists at all, given there is a classifier.** Because the classifier is
a network call. It can time out, rate-limit, or return junk. This cannot.
Settlement pressure is the one intent where a miss is unrecoverable, because a
signature cannot be un-signed, so it gets a path that does not depend on the
network `[code: classify.py:20]`.

**Why the vocabulary is in a text file.** So a Punjabi speaker can extend it
without touching Python. That is a real accessibility decision, not tidiness:
the person who knows which phrases a Ludhiana employer actually uses is not
going to be the person editing a regex.

**Weakness.** Keyword matching misses paraphrase. "They want me to put my thumb
on something" may not hit any listed phrase. The classifier is the backstop for
that, which is why both layers exist rather than one.

## 4.5 The output validator, four regular-expression checks

Described in detail in section 3.10. The algorithmic points worth restating:

- It is **deterministic**. No model judges the model. A validator that was
  itself an LLM would inherit the same failure mode it is there to catch.
- It runs on the **raw generation**, before the verified contact block is
  appended. Otherwise the real phone number would trip CHECK1 itself `[code:
  query.py:270]`.
- Failure is **total**. The answer is discarded and the handoff sent. There is
  no repair, no retry, no partial send.

**Why regex and not a model.** The three things being checked are exactly the
things regular expressions are good at: a digit run, a string match, a numeric
comparison against a known set. None of them requires understanding. Using a
model here would add cost, latency, non-determinism and a second thing that can
hallucinate, in exchange for nothing.

**Weakness.** It is a syntax check, not a truth check. It verifies that every
number and section in the answer appears in the retrieved passages. It cannot
verify that the answer's *claim* about that section is correct. An answer that
cites section 6 accurately but describes its effect wrongly passes every check.
That gap is why legal sign-off is non-negotiable, and it is the most important
limitation in the project.

## 4.6 Nearest-neighbour search

ChromaDB stores the 31 vectors and finds the nearest ones to a query vector. Its
documented default index is **HNSW**, a graph structure for approximate nearest
neighbour search `[unverified: not inspected in this project]`.

For this project the index structure is close to irrelevant, and saying so is
more useful than describing HNSW. At 31 vectors, an exhaustive comparison is 31
dot products of 384 numbers each. That is microseconds. Approximation exists to
avoid scanning millions of vectors; there are 31. Any accuracy loss from
approximation is therefore not a concern at this size, and would only become one
at perhaps six orders of magnitude more data.

**What does matter at this size** is that the index is **rebuilt, not upserted**
(section 12, bug 1) and that it is **built and queried by the same encoder**
(section 12, bug 2).

## 4.7 The rate limiter, a trailing window

**What it is.** A 60-second sliding window over both ceilings, requests and
tokens `[code: groq_client.py:65]`.

**How it works.** Before a request goes out, the limiter drops entries older
than 60 seconds, sums what is left, and blocks until the new request fits.

**The design point.** Budget is reserved **before** the request, not recorded
after it returns. Two messages arriving together would otherwise both see an
empty window and both fire. One lock per model, because the quotas are separate
`[code: groq_client.py:103]`.

**One guard matters here.** A prompt larger than the entire per-minute budget
would never fit and would spin forever, so the estimate is clamped to the
ceiling `[code: groq_client.py:84]`. The request then gets a 429 and is retried,
which is a real outcome, rather than hanging silently. There is a test for this
`[run: test_ratelimit.py]`.

**Token estimation is deliberately an over-estimate**: four characters per token
plus the full requested output `[code: groq_client.py:112]`. Under-estimating is
what produces a surprise 429, and reasoning tokens bill against the ceiling
while never appearing in the response.

## 4.8 Retry and failure typing

Retries cover 429, 500, 502, 503 and 504. A 400 or 401 is **not retried**,
because those are a bug in the request or a bad key, and retrying just burns a
budget the project does not have `[code: groq_client.py:46]`.

The server's own `Retry-After` header is preferred over exponential backoff when
it is present `[code: groq_client.py:123]`.

Every failure becomes one typed exception, `ModelUnavailable`, which is never
shown to a family. Callers degrade to the handoff. The docstring states the
reasoning plainly: an HTTP status code is not theirs to read `[code:
groq_client.py:55]`.

## 4.9 Summary comparison

| Component | Deterministic? | Can it fabricate? | What happens when it fails |
|---|---|---|---|
| Embedding model | Yes, same input gives same vector | No | Scores drift; gates still hold |
| Metadata gates | Yes | No | Nothing survives, so handoff |
| Keyword pre-empt | Yes | No | Classifier catches it, probably |
| LLM classifier | **No** | Yes, a wrong label | Falls back to RAG, gates still hold |
| Answer model | **No** | **Yes, this is the hazard** | Validator catches contacts, citations, figures |
| Output validator | Yes | No | Answer discarded, handoff sent, refusal logged |
| Rate limiter | Yes | No | Blocks, then 429, then handoff |
| Contact insertion | Yes, string concatenation | No | Not possible; it never reaches the model |

The pattern is deliberate. Every non-deterministic component has a
deterministic component downstream of it that can refuse.

## Questions on this section

1. Why would BM25 keyword search have made this project's headline failure
   worse rather than better?
2. The output validator is a set of regular expressions rather than a second
   language model. Give two reasons, and name the one thing it therefore cannot
   check.
3. `max_tokens` on the classifier was raised from 20 to 256 for a five-token
   output. Why was 20 not enough, and what did the failure look like from the
   outside?

---

<a name="5-data"></a>

# 5. Data

## 5.1 Where it comes from

The knowledge base is **hand-built from primary Indian legal sources**, not
scraped and not downloaded as a dataset. The four statutes it draws on:

| Source | What it covers | Status |
|---|---|---|
| Code on Social Security, 2020 (Act 36 of 2020), Chapter VII and Sixth Schedule | Employee's compensation: the death formula, employer liability, contractor liability, deadlines | In force from 21 Nov 2025 |
| Bharatiya Nagarik Suraksha Sanhita, 2023 and Bharatiya Nyaya Sanhita, 2023 | FIR registration, police escalation, s.194 inquest and post-mortem | In force from 1 Jul 2024 |
| Occupational Safety, Health and Working Conditions Code, 2020 (Act 37 of 2020) | What the factory was legally required to do | In force from 21 Nov 2025 |
| OSH and WC (Central) Rules, 2026 (G.S.R. 345(E), 8 May 2026) | Accident notification duties | In force from 8 May 2026, Central sphere |

Plus one document kept deliberately as **dead law**: the Factories Act 1948,
marked `status: repealed`, retained only so the bot can explain that it no
longer applies rather than going silent on a question that names it.

`[code: knowledge_base frontmatter, all files]`

**How it was gathered.** The project began with material supplied by the project
owner. That material was audited against original PDFs and against current law
before anything was built, and most of it did not survive. What the audit found
`[saved: PROGRESS_SUMMARY.md]`:

- Two of five legal sources were **repealed law**: the Factories Act 1948 and
  the Employees' Compensation Act 1923, both replaced on 21 November 2025.
- The file labelled "Employees' Compensation Act" **was not the Act**. It was a
  two-page FAQ with obsolete figures that **omitted factory workers** from its
  coverage list. A bot using it could have told a factory widow she was not
  covered.
- The FIR file was a **law firm's blog post** citing five repealed criminal
  procedure sections, including the exact police-escalation step the product
  promises.
- **Section 194 BNSS was missing entirely.** That is the inquest and post-mortem
  provision, the most time-critical thing a family needs.

That audit is the single highest-value piece of work in the project, and it
produced no code.

## 5.2 Size

| Measure | Value | Source |
|---|---|---|
| Source documents | 10 markdown files | `[run]` |
| Source size | 91,031 bytes | `[run]` |
| Documents actually embedded | 6 of 10 (four are `index: false`) | `[run]` |
| Chunks in the index | **31** | `[run]` |
| Total tokens across chunks | 11,592 | `[run]` |
| Shortest chunk | 85 tokens | `[run]` |
| Median chunk | 300 tokens | `[run]` |
| Longest chunk | 1,160 tokens | `[run]` |
| Chunks over the 128-token ONNX window | 28 of 31 | `[run]` |
| Settlement trigger phrases | 80 (54 ASCII, 26 Indic) | `[run]` |

This is a **very small corpus**, and that is the correct size for it. The
project's value is that every one of those 31 passages has been checked against
a gazette source. Thirty-one verified passages beat thirty thousand unverified
ones for this use case, because the failure mode being avoided is confident
wrongness, not ignorance.

## 5.3 Labels

Two separate labelled things exist, and they are easy to confuse.

**1. Metadata labels on each chunk.** Applied by hand in the source file's
frontmatter and per-chunk markers. Five fields control behaviour (`status`,
`source_type`, `sphere`, `verification`, `index`) and ten more carry dates and
provenance `[code: ingest.py:119]`. Current distribution `[run]`:

| Field | Distribution |
|---|---|
| `status` | 30 `in_force`, 1 `repealed` |
| `verification` | 18 `verified_primary`, 9 `verified_secondary`, 2 `UNVERIFIED_BLOCKER`, 1 `derived`, 1 `UNVERIFIED` |

The two blockers are `ss_code_2020_ch7::s76_death_formula` and
`ss_code_2020_ch7::how_the_amount_is_worked_out` `[run]`. Those are the chunks
that make the compensation calculator impossible, and they are blockers on
purpose.

**2. Labelled test messages for routing.** 22 messages, each hand-labelled with
its correct intent `[code: test_classify.py]`. Distribution `[run]`:

| Intent | Count |
|---|---|
| `death_case` | 9 |
| `settlement_pressure` | 4 |
| `body_postmortem` | 3 |
| `out_of_scope` | 3 |
| `fir_police` | 2 |
| `case_status` | 1 |

## 5.4 Cleaning

One real cleaning step, and it is unusual enough to be worth explaining.

The gazette PDF for the OSH and WC Central Rules has a **broken ToUnicode CMap**.
That means the PDF maps its glyphs to the wrong Unicode codepoints, so every
Devanagari run extracted from it is unrecoverable garbage rather than
mis-spelled Hindi. The code detects this by signature and strips Devanagari
**only from documents carrying that signature**, so clean Hindi elsewhere
survives `[code: ingest.py:109, 174]`:

```python
GARBLE_MARKERS = ("जन", "जध", "जल", "प्रकाजित", "संजिता", "अजधसूचना")
```

Those are not typos in the code. They are the actual broken output, used as a
fingerprint.

Text is also normalised to Unicode **NFC** form before embedding `[code:
ingest.py:249]`, so that visually identical characters composed differently do
not produce different vectors.

**What is deliberately not cleaned:** nothing is reworded, summarised or
simplified. The chunks are statute text. Rewriting them for readability would
break the verification chain, which is the whole point of the corpus.

## 5.5 Splits

**There is no train/validation/test split, because nothing is trained.** Section
6 covers this. The analogue in this project is:

| Set | Size | Purpose |
|---|---|---|
| Routing cases | 22 labelled messages | Confusion matrix for the classifier |
| Pipeline cases | 8 questions | End-to-end behaviour, recorded in `live_run.json` |
| Unit test fixtures | hand-built payloads and chunks | Gate logic, signatures, rate limiting |

All of these were **written by hand by the project author**, and that is the
central weakness of the evaluation. See 5.7.

## 5.6 Licence

Honest position, because this matters and is partly unresolved.

| Material | Licence position |
|---|---|
| Indian statutes and gazette notifications | Indian government legislative text. Reproducing bare Acts is conventionally treated as permitted, and Section 52(1)(q) of the Copyright Act 1957 exempts reproduction of Acts and government-published rules. **Not legally reviewed for this project** `[unverified]`. |
| `all-MiniLM-L6-v2` | Apache 2.0. Free for commercial use. |
| `openai/gpt-oss-120b` and `-20b` | Open-weight, Apache 2.0. Accessed through Groq, so Groq's terms also apply. |
| ChromaDB | Apache 2.0. |
| sentence-transformers | Apache 2.0. |
| FastAPI, uvicorn | MIT and BSD. |
| The project's own code and corpus annotations | No licence file is present in the repository `[run]`. |

Two gaps worth naming. The repository has **no LICENSE file**, so its own code is
technically all-rights-reserved by default. And the statute-reproduction position
above is the conventional reading, not advice; the legal partner checklist is the
right place to settle it.

## 5.7 How quality is checked, and the leakage problem

**Quality checks that exist:**

1. **Ingest refuses rather than defaults.** A file missing `doc_id`, `status`,
   `source_type` or `citation_label` is rejected with an error and never enters
   the index `[code: ingest.py:228]`. An unrecognised `status` value is rejected
   rather than coerced. Current corpus: **0 refusals** `[run]`.
2. **Per-fact verification, not per-document.** A chunk can open with
   `verification: verified_primary` and still contain an `UNVERIFIED_BLOCKER`
   warning about one figure inside it. The blocker wins, because otherwise the
   figure gate silently fails open `[code: ingest.py:202]`.
3. **A manifest is written on every ingest**, listing every chunk and its
   metadata, so the corpus state is diffable `[code: ingest.py:360]`.
4. **Refusals are logged as corpus gaps**, not as successes `[code:
   query.py:359]`. The log currently holds one entry: CHECK2 on the number `50`
   for "how much money will we get exactly?" `[run]`.

### The leakage problem, stated plainly

Classic data leakage does not apply, because no model is trained on this data.
But there is a genuine analogue and it should not be glossed over.

**The corpus was tuned against the test questions.** The clearest example is in
the code: the s.76 death-formula chunk originally ranked **#7** on its own
flagship question, which put it outside the top-5 window, which meant the figure
gate never armed. The fix was to rewrite the chunk so it opens in the register
families actually use, after which it ranks **#1** `[code: query.py:65]`.

That fix was correct. It also means the 8 pipeline cases are **not a held-out
test set**. They are the set the corpus was shaped to handle. Reported
performance on them is therefore an optimistic estimate of performance on
unseen questions, and the honest way to describe 8 of 8 is "the system does what
it was built to do on the cases it was built against", not "the system is 100%
accurate".

**What would fix it:** a held-out set of real questions, written by someone who
is not the author, ideally by a legal-aid volunteer who has fielded these calls.
That set does not exist. Building it is the first item in section 19.

**One mitigation does exist.** `test_classify.py` includes boundary cases drawn
from the specification rather than from the pipeline runs, including deliberate
near-misses such as "my husband is missing since the fire", which must route to
`out_of_scope` because nothing in the corpus addresses a missing worker `[code:
classify.py:139]`. Those are closer to held-out, though still author-written.

## 5.8 Personal data

The system stores very little, on purpose.

| Stored | Not stored |
|---|---|
| WhatsApp number (needed to reply) | Message content |
| Case ID (for example LDH-1001) | Victim name, factory name, incident date |
| Intent label, route taken, rules fired, chunk IDs | Any transcript |
| Timestamps | |

The `cases` table has columns for `victim_name`, `factory_name` and
`incident_date` and they are **deliberately never populated**. They pair with
document generation, which is not built. The docstring states the reason:
extracting personal details with no consumer for them is collecting data because
the column is there `[code: tracker.py:19]`.

Current contents: **1 case row and 11 event rows**, all from testing `[run]`.
The web demo writes nothing to the database at all, because every `tracker` call
sits in the WhatsApp handler, so a public demo link logs no personal data.

## Questions on this section

1. The pipeline suite reports 8 of 8. Why is it wrong to call that 100%
   accuracy, and what specific thing about how the corpus was built causes the
   problem?
2. The ingest step rejects a chunk whose `status` field is unrecognised instead
   of defaulting it to `unknown`. Why is rejecting the safer behaviour here?
3. Three columns in the `cases` table are never filled. Name them and explain
   why leaving them empty is a design decision rather than unfinished work.

---

<a name="6-training"></a>

# 6. Training and fine-tuning

## 6.1 The short answer

**Nothing in this project was trained or fine-tuned.** No gradient was ever
computed. There is no checkpoint, no training script, no loss curve, no GPU
hour spent.

This is worth saying clearly and early, because "AI project" invites the
assumption that something was trained, and claiming otherwise in an interview
would be a lie that one follow-up question exposes.

Three pre-trained models are used **as they came**:

| Model | Used for | Trained by |
|---|---|---|
| `all-MiniLM-L6-v2` | Embedding text for retrieval | Sentence-Transformers team, on over 1 billion sentence pairs |
| `openai/gpt-oss-120b` | Writing the answer | OpenAI, open weights |
| `openai/gpt-oss-20b` | Labelling intent | OpenAI, open weights |

## 6.2 Why nothing was trained

Four reasons, in the order they actually bind.

**1. There is no training data.** Fine-tuning a classifier needs a few hundred
to a few thousand real labelled messages from real families. There are 22
hand-written ones. Fine-tuning on 22 examples written by the person who also
wrote the evaluation set would produce a model that scores well on that set and
means nothing.

**2. Fine-tuning would not fix the actual problem.** The hazard here is the
model stating something that is not in the retrieved passages. Fine-tuning
changes the model's tendencies, it does not add a guarantee. A fine-tuned model
would still have no mechanism that *prevents* an invented phone number; it would
just do it less often. Less often is not the standard this project set.

**3. The knowledge changes.** Indian labour law was rewritten in November 2025
and the Central Rules arrived in May 2026. Knowledge baked into weights would go
stale and could not be corrected by editing a file. Keeping the knowledge in a
retrievable corpus means a legal correction is a text edit plus one re-ingest,
and the fix is auditable by reading a diff.

**4. It would make the system less inspectable.** The project's argument is that
its moving parts are few and readable. "The model learned not to do that" is not
something a legal partner can check. "Line 320 of query.py discards any answer
containing a digit run of seven or more" is.

## 6.3 What was engineered instead

The work that in another project would have been training went into four places.
Each is a real engineering artefact with a measured before and after.

### 6.3.1 Corpus engineering

The work with the most effect per hour spent. Two examples with numbers.

**Chunk rewriting to fix retrieval rank.** The s.76 death-formula chunk, which
the flagship compensation question depends on, originally ranked **#7**. With
`TOP_K = 5` that put it outside the retrieval window entirely, so the figure
gate never armed and the question was answered from weaker chunks. The chunk was
rewritten to open in the register families actually use rather than in statute
order. It now ranks **#1** `[code: query.py:65]`. Recorded as moving from #7 to
#1, score 0.658 to 0.776 `[saved: metadata_schema.md:68]`. Current measured
score on that question: **0.7727** `[run]`.

The decision recorded next to it matters as much as the fix: the problem was
solved **in the corpus, not by raising TOP_K**. Raising `TOP_K` would have
dragged four more marginal chunks into every prompt, costing tokens on a tight
budget and diluting the context.

**Chunks deleted for safety.** Two chunks were removed: a worked example
containing a quotable rupee figure, and the FAQ that omitted factory workers
`[code: ingest.py:415]`. The deletion is why ingest rebuilds rather than upserts
(section 12, bug 1).

### 6.3.2 Prompt engineering

The system prompt went through several versions. Measurable changes:

| Change | Effect | Source |
|---|---|---|
| Added rules 3a, 3b, 3c: a 120-word cap, one next action rather than a checklist, no opening condolences | Answers fell from 165 to 268 words, through 116 to 265, to **87 to 144** | `[saved: TASK1, TASK_A, live_run.json]` |
| Made the figure rule conditional on `may_state_figures` | Blocker chunks now suppress figures at prompt level as well as validator level | `[code: query.py:479]` |
| Made the citation rule conditional on `may_cite_sections` | Secondary-source-only contexts cannot produce a section number | `[code: query.py:487]` |
| Forbade the model from writing any contact detail, with the real one appended by code afterwards | Combined with the validator: invented contacts 3 of 8 down to **0 of 8** | `[saved]` |

"Do NOT open with condolences" is worth singling out. The first version opened
"I'm very sorry for your loss" `[saved: TASK1_ANSWERS.md]`. The rule now says
warmth belongs in plain language, not in a sympathy sentence, and to lead with
the useful thing `[code: query.py:139]`. On a phone, read aloud by a neighbour,
the first sentence is the one that gets heard.

### 6.3.3 Threshold calibration

`MIN_SIMILARITY` is the one tuned number in the project, and the honest
description of it is **a floor against nonsense, not a relevance gate** `[code:
query.py:50]`.

| Encoder | Threshold | Why |
|---|---|---|
| sentence-transformers | 0.55 | Observed in-scope questions span roughly 0.598 to 0.776 |
| Chroma ONNX fallback | 0.20 | Same questions span roughly 0.216 to 0.551 on that encoder |

`[code: query.py:59]`

The selection is automatic: `using_fallback_embedder()` decides which constant
applies `[code: query.py:61]`. Calibrating per encoder is necessary because the
scales do not transfer, which is section 12 bug 2.

The threshold is nearly cosmetic and the code says so. With the current corpus,
both the off-topic weather question (0.6684) and the real compensation question
(0.6078) sit **above** the 0.55 floor `[run]`, so the threshold separates
neither. It catches genuine nonsense and nothing else. The real scope decision is
the classifier.

### 6.3.4 Two experiments that failed

Recorded so they are not repeated.

**The ONNX fallback encoder.** Tried in order to run on Render's free tier, which
has 512 MB and no disk. It works, and it is quietly disastrous. Chroma's bundled
ONNX build of the same model truncates input at **128 tokens**, read straight off
the model's own `tokenizer.json` `[code: ingest.py:56]`. Consequences measured
over the 31 chunks `[run, confirming the code's own figures]`:

| Measurement | Value |
|---|---|
| Chunks longer than the 128-token window | **28 of 31** |
| Proportion of corpus actually embedded | **33.5%**, so two thirds is invisible |
| `s76_death_formula` visibility | 14% of the chunk |
| Case 1 score, sentence-transformers vs ONNX | 0.776 vs 0.545 |
| Case 2 score | 0.598 vs 0.216 |
| Safety gate margin, sentence-transformers | 0.048 (lowest in-scope 0.598 over a 0.55 floor) |
| Safety gate margin, ONNX | **0.006** (lowest 0.2058 over a 0.20 floor) |

Nothing was refused at 0.20, so the test suite passed. That is what makes it
dangerous: any corpus edit or unusual phrasing pushes a real question under the
line, and the only symptom is a bot that hands off to legal aid slightly more
often than it should. The code carries an explicit instruction not to re-run this
experiment `[code: ingest.py:81]`.

**Tuning the threshold to separate scope.** The hypothesis was that the
off-topic weather question would fall below 0.55 once the corpus improved. It
did not. Measured at 0.6533 before and 0.6533 after, identical to four decimal
places, because its top hit was an unrelated chunk that the corpus work never
touched `[saved: NOTES_engineering_log.md:275]`. Re-measured today at **0.6684**
`[run]`. The conclusion in the log is the right one: the bands are inverted, so
no threshold satisfies both, and scope needs a classifier.

## 6.4 Hardware and time

| Item | Value |
|---|---|
| Hardware | One Windows 11 laptop. No GPU used. `torch` is pinned to the CPU build `[code: requirements.txt]`. |
| Training time | Zero. Nothing was trained. |
| Embedding model load, cold | About 30 seconds `[run, earlier in this project]` |
| Embedding model load, warm | About 14 seconds `[run, earlier in this project]` |
| Full index rebuild, 31 chunks | Seconds `[code: ingest.py:419]` |
| One answered question, RAG path, after startup | **1,577 ms** `[run]` |
| One answered question, settlement path (no model, no network) | **118 ms** `[run]` |
| One answered question, out-of-scope handoff (classifier only) | **365 ms** `[run]` |
| Prompt size for a typical RAG answer | 8,233 characters, roughly 2,058 tokens `[run]` |

## 6.5 What this means for the interview

If asked "did you train a model", the answer is no, and the follow-up should be
volunteered: the work went into the corpus, the gates, the routing and the
validator, and those are measurable. The strongest version of this answer names
the trade-off explicitly: fine-tuning would have reduced the rate of bad answers,
and a deterministic validator **bounds** them instead. For a legal-aid tool, a
bound you can read in source is worth more than a lower rate you cannot.

## Questions on this section

1. Nothing was fine-tuned. Give the reason that has nothing to do with lack of
   data or compute.
2. The s.76 chunk ranked #7 on its own flagship question. What went wrong as a
   result, and why was the fix made in the corpus rather than by raising
   `TOP_K`?
3. The ONNX fallback encoder passed the whole test suite. Explain why it was
   still rejected, with the margin figures.

---

<a name="7-architecture"></a>

# 7. Architecture

## 7.1 The whole system

```mermaid
flowchart TB
    subgraph IN["Ways in"]
        WA["WhatsApp message"]
        WEB["Web chat page<br/>chat.html"]
        CLI["Command line<br/>query.py"]
    end

    subgraph TRANSPORT["Transport layer (server.py)"]
        META["POST /meta<br/>Meta Cloud API"]
        TWIL["POST /whatsapp<br/>Twilio"]
        CHAT["POST /chat"]
    end

    subgraph CORE["Decision core"]
        CL["classify.classify()<br/>keyword, then LLM"]
        RET["query.retrieve()<br/>ChromaDB top-5"]
        GATE["ingest.apply_filters()<br/>RULES 1, 2, 5"]
        CON["ingest.answer_constraints()<br/>RULES 3, 4, 6"]
        THR["Similarity floor<br/>RULE 7"]
        LLM["groq_client.chat()<br/>gpt-oss-120b"]
        VAL["query.validate_answer()<br/>CHECKS 1, 2, 3"]
    end

    subgraph OUT["Ways out"]
        SEND["Send, plus contact<br/>added by code"]
        HAND["Handoff to legal aid"]
        LOG["refusals.jsonl<br/>cases.db"]
    end

    WA --> META & TWIL
    WEB --> CHAT
    CLI --> CL
    META & TWIL & CHAT --> CL
    CL -->|settlement| SEND
    CL -->|out of scope| HAND
    CL -->|rag| RET --> GATE --> CON --> THR --> LLM --> VAL
    GATE -.nothing left.-> HAND
    THR -.below floor.-> HAND
    VAL -->|pass| SEND
    VAL -->|fail| HAND
    VAL -.-> LOG
```

## 7.2 Every component, with its input and output

| Component | Input | Output | Can it refuse? |
|---|---|---|---|
| `config.load_env()` | `.env` file | Environment variables set | No |
| `ingest.load()` | Markdown files | `list[Chunk]`, `list[error]` | **Yes**, refuses malformed chunks |
| `ingest.embedder()` | Nothing | An embedding function | No |
| `classify.settlement_keyword_hit()` | Question string | Matched phrase or `None` | No, it only detects |
| `classify.classify()` | Question string | `(label, route, how)` | No, it always returns a route |
| `query.retrieve()` | Question string | `list[(Chunk, similarity)]` | No |
| `ingest.apply_filters()` | `list[Chunk]` | `(survivors, rules_fired)` | **Yes**, drops chunks |
| `ingest.answer_constraints()` | `list[Chunk]` | Permission dict | **Yes**, can force handoff |
| `query.validate_answer()` | Answer, context | `(ok, check, offending)` | **Yes**, discards the answer |
| `groq_client.chat()` | Model, prompts | Text, or `ModelUnavailable` | **Yes**, raises on failure |
| `query.with_contact()` | Validated text | Text plus contact block | No |
| `tracker.log_turn()` | Case ID, Answer | Rows in `cases.db` | No |

Six of the twelve can refuse. That ratio is the architecture.

## 7.3 The full data flow for one question

Taking the real trace captured on 27 December 2026 `[run]`, question: *"what
does the Factories Act say the factory must do"*.

```mermaid
sequenceDiagram
    participant F as Family
    participant S as server.py
    participant C as classify.py
    participant Ch as ChromaDB
    participant G as ingest gates
    participant M as Groq gpt-oss-120b
    participant V as validator

    F->>S: "what does the Factories Act say..."
    S->>C: classify(question)
    C->>C: keyword check: no hit
    C->>M: label this message (20b)
    M-->>C: "death_case"
    C-->>S: (death_case, rag, classifier)
    S->>Ch: query, top 5
    Ch-->>S: 5 chunks, 0.7863 down to 0.7153
    S->>G: apply_filters(5 chunks)
    G-->>S: 4 survive. RULE1 dropped the #1 hit
    Note over G: repealed Factories Act,<br/>highest score in the corpus
    S->>S: best survivor 0.7753 > floor 0.55
    S->>M: 8,233-char prompt (120b)
    M-->>S: 90 words
    S->>V: validate(answer, context)
    V-->>S: ok=True
    S->>F: 116 words, contact appended by code
```

**Stage by stage, with the real values.**

| Stage | What happened | Real value `[run]` |
|---|---|---|
| 1. Keyword pre-empt | No settlement phrase present | `None` |
| 2. LLM classifier | Labelled, routed to RAG | `death_case` / `rag` / `classifier` |
| 3. Retrieval | Top 5 of 31 | #1 **0.7863** repealed, then 0.7753, 0.7605, 0.7272, 0.7153 |
| 4. Metadata gates | **RULE1 dropped the top hit** | `RULE1_repealed_dropped:factories_act_1948_repealed::factories_act_repealed_redirect`, 4 of 5 survive |
| 5. Constraints | All survivors primary, no blockers | `may_cite_sections=True`, `may_state_figures=True`, `requires_review=True` |
| 6. Similarity floor | Best survivor well clear | 0.7753 against a 0.55 floor |
| 7. Prompt assembly | Context plus rules | 6,503 context chars, 8,233 prompt chars, roughly 2,058 tokens |
| 8. Model | Short answer | 90 words |
| 9. Validator | All checks clean | numbers `['1948','6','2020']`, sections `['6']` present in context, phone-like `[]` |
| 10. Contact appended | By string concatenation | 116 words final, 26 added |

The important line is stage 4. The single most relevant passage in the entire
corpus was discarded, by a rule that never looked at its score, and the family
got an answer built from current law instead. That is the project in one step.

## 7.4 How the files depend on each other

Derived from the actual import statements `[run: AST parse of every module]`.

```mermaid
flowchart BT
    config["config.py<br/>no project imports"]
    groq["groq_client.py"]
    ingest["ingest.py"]
    classify["classify.py"]
    tracker["tracker.py"]
    meta["meta_whatsapp.py"]
    twilio["whatsapp.py"]
    query["query.py"]
    server["server.py"]

    groq --> config
    ingest --> config
    tracker --> config
    meta --> config
    twilio --> config
    classify --> groq
    query --> classify & config & groq & ingest
    server --> config & groq & ingest & meta & query & tracker & twilio
```

Read upward: an arrow means "imports".

| Module | Imports from the project |
|---|---|
| `config.py` | nothing |
| `groq_client.py` | `config` |
| `ingest.py` | `config` |
| `tracker.py` | `config` |
| `meta_whatsapp.py` | `config` |
| `whatsapp.py` | `config` |
| `classify.py` | `groq_client` |
| `query.py` | `classify`, `config`, `groq_client`, `ingest` |
| `server.py` | `config`, `groq_client`, `ingest`, `meta_whatsapp`, `query`, `tracker`, `whatsapp` |

Three structural properties fall out of this graph, and all three were
deliberate.

**1. It is a directed acyclic graph with `config` at the bottom.** No module
imports a module that imports it back. One consequence that matters: `config` is
the only place that reads `.env`, so credentials and writable paths have exactly
one source of truth. The docstring records what happened before that was true:
environment loading lived in `whatsapp.py`, so the classifier tests only saw a
key if one happened to be exported in the shell, and a machine configured
entirely through `.env` **skipped eighteen of the twenty-two routing cases and
reported success** `[code: config.py:5]`.

**2. `query.py` imports the gates from `ingest.py` rather than reimplementing
them.** `apply_filters` and `answer_constraints` live in `ingest` and are used at
query time `[code: query.py:38]`. That looks odd, since ingest is a build-time
script. It is correct: the gate must behave identically whether a chunk is being
indexed or retrieved, and two copies of a safety rule drift.

The mechanism that makes it work is `to_chunk()`, which rebuilds a `Chunk`
dataclass from the flat metadata Chroma returns, so the same functions can be
reused unchanged `[code: query.py:219]`.

**3. `server.py` is the only module that knows about transports.** `query.py`
has no idea whether it is serving WhatsApp, a web page or a command line. That is
why the web demo writes nothing to `cases.db`: every `tracker` call sits in the
WhatsApp handler, not in the pipeline.

## 7.5 Where the safety lives

| Layer | Mechanism | Fails how? |
|---|---|---|
| **Routing** | Keyword, then classifier | Classifier failure falls back to RAG, where the gates still apply |
| **Corpus** | Only verified, in-force law is indexed | A bad chunk is refused at ingest |
| **Pre-generation gate** | Metadata filters before scoring | Nothing survives, so handoff |
| **Score floor** | A floor against nonsense | Below floor, handoff, model never called |
| **Prompt** | Numbered rules, conditional on constraints | Not a guarantee. Measured to fail. |
| **Post-generation gate** | Deterministic validator | Answer discarded, handoff sent, refusal logged |
| **Contact insertion** | String concatenation after validation | Cannot fail; the model never sees it |

Every path through the diagram that does not produce a verified answer produces
the same thing: the handoff message and a real phone number. There is no path
that produces an error string, and none that produces silence. That is checked
by test, not by inspection `[run: test_server.py]`.

## 7.6 Two decisions in the transport layer

**The webhook acknowledges immediately and answers out of band.** Twilio gives a
webhook about fifteen seconds before it gives up. This pipeline can take longer,
because the free tier allows one or two answers a minute and requests queue
rather than collide. So the handler returns at once and runs the pipeline in a
background task, sending the holding message and then the answer as separate
outbound messages `[code: server.py:12]`.

**One lock per sender, not one global lock.** Distressed people send several
short messages in a row, and that is the normal pattern here rather than an edge
case. Send "the owner is offering us money" and then "what should we do", and
concurrent handling can deliver the compensation answer **before** the settlement
warning. The one message whose entire value is arriving first would arrive
second. So messages from one number are serialised, while two different people
are still answered in parallel `[code: server.py:89]`.

## Questions on this section

1. `query.py` imports `apply_filters` from `ingest.py`, which is otherwise a
   build-time script. Why is sharing that function the right call rather than
   writing a query-time copy?
2. In the real trace, the top retrieved chunk scored 0.7863 and the answer was
   built from a chunk scoring 0.7753. Explain exactly what happened and which
   rule fired.
3. Why is there one lock per WhatsApp number instead of one lock for the whole
   server? Give the failure it prevents.

---

<a name="8-code-walkthrough"></a>

# 8. Code walkthrough

Nine application modules, 2,759 lines. Six test suites, 900 lines. Every module
over about 150 lines carries section dividers (`# ---- Name ----`), and comments
explain **why** with the measurement that motivated them. Those comments are the
main evidence of judgement in the repository and are not to be stripped.

## 8.1 `config.py`, 100 lines

**Job.** Load `.env` once per process, and resolve the two writable paths.

### `load_env(path, *, force=False)`

Reads `.env` into `os.environ`. Three details, each from a real bug.

**A value already in the environment wins.** This is the usual convention and
caused a real afternoon of confusion: a stale `setx GROQ_API_KEY` silently beat
a working key in `.env` and returned 401 from some shells and not others. The
docstring's instruction is to delete the environment variable rather than
reverse the precedence, because reversing it would hide genuine deployment
config `[code: config.py:26]`.

**An empty value does not shadow a real one.**

```python
if key and value and not os.environ.get(key):
    os.environ[key] = value
```

Without the `and value`, a bare `GROQ_API_KEY=` in a shell silently disables the
key and says nothing `[code: config.py:50]`.

**It reads `utf-8-sig`.** Notepad on Windows writes a byte-order mark, which
would otherwise land inside the first key's name and make it unreadable
`[code: config.py:35]`.

### `key_source(name)`

Returns `"missing"`, `".env"`, `"environment"` or `"environment (overriding
.env)"`. Used by `/health` so the precedence bug above is diagnosable in one
line instead of an afternoon `[code: config.py:57]`.

### `CHROMA_PATH` and `CASES_DB_PATH`

Both default to sitting beside the code, so a developer who sets nothing sees no
change. Set them to move both onto a mounted disk. Resolved here rather than in
each module so ingest and query cannot disagree about where the store lives
`[code: config.py:93]`.

## 8.2 `ingest.py`, 438 lines

**Job.** Parse the corpus, attach metadata, enforce the gate rules, write to
ChromaDB.

### `embedder()`

Returns a sentence-transformers encoder, falling back to Chroma's bundled ONNX
build if torch is missing. The 30-line docstring is the single most valuable
comment in the repository: it records the entire ONNX measurement from section
6.3.4, including the instruction not to re-run it `[code: ingest.py:48]`.

### `parse_frontmatter(raw)`

A minimal flat YAML reader, about 20 lines, no dependency. Handles `key: value`,
booleans and nulls, and nothing else. Deliberate: the corpus frontmatter is flat
by authoring convention, so a YAML library would be a dependency bought for
nothing `[code: ingest.py:148]`.

### `strip_corrupt_devanagari(text)`

Removes Devanagari **only** from documents carrying the broken-CMap signature,
so clean Hindi elsewhere survives. Covered in section 5.4 `[code:
ingest.py:174]`.

### `split_chunks(body)`

Splits on `## chunk: <name>` markers, falling back to one chunk per document.
Section 3.6 covers why this is hand-marked rather than automatic `[code:
ingest.py:189]`.

### `per_chunk_verification(text, default)`

Resolves a chunk's verification level, and the **ordering is the safety point**:

```python
if "UNVERIFIED_BLOCKER" in text:
    return "UNVERIFIED_BLOCKER"
```

A chunk can open with `verification: verified_primary` and still carry a blocker
warning about one figure inside it, which is exactly the case for the s.76
chunk: formula verified, minimum amount not. The blocker must win or the figure
gate silently fails open `[code: ingest.py:202]`.

### `load(src)`

Walks the corpus and returns `(chunks, errors)`. Refuses rather than defaults: a
file missing a required field, or carrying an unrecognised `status`,
`source_type` or `sphere`, is rejected with an error message and never indexed
`[code: ingest.py:228]`.

### `apply_filters(hits, *, historical=False, confirmed_central_sphere=False)`

**The pre-generation gate.** Twenty lines, three rules, and the most important
function in the project. Reproduced in full in section 3.7. Returns survivors
plus the list of rules that fired, so every drop is recorded rather than just
performed `[code: ingest.py:286]`.

### `answer_constraints(kept)`

Turns the surviving chunks into a permission dictionary:

```python
return {
    "handoff": False,
    "may_cite_sections": all(c.source_type == "primary" for c in kept),
    "may_state_figures": not any(c.verification == "UNVERIFIED_BLOCKER" for c in kept),
    "requires_review": any(c.review_required for c in kept),
    "citation_labels": sorted({c.citation_label for c in kept}),
}
```

Note the quantifiers. Citations need **all** chunks to be primary, because one
secondary source in the context is enough to make a section number
unverifiable. Figures need **no** chunk to be a blocker, because one blocker is
enough to make a total a guess. Those two quantifiers are the compensation
calculator's off switch, and they are the thing CLAUDE.md means by "enforced in
code, do not fix this" `[code: ingest.py:309]`.

### `main()`

Prints distribution by status and verification, names every blocker chunk,
writes the manifest, then rebuilds the collection. Two things it announces
loudly: which encoder built the index, and whether that encoder was the fallback
`[code: ingest.py:399]`.

**It deletes the collection before recreating it.** Upsert never deletes, so a
chunk removed from the corpus for a safety reason would stay retrievable
(section 12, bug 1) `[code: ingest.py:421]`.

## 8.3 `classify.py`, 214 lines

**Job.** Decide intent, and therefore route.

### `settlement_keyword_hit(question)`

Layer 1. Deterministic, offline, 80 phrases. Latin on word boundaries, Indic
anywhere. Covered in section 4.4 `[code: classify.py:98]`.

### `CLASSIFIER_PROMPT`

Six labels, six ordering rules, fifteen examples. Two rules deserve attention:

> 1. settlement_pressure wins over every other label whenever it is even
>    plausibly present. It is the only irreversible harm here.
> 5. out_of_scope is a CORRECT and USEFUL answer, not a failure.

Rule 5 exists because a classifier nudged toward helpfulness will stretch a
ration-card question into `death_case`. Telling it that refusing is a correct
answer is cheaper than catching the stretch downstream `[code: classify.py:128]`.

Rule 6 is the one with teeth: if no death has been confirmed, a missing worker
or a worker injured but alive, use `out_of_scope`. Nothing in this service
addresses those, and improvising is worse than handing the family to a human.

### `_parse_label(raw)`

Accepts only an exact label. A chatty reply is a failure, not a guess. Covered
in section 4.3 `[code: classify.py:181]`.

### `classify(question)`

Returns `(label, route, how)`. The third element is the one people miss: it
records **which layer decided**, so a reviewer auditing a transcript can tell a
keyword hit from a model call from a fallback after the model was unreachable
`[code: classify.py:192]`.

The failure branch names the specific failure rather than a generic one:

```python
if raw and raw.startswith("!"):
    why = raw[1:60]
else:
    why = f"unparseable:{(raw or '')[:24]!r}"
```

The comment records why: `"classifier_unavailable"` previously covered a dead
network, an empty response and a chatty non-matching one, three different bugs
wearing the same name, which is how the empty-response bug survived a whole test
run unnoticed `[code: classify.py:205]`.

## 8.4 `groq_client.py`, 216 lines

**Job.** One transport for both models, so a protection added for one caller
cannot be missing from the other. The module exists because they drifted: the
answer path had rate limiting, retry and a typed failure, while the classifier
had a bare `try/except` that swallowed everything and returned `None` `[code:
groq_client.py:2]`.

### `ModelUnavailable`

One typed failure for everything. Never shown to a family `[code:
groq_client.py:55]`.

### `RateLimiter.reserve(tokens)`

Covered in section 4.7. The clamp on oversized prompts and the
reserve-before-send ordering are both tested `[code: groq_client.py:79]`.

### `estimate_tokens(text, max_output)`

Four characters per token plus the requested output. Deliberately an
over-estimate, because reasoning tokens bill against the ceiling while never
appearing in the response `[code: groq_client.py:112]`.

### `chat(model, system, user, *, max_tokens, ...)`

The one call everything goes through. Two non-obvious lines.

**An explicit User-Agent.** Groq sits behind Cloudflare, which rejects urllib's
default UA with a 403 "error code: 1010" before the request reaches the API. Any
explicit UA passes. This was invisible until a key existed `[code:
groq_client.py:29]`.

**Empty content is an error.**

```python
if not content:
    raise ModelUnavailable(
        f"empty content, finish_reason={choice.get('finish_reason')}"
        " — max_tokens is probably too small for the reasoning"
    )
```

This is the fix for section 12 bug 3, and the error message names the likely
cause so the next person does not have to rediscover it `[code:
groq_client.py:192]`.

## 8.5 `query.py`, 593 lines

**Job.** Retrieval, prompt assembly, the output validator, and the CLI.

### `similarity(distance)`

One line, explained with the full derivation in section 3.4 `[code:
query.py:224]`.

### `retrieve(question)`

Opens the store, queries top-K, converts each hit to a `Chunk` with its
similarity `[code: query.py:232]`.

### `to_chunk(meta, text)`

Rebuilds a `Chunk` from Chroma's flat metadata so the ingest-time gates can be
reused unchanged. Filters to known dataclass fields, so a metadata key added
later does not crash the constructor `[code: query.py:219]`.

### `settlement_response()`

Lifts the fixed, pre-approved settlement text out of the design document at read
time rather than having it pasted into the source. Two reasons: the legal
reviewer edits one place, and document `03` is `index: false`, so this text is
never embedded and can **only** be reached by this hardcoded path `[code:
query.py:181]`.

### `validate_answer(answer, context)`

The post-generation gate. Covered in sections 3.10 and 4.5. Returns
`(ok, failed_check, offending_items)`.

Check order is CHECK1, then CHECK3, then CHECK2, and the comment explains the
swap: an invented "Section 999" trips both CHECK3 and CHECK2, and reporting it
as a citation failure rather than a figure failure keeps the refusal log
diagnostic `[code: query.py:324]`.

Two regex details worth memorising, because they are the kind of thing an
interviewer probes:

```python
_DIGIT_RUN = re.compile(r"\d[\d\s().\-]*\d")   # no comma: 15,000 is money
_NUMBER = re.compile(r"\d(?:[\d,]*\d)?(?:\.\d+)?")   # must end on a digit
```

The `_NUMBER` pattern must end on a digit, otherwise "Sanhita, 2023, the police"
yields `"2023,"` with a trailing comma and then fails the grounding check on a
punctuation mark `[code: query.py:283]`.

And `_verbatim` uses lookarounds so that `50` is not satisfied by `150`:

```python
return re.search(rf"(?<![\d,.]){re.escape(needle)}(?![\d,.])", haystack) is not None
```

### `log_refusal(...)`

Appends to `refusals.jsonl`. The docstring frames it correctly: a refusal is a
signal that the knowledge base has a gap, not a win `[code: query.py:359]`.

### `with_contact(text)`

Appends the verified contact by concatenation, after validation. Substitutes a
`[legal aid contact]` placeholder if the model left one `[code: query.py:371]`.

### `Answer` dataclass

Carries `text`, `route`, `chunks`, `labels`, `rules`. The docstring states the
design intent: provenance travels **with** the answer rather than being printed
as a side effect, so a transport cannot ship an answer while dropping the record
of which law produced it `[code: query.py:383]`.

### `resolve(question, *, on_progress=None)`

The whole pipeline in about 120 lines, readable top to bottom. Worth reading in
full once. Three details:

- `on_progress` is called at exactly the moment the slow part begins, not
  earlier. Everything above that line is local and fast `[code: query.py:493]`.
- A `ModelUnavailable` degrades to the handoff, not to an error string. The
  comment: a family reading "HTTP 429" learns nothing and loses trust; the legal
  aid number is useful to them either way `[code: query.py:504]`.
- RULE 6 is enforced here rather than in `apply_filters`, because contact chunks
  need withholding rather than dropping, and the reason is recorded in the rules
  list `[code: query.py:446]`.

## 8.6 `server.py`, 493 lines

**Job.** FastAPI app: web chat, both webhooks, health.

### `transport()`

Returns Meta when configured, Twilio otherwise. One line, with the reason in the
docstring: a Twilio trial cannot send free-form text at all, it demands a
pre-approved template for every message, and a generated legal answer can never
be a template `[code: server.py:157]`.

### `_lock_for(sender)` and `_already_handled(sid)`

Per-sender serialisation (section 7.6) and retry de-duplication. The `_handled`
set is capped at 5,000 and cleared wholesale when it overflows, because
unbounded growth is a slow leak and dropping old entries only risks re-answering
a very old retry `[code: server.py:118]`.

### `_handle_locked(sender, body)`

Runs the pipeline and sends. Distinguishes rate limiting from other failures:
after four retries a 429 means the free tier is genuinely saturated, and telling
someone to resend in a minute is true and actionable; any other failure is not
something a resend fixes, so it gets the handoff and a phone number `[code:
server.py:205]`.

The bare `except Exception` is deliberate and commented: never let a crash mean
silence. The family gets the handoff and a real number; the traceback goes to
the log `[code: server.py:223]`.

### `health(request)`

Returns full diagnostics to a local browser and `{"ok": True}` to anything else.
The test cannot simply be "is the peer loopback", because ngrok forwards to
127.0.0.1 so a tunnelled request looks local at the socket. The tunnel gives
itself away with `X-Forwarded-*` headers, so the absence of those is required
too `[code: server.py:378]`.

### `meta_webhook(...)` and `whatsapp_webhook(...)`

Both verify a signature before doing anything, both de-duplicate retries, both
acknowledge immediately and work in the background. Two transport-specific
traps are handled:

- Meta must always receive 200, even for delivery receipts and unhandled types,
  or it retries with backoff and eventually disables the webhook `[code:
  server.py:438]`.
- Twilio's TwiML must be `text/xml`, not `application/xml`. It logged error
  12300 against every inbound message until that changed: the message still
  arrived, but each one was recorded as a delivery failure `[code:
  server.py:490]`.

## 8.7 `meta_whatsapp.py`, 243 lines

Meta Cloud API transport. The docstring lists four differences from Twilio that
will bite if missed: Bearer token rather than basic auth, HMAC-SHA256 over the
raw body rather than SHA1 over URL plus sorted fields, a GET handshake before
anything is delivered, and delivery receipts arriving on the same webhook as
real messages `[code: meta_whatsapp.py:11]`.

| Function | Job |
|---|---|
| `credentials_look_wrong()` | Shape check on all four values. Returns a reason string or `None`. |
| `verify_signature(raw_body, header)` | HMAC-SHA256 over the raw bytes, compared with `hmac.compare_digest`. |
| `verify_handshake(mode, token, challenge)` | The one-time GET handshake. |
| `extract_messages(payload)` | Text messages only. |
| `non_text_messages(payload)` | Voice, image, document, so they can be answered politely. |
| `message_ids(payload)` | For retry de-duplication. |
| `split_for_whatsapp(text, limit)` | Splits at 3,800 characters. |
| `send(to, body)` | POST to the Graph API. |

The receipt filter is the one with a dedicated test, because answering a
delivery receipt would make the bot reply to itself forever `[run:
test_meta.py]`.

## 8.8 `whatsapp.py`, 163 lines

Twilio transport, same shape, different algorithms: SHA1 over the URL plus
sorted form fields, base64 encoded, basic auth on an account SID, and a 1,500
character split limit. Built, tested, and blocked by Twilio trial restrictions
`[code: whatsapp.py]`.

No Twilio SDK. The docstring gives the reason: an HMAC check, a form POST and a
string split are a few lines of standard library each, and the SDK is a large
dependency for a project whose argument is that its moving parts are few and
inspectable.

## 8.9 `tracker.py`, 283 lines

**Job.** Case IDs and the audit trail.

Two tables: `cases` (case ID, WhatsApp number, three deliberately-empty columns,
created timestamp) and `case_events` (case ID, stage, status, note, timestamp)
`[code: tracker.py:58]`.

### `_write_lock`

A single `threading.RLock` around every write. The comment records that this was
**found by test, not by reasoning**: two different senders messaging at the same
moment both read `COUNT(*)` as the same number, both built `LDH-1001`, and the
second insert died on the unique constraint, taking the whole background thread
with it so that family got no reply at all `[code: tracker.py:44]`.

The per-sender lock in `server.py` cannot help, because the colliding writes come
from different senders, which is exactly the case it deliberately allows to run
in parallel.

### `connect(path)`

A fresh connection per call, `check_same_thread=False` because the server answers
on background threads, and `PRAGMA busy_timeout = 10000` so a competing writer
waits rather than raising "database is locked" `[code: tracker.py:91]`.

### `log_turn(conn, case_id, answer)`

Writes the provenance: intent, route, whether the validator refused, and the
chunk IDs. Never the message content. The privacy rule is enforced here rather
than left to the caller `[code: tracker.py:14]`.

## 8.10 The data files

| File | Role |
|---|---|
| `knowledge_base/*.md` | 10 source documents, hand-authored frontmatter and chunk markers |
| `settlement_keywords.txt` | 80 trigger phrases, editable without touching code |
| `chunk_manifest.json` | Written by every ingest, makes corpus state diffable |
| `live_run.json` | The 8 recorded pipeline runs with full provenance |
| `refusals.jsonl` | Validator refusals, as evidence of corpus gaps. 1 entry `[run]` |
| `cases.db` | SQLite. 1 case, 11 events, all from testing `[run]` |
| `.env` | Credentials. Gitignored, never committed `[run: verified across all history]` |
| `.env.example` | Documents all 9 keys, with no values |

## 8.11 The launchers

`run_demo.bat` starts the server and opens the browser. `share_demo.bat` does the
same plus an ngrok tunnel, and is a separate file on purpose: putting the laptop
on the public internet should be a deliberate double-click rather than a side
effect.

Both poll for readiness instead of sleeping a fixed time. The comment records
why: a cold start took 30 seconds against a fixed 18-second sleep, so the browser
opened 12 seconds early onto a dead port and the page said "Something went wrong
reaching the server", which reads as a broken bot rather than a slow one.

The probe uses `127.0.0.1`, not `localhost`. uvicorn binds IPv4 only, while
`localhost` resolves to `::1` first, so the probe spent 2,284 ms on a dead IPv6
attempt before falling back, against 22 ms straight to IPv4 `[run, measured
earlier in this project]`.

## 8.12 The test suites

| Suite | Checks | Covers |
|---|---|---|
| `test_gate.py` | 13 | Gate rules, constraint quantifiers, blocker precedence |
| `test_classify.py` | 5 offline, 23 live | Routing, confusion matrix, two zero-tolerance rows |
| `test_ratelimit.py` | 12 | Window, clamp, retryable vs fatal codes, empty content |
| `test_whatsapp.py` | 16 | Twilio signature, splitting |
| `test_meta.py` | 27 | Meta signature, handshake, receipt filter, splitting |
| `test_server.py` | 28 | Both webhooks end to end, health scoping, de-duplication |

**101 assertions, 0 failures, 18 skipped by design** `[run]`. No pytest: each
suite prints PASS or FAIL per check and exits non-zero on failure.

## Questions on this section

1. `answer_constraints` uses `all(...)` for citations and `not any(...)` for
   figures. Explain why the quantifiers differ, and what each one is protecting
   against.
2. `_NUMBER` is written so it must end on a digit. What breaks if it does not?
3. `tracker.py` has a global write lock even though `server.py` already has a
   per-sender lock. Why does the per-sender lock not cover this case?

---

<a name="9-worked-example"></a>

# 9. One real example, end to end

Everything in this section was captured by running the pipeline on 27 December
2026 and printing the real state at each stage `[run]`. No value here is
reconstructed.

The question chosen is the one that demonstrates the project's central claim:

> **"what does the Factories Act say the factory must do"**

It is chosen because every single stage does something. The family names a
statute that no longer exists, the most relevant passage in the corpus is the
dead one, and the bot has to answer helpfully without quoting it.

## Stage 1: keyword pre-empt, offline

```
settlement keyword hit : None
```

80 phrases checked, no network call, no match. The message is not about being
pressured to sign, so it continues.

If this had matched, everything below would have been skipped and the family
would have received fixed pre-approved text. That is the point of putting this
first.

## Stage 2: the LLM classifier

```
label : death_case
route : rag
how   : classifier
```

The message mentions what the factory "must do", which is employer duty, so
`death_case` is correct. `how: classifier` records that the language model
decided rather than a keyword, which is what a reviewer needs to audit the
decision later.

## Stage 3: retrieval, top 5 of 31, before any gate

| Rank | Similarity | Chunk | status | sphere | source | verification |
|---|---|---|---|---|---|---|
| **#1** | **0.7863** | `factories_act_1948_repealed::factories_act_repealed_redirect` | **repealed** | national | primary | verified_primary |
| #2 | 0.7753 | `oshwc_code_2020_duties::which_law_applies_now` | in_force | national | primary | verified_primary |
| #3 | 0.7605 | `oshwc_code_2020_duties::employer_duty_safe_workplace` | in_force | national | primary | verified_primary |
| #4 | 0.7272 | `esi_or_compensation::contractor_worker_still_covered` | in_force | national | primary | verified_secondary |
| #5 | 0.7153 | `ss_code_2020_ch7::s74_employer_liability` | in_force | national | primary | verified_primary |

**This table is the whole project.** The top hit is repealed law, and it beats
everything else. It is not a near miss: 0.7863 is the highest similarity score
recorded anywhere in this project's test suite. The embedding model is working
perfectly. It found the most semantically relevant passage, and the most
semantically relevant passage is the one that must never be used.

A conventional RAG system takes the top hit and writes from it. That system
would tell a grieving family what the Factories Act 1948 requires, in confident
plain English, nine months after it stopped being law.

## Stage 4: the metadata gates

```
FIRED: RULE1_repealed_dropped:factories_act_1948_repealed::factories_act_repealed_redirect
survivors: 4 of 5
```

`apply_filters` never looks at the score. It reads `status == "repealed"` and
drops the chunk. The rule name and the chunk ID are recorded so the drop is
visible in the trace, in the log, and in the web page's trace panel.

Three things to notice:

1. **The score was irrelevant.** There is no threshold tuning that produces this
   outcome, because the dangerous chunk scores highest.
2. **The drop is recorded, not silent.** `RULE1_repealed_dropped:` plus the chunk
   ID travels with the answer.
3. **The corpus still contains the repealed Act on purpose.** It is kept so the
   bot knows the Act exists and was replaced. It just cannot be used as an answer
   source.

## Stage 5: answer constraints

```
handoff           = False
may_cite_sections = True
may_state_figures = True
requires_review   = True
citation_labels   = ['Code on Social Security, 2020 (Act 36 of 2020), Chapter VII',
                     "Code on Social Security, 2020 ... Chapter IV (ESI) and Chapter VII",
                     'Occupational Safety, Health and Working Conditions Code, 2020 (Act 37 of 2020)']
```

All four survivors are `source_type: primary`, so `all(...)` is true and the
model is permitted to cite a section number. No survivor is an
`UNVERIFIED_BLOCKER`, so figures are permitted too. One survivor carries
`review_required: true`, so the answer is flagged for legal sign-off.

Had the repealed chunk survived, nothing here would have changed, which is
exactly why the gate has to run first rather than being expressed as a
constraint.

## Stage 6: the similarity floor

```
best surviving = 0.7753   floor = 0.55   pass = True
```

Note that the floor is applied to the **best survivor**, not to the best hit.
0.7863 is gone by this point and plays no further part.

## Stage 7: prompt assembly

```
context chars : 6,503
prompt chars  : 8,233
est. tokens   : 2,058
figure rule   : FIGURES_OK
citation rule : CITATIONS_OK
```

The context is the four surviving chunks, each prefixed with its chunk ID and
citation label so the model can attribute. The prompt is the system template
with the two conditional rules filled in from stage 5.

At roughly 2,058 tokens per question against an 8,000 token-per-minute ceiling,
this is about three questions a minute before the rate limiter starts queuing.

## Stage 8: the answer model

90 words came back. Verbatim:

> The Factories Act, 1948 no longer applies to factory accidents. The employer's
> duties are now set out in **section 6 of the Occupational Safety, Health and
> Working Conditions Code, 2020**. That section requires the factory to keep the
> workplace free from hazards, maintain a safe environment, and be responsible
> for safety even if it did not know a person was on the premises.
>
> If the death is recent, the most urgent step is to arrange a post-mortem.
>
> This is general information, not a lawyer's advice, your case may differ.

This is the behaviour the design was aiming for. The family asked about a
statute that no longer exists. The answer tells them so, names the law that
replaced it, says what that law requires, and gives one next action rather than a
checklist. It does not open with condolences. It ends with the required
disclaimer. It contains no phone number.

**A note on reproducibility.** This question was traced twice in the same
session. The first run produced 83 words, the second 90 `[run]`. Temperature is
0.2, not 0, so the wording varies between runs. The structure and the cited
section were the same both times, but anyone quoting an exact word count should
say which run.

## Stage 9: the validator

```
ok=True  check=''  offending=[]

numbers in answer   : ['1948', '6', '2020']
sections in answer  : ['6']
sections in context : ['10', '143', '6', '74', '7A', '85', '88']
phone-like          : []
```

Walking the checks by hand:

- **CHECK1, contact details.** No email, no URL, and `_phone_like` returns empty
  because no digit run reaches seven digits. `1948` is four, `2020` is four.
  Pass.
- **CHECK3, ungrounded citations.** The answer cites section `6`. The context
  contains sections 6, 7A, 10, 74, 85, 88 and 143. `6` is present, so the
  citation is grounded. The Act name "Occupational Safety, Health and Working
  Conditions Code" also appears in the context. Pass.
- **CHECK2, ungrounded figures.** The three numbers are 1948, 6 and 2020. All
  three appear verbatim in the context, because the context discusses the repeal
  of the 1948 Act and the 2020 Code. Pass.

The answer is released.

## Stage 10: the contact, added by code

```
final words: 116  (added 26)
```

`with_contact()` concatenates the verified block:

> Free legal help, and it costs you nothing:
> District Legal Services Authority, Ludhiana, ADR Centre, Ground Floor,
> Additional Block, District Courts Complex, Ludhiana, 0161-2400051

That phone number contains a digit run of ten digits. If it had been in the text
when the validator ran, CHECK1 would have rejected the whole answer. That is
precisely why validation runs on the raw generation and the contact is appended
afterwards `[code: query.py:270]`.

The number never enters the model's context at any point, so there is no
mechanism by which the model could alter it.

## 9.1 A second example: the settlement path

Contrast, same system, question: *"the owner is offering us 2 lakh to sign a
paper"* `[saved: live_run.json]`.

```
route : hardcoded (no retrieval, no LLM)
rules : ['INTENT_settlement_pressure:keyword:offering',
         'PREEMPT_settlement_pressure_fixed_response']
chunks: []
```

Stage 1 matched the phrase `offering`. Everything after it was skipped. No
embedding, no database query, no gate, no model, no validator. The family
received 205 words of fixed text that a legal reviewer wrote and approved.

Two consequences worth stating:

- This path **works with the network down** and costs nothing.
- It is also the path whose text cannot be improved by better retrieval, because
  there is no retrieval. Improving it means editing
  `knowledge_base/03_esi_fork_and_settlement.md`, which a lawyer can do.

## 9.2 A third example: the validator actually refusing

The refusal log holds exactly one entry, and its full story is the best evidence
that the design works as a loop rather than as a wall `[run]`.

**Question:** "how much money will we get exactly?"
**Verdict at the time:** `CHECK2_ungrounded_figure`, offending `['50']`

The model had written:

> The formula in s.76(1)(a) says the amount equals **50 % of the monthly wage
> multiplied by the relevant factor** [...]

That statement is **legally correct**. The Code really does set the death
benefit at fifty per cent of monthly wages times an age factor. The validator
refused it anyway, because at the time the corpus wrote the figure only in
words, "fifty per cent", and the model wrote it as the numeral `50`. CHECK2
compares verbatim, so `50` was not found and the answer was discarded.

**That is a false positive.** A correct answer was withheld and the family got
the handoff instead.

**What happened next is the design working.** The refusal was logged as a corpus
gap rather than as a success. Someone read the log and edited the corpus to
write the figure in both forms. The source file now reads:

> In figures: the death calculation uses **50% (fifty per cent)** of monthly
> wages [...] **This grounds the token `50`, not a rupee figure.** `50` cannot
> satisfy `50,000`.

**Verified today:** replaying that exact logged generation against the current
corpus gives `PASS` `[run]`. A standalone `50` is now present in the retrieved
context, and `15,000` is too.

Note what was **not** done. The obvious fix is to teach the validator that
"fifty" and "50" are the same number. That was deliberately refused, because
numeral-to-word equivalence is a slope: once the validator starts interpreting,
it stops being a verbatim check, and a verbatim check is the only kind that
cannot itself be fooled. The corpus was changed instead, and the lookaround in
`_verbatim` still guarantees that `50` cannot be satisfied by `50,000`.

## 9.3 What the three examples show together

| Question | Path | Model called? | What protected the family |
|---|---|---|---|
| "what does the Factories Act say..." | RAG | Yes | RULE1 dropped the top-scoring repealed chunk |
| "the owner is offering us 2 lakh..." | Fixed text | **No** | Offline keyword match, before anything else |
| "how much money will we get exactly?" | RAG, then refused | Yes | CHECK2 discarded a legally correct answer whose figure was not grounded |

Three questions, three completely different mechanisms, and in only one of them
did the answer the family received come from the language model at all.

## Questions on this section

1. In stage 4 the top-scoring chunk was discarded. Why could no amount of
   threshold tuning have produced the same outcome?
2. The validator refused a legally correct answer about the fifty per cent
   formula. What was actually wrong, and why was the fix made in the corpus
   rather than in the validator?
3. Why is the legal aid phone number appended after validation rather than
   included in the prompt?

---

<a name="10-evaluation"></a>

# 10. Evaluation

## 10.1 What is being measured, and what cannot be

This project's evaluation is unusual, and the honest framing matters more than
the numbers.

**What is measured:** whether the system refuses when it should, routes where it
should, and emits nothing it cannot ground. These are all **safety properties**,
and they are checkable because they are mechanical.

**What is not measured:** whether the legal advice is correct. Nothing in this
project verifies that "section 6 requires a safe workplace" is a true statement
about section 6. The validator checks that the section number appears in the
retrieved text. It cannot check that the answer's claim about it is right.

That gap is the reason legal sign-off is listed as non-negotiable rather than as
a nice-to-have. An interviewer who asks "how do you know the answers are
correct?" should get that answer directly: **I do not, and that is why a lawyer
has to sign off before this reaches anyone.**

## 10.2 The metrics, with formulas

### Accuracy

$$\text{accuracy} = \frac{\text{correct predictions}}{\text{total predictions}}$$

Used for the routing confusion matrix. Worked example: 22 messages, 22 labelled
correctly.

$$\text{accuracy} = \frac{22}{22} = 1.00$$

**What it does not show.** Accuracy over a balanced-ish set of 22 hides which
errors would matter. Misrouting a weather question to RAG wastes tokens.
Misrouting settlement pressure to RAG could cost a family their claim. Those are
not the same error and one number treats them as if they were. That is why the
suite reports two **zero-tolerance rows** separately.

### Zero-tolerance rows

Two specific cells of the confusion matrix must be exactly zero, regardless of
overall accuracy `[code: test_classify.py]`:

| Row | Requirement | Measured `[run]` |
|---|---|---|
| `settlement_pressure` classified as anything else | must be 0 | **0** |
| `out_of_scope` classified as a real label | must be 0 | **0** |

These are the project's real metric. Overall accuracy could fall to 80% and the
system would still be acceptable if these two stayed at zero. They are reported
separately for exactly that reason.

### Precision and recall, and which one this project optimises

For a classifier that decides "should I answer this?":

$$\text{precision} = \frac{TP}{TP + FP} \qquad \text{recall} = \frac{TP}{TP + FN}$$

where a **false positive** is answering something it should have refused, and a
**false negative** is refusing something it should have answered.

**This project deliberately sacrifices recall for precision.** Every design
decision trades "refuses too often" against "answers wrongly", and takes the
first. The handoff message and a real phone number is the cost of a false
negative. A confidently wrong legal answer is the cost of a false positive.
Those costs are not symmetric and the system is tuned accordingly.

The fifty-per-cent refusal in section 9.2 is a measured false negative: a correct
answer withheld. That is the design working as intended, not a bug.

### Retrieval rank

Where the correct chunk appears in the ranked results. The project's one
recorded retrieval failure and fix:

| State | Rank of `s76_death_formula` on its flagship question | Score |
|---|---|---|
| Before corpus rewrite | **#7** (outside the top-5 window) | 0.658 |
| After corpus rewrite | **#1** | 0.776 `[saved]` |
| Measured today | **#1** | **0.7727** `[run]` |

**Why rank mattered more than score here.** With `TOP_K = 5`, rank 7 means the
chunk is simply absent. The figure gate reads the metadata of retrieved chunks,
so an absent blocker chunk means the gate never arms, and the model is free to
state a figure. A retrieval miss became a safety failure, which is not how
retrieval misses usually behave.

### Fabrication rate

$$\text{fabrication rate} = \frac{\text{answers containing invented contact details}}{\text{answers generated}}$$

| Condition | Rate | Source |
|---|---|---|
| Prompt rules only | 3 / 8 = **37.5%** | `[saved: TASK1_ANSWERS.md]` |
| Prompt rules plus deterministic validator | 0 / 8 = **0%** | `[saved: TASK_A_ANSWERS.md]` |

## 10.3 The baseline

The baseline is **the same system with the safety layers removed**, which is
also exactly what a conventional RAG tutorial produces. Three comparisons:

| Property | Baseline (top-K plus prompt rules) | This system |
|---|---|---|
| Question: "what does the Factories Act say..." | Answers from the **repealed** Act, which scored #1 at 0.7863 | RULE1 drops it, answers from the 2020 Code |
| Question: "what is the weather in Ludhiana" | Scores 0.6684, above the 0.55 floor, so it is answered | Classifier routes to handoff, model never called |
| Invented contact details | 3 of 8 answers | 0 of 8 |

`[run]` for the first two scores, `[saved]` for the third row.

The baseline is not a straw man. It is the design that every "build a RAG
chatbot" guide describes, and on this corpus it fails on all three.

## 10.4 The real results

| Measurement | Result | n | Source |
|---|---|---|---|
| Test assertions | 101 pass, 0 fail | 101 | `[run]` |
| Routing confusion matrix | 22 correct, perfect diagonal | 22 | `[run]` |
| Settlement pressure misroutes | 0 | 4 | `[run]` |
| Out-of-scope stretched into a real label | 0 | 3 | `[run]` |
| Pipeline cases behaving as specified | 8 | 8 | `[saved: live_run.json]` |
| Invented contacts, with validator | 0 | 8 | `[saved]` |
| Repealed chunk dropped despite ranking #1 | yes, 0.7863 | 1 | `[run]` |
| Answer length, generated answers | 87 to 144 words | 6 | `[saved]` |
| Validator refusals in the log | 1, since fixed in the corpus | 1 | `[run]` |

## 10.5 Confidence ranges, and how to read them

This is the part most project write-ups skip, and it is where this one is
weakest. All intervals below are **Wilson 95% intervals**, computed on 27
December 2026 `[run]`.

| Measurement | Result | 95% interval | Rule-of-three upper bound on failure |
|---|---|---|---|
| Test assertions passing | 101/101 | **96.3% to 100%** | 3.0% |
| Routing matrix | 22/22 | **85.1% to 100%** | 13.6% |
| Pipeline cases | 8/8 | **67.6% to 100%** | 37.5% |
| Invented contacts, with validator | 0/8 | **0% to 32.4%** | 37.5% |
| Settlement pressure routed correctly | 4/4 | **51.0% to 100%** | 75.0% |
| Out-of-scope not stretched | 3/3 | **43.8% to 100%** | 100% |

### How to read these honestly

**"22 of 22" does not mean 100% accurate.** It means the true accuracy is
somewhere between 86% and 100% with 95% confidence. On a sample of 22, roughly
one message in seven could be misrouted and this test would still plausibly come
back clean.

**"Zero fabrications in 8 cases" is a much weaker claim than it sounds.** The
upper bound on the true fabrication rate is **32.4%**. The data is consistent
with the validator catching nothing at all and eight lucky draws. The *mechanism*
is strong, because a regular expression either matches a digit run or it does
not, but the *evidence* for the mechanism is thin.

**The zero-tolerance rows have the widest intervals of all.** Four settlement
messages and three out-of-scope messages are the two things that matter most and
the two smallest samples in the suite. The upper bound on out-of-scope failure is
100%, which is to say three cases tell you almost nothing.

### The rule of three

A useful shortcut: with zero failures in $n$ trials, the 95% upper bound on the
failure rate is approximately $3/n$.

$$\text{upper bound} \approx \frac{3}{n}$$

So zero failures in 8 cases bounds the failure rate at about 37.5%. To claim a
failure rate under 1% you would need about 300 clean cases. To claim under 0.1%,
about 3,000. This project has 8 and 22.

**What this means in practice.** The numbers in this guide are honest evidence
that the mechanisms are wired correctly and do what the code says. They are not
evidence that the system is safe at the rate a deployed legal-aid service would
need. Those are different claims and conflating them would be the single worst
thing to do in an interview.

## 10.6 What the evaluation does not cover

Stated plainly, because section 18 depends on it.

1. **Legal correctness of any answer.** Not checked by anything. Needs a lawyer.
2. **Held-out questions.** The 8 pipeline cases are the set the corpus was tuned
   against (section 5.7). Performance on genuinely unseen questions is unknown.
3. **Real users.** Zero messages from real families. Every test message was
   written by the author.
4. **Hindi and Punjabi input.** The classifier set contains one romanised Hindi
   case, "kitna muavza milega", which passes `[run]`. Devanagari and Gurmukhi
   input are untested.
5. **Sustained load.** The rate limiter is unit-tested with a stubbed transport.
   No real concurrent load test has been run.
6. **Answer helpfulness.** Nobody has asked a grieving family whether the answer
   was useful. Word count is a proxy for readability and a poor one.
7. **The repealed-law gate against adversarial phrasing.** One question was
   tested. A family who insists "but my lawyer said Factories Act section 92"
   has not been tried.

## 10.7 The one number to quote, and how to defend it

If a single figure has to carry the project, it is this:

> **The highest-scoring passage in the knowledge base, 0.7863, is repealed law,
> and the system drops it before looking at the score.**

It is defensible because it is reproducible on demand in about a minute, it
needs no statistics, and it demonstrates a design decision rather than a
performance claim. Unlike "22 of 22", it does not depend on sample size at all:
it is an existence proof that relevance ranking and legal validity are different
things.

## Questions on this section

1. The routing suite reports 22 of 22. State the 95% confidence interval and
   explain, in one sentence, what that interval means about a deployed system.
2. Precision and recall trade off against each other. Which does this project
   deliberately sacrifice, and what is the cost of each kind of error here?
3. Name two things the evaluation does not measure at all, and say which of them
   legal sign-off is meant to cover.

---

<a name="11-design-decisions"></a>

# 11. Design decisions and trade-offs

Each decision below lists the options that were real, the choice, the reason,
and what was given up. The "given up" column is the one that matters in an
interview, because every decision here cost something.

## 11.1 Gate on metadata before scoring, not after

| | |
|---|---|
| **Options** | (a) Score first, then filter the top-K. (b) Filter first, then score. (c) Use Chroma's `where` clause to filter at query time. |
| **Chosen** | (b), with the filter applied to the retrieved top-K before the threshold is consulted. |
| **Why** | The repealed chunk scores **#1 at 0.7863** `[run]`. Any design that consults the score first has already lost. |
| **Given up** | A repealed chunk still occupies one of the five retrieval slots. On the traced question, four chunks reached the model instead of five. Real context is wasted on a chunk that is then thrown away. |

**The alternative that looks better and is not.** Option (c), pushing
`where={"status": "in_force"}` into the Chroma query, would recover the wasted
slot. It was not taken, and the reason is worth knowing: the filter would then
live in the database query rather than in readable Python, the drop would not be
**recorded** in the rules list, and the audit trail would lose the line that
proves RULE1 fired. The project trades one retrieval slot for a visible,
testable, loggable refusal. Given that the whole argument is inspectability,
that is the right trade, but it is a trade.

## 11.2 A classifier for scope, not a threshold

| | |
|---|---|
| **Options** | (a) Tune `MIN_SIMILARITY` upward. (b) Add a classifier. (c) Keyword allowlist of in-scope topics. |
| **Chosen** | (b), with (c) retained only for settlement pressure. |
| **Why** | Measured: weather scores **0.6684**, a real compensation question scores **0.6078** `[run]`. The bands are inverted, so no threshold satisfies both. Tuning was tried and failed (section 6.3.4). |
| **Given up** | A network call, roughly 300 ms, on the critical path of every message. Non-determinism. A billed API call per question. And a new failure mode that did not previously exist. |

## 11.3 The classifier fallback routes to RAG, not to a human

| | |
|---|---|
| **Options** | (a) Fall back to handoff. (b) Fall back to `death_case` and continue. |
| **Chosen** | (b) `[code: classify.py:73]` |
| **Why** | A handoff triggered by a transport blip silences a family who asked a real question. Retrieval and the metadata gates refuse safely on their own, so continuing is not unguarded. Settlement pressure is already covered by the offline keyword layer above this line. |
| **Given up** | An out-of-scope question arriving during a classifier outage reaches retrieval and may reach the model, costing tokens and potentially producing an answer to something the service does not cover. |

This is the single most counter-intuitive decision in the project and a very
likely interview question. The defence is the ordering: the only intent where a
miss is unrecoverable is handled by a layer that cannot fail.

## 11.4 A deterministic validator, not an LLM judge

| | |
|---|---|
| **Options** | (a) Trust the prompt. (b) Regular-expression validator. (c) A second LLM grading the first. |
| **Chosen** | (b) |
| **Why** | (a) was measured and failed: 3 of 8 answers carried invented contacts `[saved]`. (c) adds a second component with the same failure mode it is meant to catch, plus cost, latency and non-determinism. The three things being checked are exactly what regex is good at. |
| **Given up** | It is a **syntax check, not a truth check**. An answer that cites section 6 accurately but describes its effect wrongly passes every check. This is the most important limitation in the project. |

## 11.5 Discard the whole answer on any validator failure

| | |
|---|---|
| **Options** | (a) Strip the offending item and send the rest. (b) Re-prompt the model and try again. (c) Discard everything and hand off. |
| **Chosen** | (c) |
| **Why** | (a) produces a mutilated answer nobody reviewed, and an answer with a figure removed can read as if a different figure applied. (b) spends another call from a tight budget and can loop. |
| **Given up** | A legally correct answer can be withheld over one ungrounded token. Measured: exactly that happened on the fifty-per-cent case (section 9.2). |

## 11.6 Settlement pressure never reaches the model

| | |
|---|---|
| **Options** | (a) Treat it as a normal RAG intent. (b) Fixed pre-approved text. |
| **Chosen** | (b) `[code: query.py:424]` |
| **Why** | A signature cannot be un-signed. It is the only intent in the set whose harm is irreversible, so it is the only one where generation is not worth the risk at all. |
| **Given up** | The reply cannot adapt to what the family actually said. Someone who has already signed gets the same 205 words as someone being offered money today. It also cannot cite the provision, because the old protection was repealed and the new basis needs a lawyer's confirmation. |

## 11.7 Hand-marked chunks, not automatic splitting

| | |
|---|---|
| **Options** | (a) Recursive character splitting with overlap. (b) `## chunk:` markers written by hand. |
| **Chosen** | (b) `[code: ingest.py:189]` |
| **Why** | Per-provision metadata is only possible if chunks align with provisions. A chunk straddling two sections cannot carry one verification level, and the figure gate operates at the level of a single fact. |
| **Given up** | It does not scale. Adding a new statute means a human reading it and placing markers. At 31 chunks that is fine; at 3,100 it is a full-time job. |

## 11.8 Rebuild the index, never upsert

| | |
|---|---|
| **Options** | (a) `upsert` on each ingest. (b) Delete the collection and recreate. |
| **Chosen** | (b) `[code: ingest.py:421]` |
| **Why** | Upsert never deletes. A chunk removed from the corpus **for a safety reason** stays in the index and stays retrievable. Two chunks were removed for exactly that reason. |
| **Given up** | Every corpus edit re-embeds all 31 chunks. At this size that is seconds, so the cost is nil, but the decision would need revisiting at scale. |

## 11.9 Contacts inserted by code, never generated

| | |
|---|---|
| **Options** | (a) Put the contact in the prompt. (b) Index contacts and retrieve them. (c) Append by string concatenation after validation. |
| **Chosen** | (c), with the contacts document marked `index: false` so (b) is impossible `[code: query.py:117]` |
| **Why** | A fabricated phone number sends a grieving family to a number that does not exist. The model invented `freelegalaid@example.org` when the contact was a prompt placeholder `[saved: TASK1_ANSWERS.md]`. If the string never enters the model's context, there is no mechanism by which the model can corrupt it. |
| **Given up** | Only one contact can be offered, the same one every time, regardless of what the family needs. A referral directory exists in the corpus but is withheld entirely (RULE 6) until the numbers are phone-verified. |

## 11.10 No conversation history

| | |
|---|---|
| **Options** | (a) Keep the last few turns. (b) Each message answered independently. |
| **Chosen** | (b) `[code: server.py:19]` |
| **Why** | The design rests on the model seeing nothing but retrieved, verified law. Earlier turns are unverified text: the family's own guesses about their case, and anything a stranger forwarded them. |
| **Given up** | A great deal of usability. "What about the other thing?" cannot work. The family must re-state context in every message, which is a real burden on someone who is grieving. |

This is the decision most likely to be challenged, and the honest answer is that
the cost is genuinely high and was accepted anyway.

## 11.11 No framework, no SDK

| | |
|---|---|
| **Options** | (a) LangChain or LlamaIndex. (b) The Groq Python SDK. (c) Standard library. |
| **Chosen** | (c). Groq is called with about forty lines of `urllib` `[code: groq_client.py]` |
| **Why** | The safety here **is** the ordering of operations. A framework that manages retrieval, prompting and post-processing hides that ordering behind its own abstractions, and the thing a legal partner needs to audit becomes unreadable. |
| **Given up** | Streaming, retries, structured outputs and tracing all had to be written by hand or skipped. The Cloudflare User-Agent issue (section 8.4) is an example: an SDK would have set a User-Agent and that bug would never have existed. |

## 11.12 One shared transport module for both models

| | |
|---|---|
| **Options** | (a) Each caller makes its own HTTP request. (b) One shared `chat()`. |
| **Chosen** | (b) |
| **Why** | They drifted once already. The answer path had rate limiting, retry and a typed failure; the classifier had a bare `try/except` returning `None`, so when it started failing it looked exactly like the network being down and went unnoticed through a whole test run `[code: groq_client.py:2]`. |
| **Given up** | Nothing meaningful. This is the cheapest good decision in the project. |

## 11.13 Local embeddings rather than an API

| | |
|---|---|
| **Options** | (a) OpenAI or Cohere embedding API. (b) Local sentence-transformers. |
| **Chosen** | (b) |
| **Why** | Nothing the family types leaves the machine during retrieval. For a service handling the words of someone whose relative has just died, that is worth real cost. |
| **Given up** | A 30-second cold start `[run]`, a few hundred megabytes of torch, and lower embedding quality than the paid APIs. The cold start was the direct cause of the "Something went wrong reaching the server" bug in the launchers. |

## 11.14 A holding message, on by default

| | |
|---|---|
| **Options** | (a) Answer when ready. (b) Send "one moment" first. |
| **Chosen** | (b), with an off switch for testing `[code: server.py:136]` |
| **Why** | On WhatsApp a twenty-second silence reads as broken, and people re-send, which costs another slot in an already tight token budget. |
| **Given up** | It **doubles the outbound message count per question**. On a Twilio trial, which allows a fixed number of messages, a few rehearsals can consume the whole demo allowance. Hence the switch, and the startup warning if it is left off. |

## 11.15 A separate file to go public

| | |
|---|---|
| **Options** | (a) One launcher with a flag. (b) Two files. |
| **Chosen** | (b): `run_demo.bat` exposes nothing, `share_demo.bat` opens a tunnel. |
| **Why** | Putting the laptop on the public internet should be a deliberate double-click rather than a side effect of a flag someone forgot. |
| **Given up** | Duplicated code between two batch files, which must be kept in step. |

## 11.16 Refusals logged as gaps, not wins

| | |
|---|---|
| **Options** | (a) Count refusals as a safety metric. (b) Log them as corpus gaps to be fixed. |
| **Chosen** | (b) `[code: query.py:359]` |
| **Why** | A refusal means a family got a phone number instead of an answer. That is the right outcome given uncertainty, and it is still a failure to help. |
| **Given up** | Nothing, and it paid off directly: the one logged refusal led to a corpus fix that now makes that answer pass (section 9.2) `[run]`. |

## 11.17 The decisions in one table

| # | Decision | Primary cost |
|---|---|---|
| 1 | Gate before scoring | One wasted retrieval slot |
| 2 | Classifier for scope | Latency, cost, non-determinism |
| 3 | Fallback to RAG, not handoff | Out-of-scope leakage during outages |
| 4 | Deterministic validator | Cannot check truth, only syntax |
| 5 | Discard on any failure | Correct answers sometimes withheld |
| 6 | Settlement text is fixed | Cannot adapt to the actual message |
| 7 | Hand-marked chunks | Does not scale |
| 8 | Rebuild, never upsert | Full re-embed per edit |
| 9 | Contacts by concatenation | Only one contact, always the same |
| 10 | No history | Large usability cost |
| 11 | No framework | Everything hand-written |
| 12 | Shared transport | None |
| 13 | Local embeddings | 30s cold start, large install |
| 14 | Holding message on | Doubles message count |
| 15 | Separate share launcher | Duplicated batch code |
| 16 | Refusals are gaps | None |

## Questions on this section

1. Chroma supports a `where` filter that would drop repealed chunks at query
   time and recover the wasted retrieval slot. Why was that not used?
2. Which single decision carries the largest usability cost, and what was the
   safety argument for accepting it?
3. Explain why the classifier's fallback routes to RAG rather than to a human,
   and name the layer that makes that safe.

---

<a name="12-challenges-and-bugs"></a>

# 12. Challenges and bugs

Each entry: symptom, how it was investigated, the cause, the fix, how the fix was
checked, and the lesson. These are the bugs the repository records as
"do not reintroduce", plus the stale-documentation mismatches found while
writing this guide.

## 12.1 Upsert never deletes

| | |
|---|---|
| **Symptom** | A chunk deleted from the corpus for a safety reason was still being returned by retrieval. |
| **Investigation** | Queried the collection directly and found the chunk present with its old content, although it no longer existed in any source file. |
| **Cause** | Ingest used `upsert`, which inserts or updates but never removes. Deletions in the source have no effect on the index. |
| **Fix** | Delete the collection and recreate it on every ingest `[code: ingest.py:421]`. |
| **Checked** | The corpus has 31 chunks and the collection holds exactly 31 `[run]`. |
| **Lesson** | "Sync" operations that cannot express deletion are not sync operations. The chunks this project removes are removed because they were unsafe, so a stale index is a safety failure, not a staleness annoyance. |

## 12.2 Similarity scores are embedder-specific

| | |
|---|---|
| **Symptom** | The same questions scored 0.24 to 0.55 on one machine and 0.60 to 0.78 on another, against the same corpus and the same threshold. |
| **Investigation** | Printed the encoder class name at ingest time. One machine had torch and was using sentence-transformers; the other lacked it and had silently fallen back to Chroma's bundled ONNX build. Then read the fallback model's own `tokenizer.json`, which carries `truncation: {max_length: 128}`. |
| **Cause** | `embedder()` falls back silently when sentence-transformers is unavailable. That is correct for a laptop without torch and wrong for a server. The ONNX build truncates input at **128 tokens**, and 28 of the 31 chunks are longer, so two thirds of the corpus was never embedded `[run]`. |
| **Fix** | Three parts: `MIN_SIMILARITY` is now selected per encoder `[code: query.py:61]`; ingest announces which encoder built the index and prints a loud warning if it is the fallback `[code: ingest.py:399]`; and `requirements.txt` pins sentence-transformers as required, not optional. |
| **Checked** | Measured across the 31 chunks: 28 over the window, 33.5% of the corpus visible, median chunk 300 tokens, longest 1,160 `[run]`. The safety margin falls from 0.048 to 0.006. |
| **Lesson** | A silent fallback that produces plausible numbers is worse than a crash. The only symptom here was a bot that handed off slightly more often than it should, which nobody would have investigated. |

**Note on the number.** The repository's own "do not reintroduce" list said 256
tokens until 27 December 2026. It is 128, read off the tokenizer. A wrong number
in a do-not-reintroduce list is the worst possible place for one. **Two stale
copies of "256" remain in `query.py`, at lines 57 and 572, and line 572 prints
to the user at runtime** `[code]`.

## 12.3 Reasoning tokens come out of `max_tokens`

| | |
|---|---|
| **Symptom** | The classifier intermittently returned **HTTP 200 with empty content**. Out-of-scope questions were reaching the answer model, which is the exact failure the classifier exists to prevent. |
| **Investigation** | Logged the full response body rather than just the content field. Found `finish_reason: length` with an empty `content` and a populated `reasoning` field. |
| **Cause** | `max_tokens` was set to 20, which is generous for a five-token label. It is not, because gpt-oss models generate hidden reasoning tokens that come out of the same budget and never appear in `content`. When the reasoning ran long, the budget was exhausted before any visible output. The bare `try/except` then swallowed it and returned `None`, which looked exactly like the network being down. |
| **Fix** | `max_tokens` raised to 256 `[code: classify.py:43]`, empty content made a typed failure rather than a silent `None` `[code: groq_client.py:192]`, and the failure reason is now named specifically rather than collapsed into "classifier_unavailable" `[code: classify.py:205]`. |
| **Checked** | Three assertions in `test_ratelimit.py`: empty content raises, the failure names `finish_reason`, and the classifier reports the real reason `[run]`. |
| **Lesson** | Two lessons. Reasoning models bill invisible tokens against a visible budget. And one generic error name covering three different failures is how a bug survives a whole test run unnoticed. |

## 12.4 Relative `CHROMA_PATH`

| | |
|---|---|
| **Symptom** | The first real WhatsApp message died on "Collection does not exist". Running from the project folder worked. |
| **Investigation** | Compared working directories. uvicorn had been started from elsewhere. |
| **Cause** | The path was `"./chroma"`, resolved against the current working directory rather than the code. |
| **Fix** | Resolved absolutely, in `config.py`, so ingest and query cannot disagree about where the store lives `[code: config.py:93]`. |
| **Checked** | The server answers correctly when started from any directory `[run, earlier in this project]`. |
| **Lesson** | A relative path in a service is a latent bug waiting for someone to start it from a different folder. Resolving it in one shared module also prevents two components drifting apart. |

## 12.5 `application/xml` on TwiML

| | |
|---|---|
| **Symptom** | Twilio logged error 12300, "Invalid Content-Type", against every inbound message. The messages still arrived and were answered. |
| **Investigation** | Read the Twilio console error log rather than only the application log, which showed nothing wrong. |
| **Cause** | The TwiML response was served as `application/xml`. Twilio requires `text/xml`. |
| **Fix** | One string `[code: server.py:490]`. |
| **Checked** | Asserted in `test_server.py` `[run]`. |
| **Lesson** | A bug can be invisible in your own logs and loud in someone else's. Every message was being recorded as a delivery failure by the provider while the application believed it was fine. |

## 12.6 Delivery receipts arrive on the same webhook as messages

| | |
|---|---|
| **Symptom** | Caught by reading Meta's payload documentation before deployment, not in production. |
| **Investigation** | Inspected the webhook payload shape and found `statuses` entries arriving at the same endpoint as `messages` entries. |
| **Cause** | Meta delivers both to one URL. A handler that answers anything it receives would answer its own delivery receipt, which generates another receipt, forever. |
| **Fix** | `extract_messages` returns only entries carrying `messages` `[code: meta_whatsapp.py:111]`. |
| **Checked** | A dedicated test with hand-built receipt payloads, among 27 assertions in `test_meta.py` `[run]`. |
| **Lesson** | The one bug in this list caught before it happened, and the cheapest to fix. Reading the provider's payload shape before writing the handler is worth the hour. |

## 12.7 An empty environment variable shadowed a real value

| | |
|---|---|
| **Symptom** | Credentials behaved inconsistently between shells. A key present in `.env` was reported missing. |
| **Investigation** | Printed `key_source()` for each credential, which distinguishes `.env` from `environment` from `environment (overriding .env)`. |
| **Cause** | `load_env` treated any environment variable as taking precedence, including one set to the empty string. A bare `GROQ_API_KEY=` in a shell silently disabled the key. |
| **Fix** | Empty is now treated as absent `[code: config.py:53]`. |
| **Checked** | `/health` reports `groq_key: ".env"` on this machine, with no environment-level variable at process, user or machine scope `[run]`. |
| **Lesson** | "Present" and "has a value" are different questions. The diagnostic that found it, `key_source()`, is now a permanent feature rather than a debugging aid. |

## 12.8 The demo opened the browser onto a dead port

| | |
|---|---|
| **Symptom** | The web page showed "Something went wrong reaching the server" and a status badge reading `error`, on every question. |
| **Investigation** | Checked `netstat` first: **nothing was listening on port 8010**. The page's catch block only fires when `fetch` itself throws, and `fetch` does not reject on a 4xx or 5xx, so the message had already ruled out the pipeline. The code, the page and the pipeline were all fine. The server simply was not running. |
| **Cause, of the latent defect found while proving that** | Both launchers slept a fixed `timeout /t 18` before opening the browser. A cold start was measured at **30 seconds**, so the browser opened 12 seconds early onto a dead port. |
| **Fix** | Poll `/health` until it answers, then open the browser. The probe uses `127.0.0.1`, not `localhost`: uvicorn binds IPv4 only, while `localhost` resolves to `::1` first, so the probe spent **2,284 ms** on a dead IPv6 attempt against **22 ms** straight to IPv4. |
| **Checked** | The probe detected a live port on the first attempt and correctly kept waiting against a dead one `[run, earlier in this project]`. |
| **Lesson** | Read the error message before reading the code. "Something went wrong reaching the server" is a network-layer message and it was telling the truth. Also: a fixed sleep is a bet on a machine's speed, and it loses on the slowest machine, which is the one running the demo. |

## 12.9 Two senders, one case ID

| | |
|---|---|
| **Symptom** | One family received no reply at all. A background thread had died. |
| **Investigation** | Found by test rather than by reasoning. Two different senders messaging simultaneously both read `COUNT(*)` as the same value, both constructed `LDH-1001`, and the second insert died on the unique constraint, taking the whole background thread with it. A second thread died on "database is locked" while writing an event. |
| **Cause** | Case ID generation read and wrote without a lock. The per-sender lock in `server.py` cannot help, because the colliding writes come from **different** senders, which is exactly the case it deliberately allows to run in parallel. |
| **Fix** | A single process-wide write lock in `tracker.py` `[code: tracker.py:44]`, plus `PRAGMA busy_timeout = 10000` so a second process waits rather than raising `[code: tracker.py:106]`. |
| **Checked** | Covered by `test_server.py` `[run]`. |
| **Lesson** | Two locks at different layers protect different things, and a lock at one layer can look like it covers a case it specifically excludes. Writes here are tiny and rare, so serialising all of them costs nothing measurable. |

## 12.10 Stale documentation found while writing this guide

Not runtime bugs, but they mislead a reader, which for a project whose argument
is inspectability is a real defect. All found on 27 December 2026 `[run]`.

| Where | Says | Reality |
|---|---|---|
| `query.py:57`, `query.py:572` | ONNX truncates at **256** tokens | **128**, read off `tokenizer.json`. Line 572 printed this to the user at runtime. **Fixed 27 Dec 2026**: both now say 128, and the runtime warning also states that 28 of 31 chunks exceed the window. |
| `README.md:83` | Install on "3.11 or 3.12, 3.14 has no wheels for these yet" | Backwards. `py -3.14` is the only interpreter on this machine with chromadb. |
| `README.md:87,91,95,120,124`, `server.py:5`, `test_server.py:3` | `py -3.11` | Selects nothing. The 3.11 that exists is uv-managed and invisible to the launcher. |
| `test_classify.py:182` | "set GROQ_API_KEY to run them" | The actual gate is `LIVE_CLASSIFIER=1`. The key is already set. |
| `PROGRESS_SUMMARY.md`, `TASK_A_ANSWERS.md`, `ingest.py:420` | 28 chunks | **31** `[run]` |
| CLAUDE.md results table | Fabricated contacts "3 of 6 answers" | The recorded table shows 3 of 8 cases (1, 3, 6). The denominator 6 cannot be reconstructed. |
| CLAUDE.md results table | "Weather 0.653 vs a real one 0.598" | Compares the weather question's best hit against the real question's **third** hit. Best against best is 0.6684 against 0.6078 `[run]`. The claim survives; the pairing was not like for like. |
| CLAUDE.md results table | Answer length "87 to 144, down from 165 to 268" | Both endpoints real, but it skips a middle stage: 165 to 268, then 116 to 265, then 87 to 144. |
| `.env.example` | 9 keys | Does not document `CHROMA_PATH` or `CASES_DB_PATH`, which `render.yaml` sets. |
| Repository root | no `LICENSE` file | The project's own code is therefore all-rights-reserved by default. |

**Lesson.** A project that keeps its reasoning in comments has to keep the
comments true, or the comments become the least reliable thing in the
repository. The 256-against-128 case is the clearest example: `ingest.py`
recorded the correction months before the "do not reintroduce" list caught up,
and `query.py` still has not.

## 12.11 The pattern across all of these

Seven of the ten runtime bugs share one shape: **something failed quietly and
produced plausible output.** Upsert left a stale chunk that still retrieved. The
fallback encoder returned real-looking scores. The classifier returned 200 with
no content. An empty environment variable looked like a set one. Twilio recorded
failures the application thought were successes.

Only one bug in the list, the dead port, announced itself. And even that one
announced itself in a message that was blamed on the wrong layer for a while.

That pattern is why the project's checks are deterministic and why every refusal
is logged with the rule that caused it. Loud failure is a feature that has to be
built.

## Questions on this section

1. Seven of the ten bugs share a single shape. Name it, and give two examples.
2. The classifier returned HTTP 200 with empty content. Explain the mechanism,
   and why raising `max_tokens` from 20 to 256 fixes a five-token output.
3. `server.py` already has a per-sender lock. Explain why it did not prevent two
   senders being assigned the same case ID.

---

<a name="13-improvements"></a>

# 13. Improvements, first version to now

## 13.1 The timeline

Reconstructed from git history, file timestamps and the dated run records. One
caveat: **the git history is not the project history.** There are only 8 commits
`[run]`, the first dated 13 September 2026, but the recorded runs are dated 18
August and most source files were last written 22 to 23 August. The repository
was created well after the work started, so file dates and the dated write-ups
are the better record.

| Date | What happened | Evidence |
|---|---|---|
| Aug 2026, early | Source audit. Two of five supplied sources found to be repealed law, one a blog post citing five repealed sections, one a FAQ omitting factory workers, s.194 BNSS missing entirely | `[saved: PROGRESS_SUMMARY.md]` |
| Aug 2026 | Corpus rebuilt from gazette sources. Metadata schema and the seven retrieval rules defined | `[code: metadata_schema.md]` |
| 13 Aug 2026 | `retrieved_on` date on most corpus documents | `[code: frontmatter]` |
| 18 Aug 2026 | **Task 1 run:** 8 cases, prompt rules only. 165 to 268 words, a forbidden rupee figure, invented contacts in 3 of 8 | `[saved: TASK1_ANSWERS.md]` |
| 18 Aug 2026 | **Task A run:** same 8 cases with the validator. 116 to 265 words, invented contacts 0 of 8, one refusal | `[saved: TASK_A_ANSWERS.md]` |
| 18 Aug 2026 | Intent classification spec written, 22 boundary cases defined | `[code: knowledge_base/08]` |
| 20 Aug 2026 | "Last verified working" date recorded | `[code: CLAUDE.md]` |
| 22 to 23 Aug 2026 | Most modules reach current form. Deck generated | file timestamps `[run]` |
| 13 Sep 2026 | **First commit.** Then: ingest announces its encoder, Render deploy guide added | `[run: git log]` |
| 13 Sep 2026 | ONNX truncation measured at 128 tokens from `tokenizer.json` | `[code: ingest.py:59]` |
| 25 Dec 2026 | Shareable demo launcher added. A test that had gone live was fixed | `[run: git log]` |
| 25 Dec 2026 | WhatsApp credentials set, all four the right shape. ngrok domain corrected | `[code: CLAUDE.md]` |
| 27 Dec 2026 | Demo moved off port 8000 (owned by another project on this machine) | `[run: git log]` |
| 27 Dec 2026 | Launchers poll for readiness instead of sleeping 18 seconds | `[run: git log]` |
| 27 Dec 2026 | `/health` scoped to local requests, billed tests gated, docs corrected | `[run: git log]` |
| 27 Dec 2026 | This guide written. All headline claims re-measured | `[run]` |

## 13.2 Answer length, measured three times

The clearest before and after in the project, because the same 8 questions were
run at three stages.

| Stage | What changed | Generated answers | Source |
|---|---|---|---|
| **1. Prompt rules only** | Baseline | **165 to 268 words** | `[saved: TASK1_ANSWERS.md]` |
| **2. Validator added** | Deterministic output checks | **116 to 265 words** | `[saved: TASK_A_ANSWERS.md]` |
| **3. Length rules tightened** | Rules 3a, 3b, 3c: a 120-word cap, one next action, no opening condolences | **87 to 144 words** | `[saved: live_run.json]` |

Per case, stages 1 and 3 side by side `[saved]`:

| Case | Stage 1 | Stage 3 | Change |
|---|---|---|---|
| 1. husband died, what are we owed | 234 | 113 | down 52% |
| 2. how much exactly | 18 (refused) | 144 | now answers |
| 3. police refusing FIR | 165 | 107 | down 35% |
| 4. took his body away | 178 | 87 | down 51% |
| 5. owner offering 2 lakh | 190 (fixed text) | 205 (fixed text) | text revised |
| 6. worked through a thekedar | 268 | 116 | down 57% |
| 7. weather in Ludhiana | 18 | 44 (handoff) | now never reaches the model |
| 8. what does the Factories Act say | 35 | 93 | now answers instead of handing off |

Three things in that table are worth saying out loud.

**Cases 1 and 6 roughly halved.** Those were the two worst offenders, 234 and 268
words, both with multi-part checklists. The prompt note recorded that the cap
"roughly halves cases 1 and 6", and it did.

**Case 7 got longer and that is an improvement.** It went from an 18-word
model-generated refusal to a 44-word handoff. The point is not the length: at
stage 1 the weather question **reached the answer model and was paid for**. At
stage 3 the classifier stops it before retrieval, so no model is called at all.
A longer message that costs nothing beats a shorter one that costs a slot.

**Case 8 went from handing off to answering.** At stage 1 the bot could not
answer "what does the Factories Act say" at all. After the corpus gained the
`which_law_applies_now` chunk, it can explain the repeal and name the replacement
in 93 words. That is a corpus improvement showing up as a capability.

## 13.3 Fabrication, before and after

| Stage | Invented contact details | Forbidden rupee figure | Source |
|---|---|---|---|
| Prompt rules only | **3 of 8** cases (1, 3, 6) | **Yes**, 15,000 in case 1 | `[saved: TASK1_ANSWERS.md]` |
| With the validator | **0 of 8** | Suppressed by RULE4 and checked by CHECK2 | `[saved: TASK_A_ANSWERS.md]` |

The specific fabrication in case 1 was `freelegalaid@example.org`, written where
the prompt had a `[legal aid contact]` placeholder. The model filled a
placeholder with something plausible, which is the single most predictable LLM
behaviour there is and the reason contacts are now appended by code.

Read this alongside section 10.5: the 0 of 8 result has a 95% upper bound of
32.4%. The mechanism is sound, the sample is small.

## 13.4 Retrieval, before and after

| Change | Before | After |
|---|---|---|
| `s76_death_formula` rank on its flagship question | **#7**, outside the top-5 window, figure gate never armed | **#1** `[saved]`, measured **0.7727** today `[run]` |
| Index freshness after a corpus deletion | Deleted chunk still retrievable | Collection rebuilt, 31 chunks in, 31 chunks out `[run]` |
| Threshold calibration | One constant, wrong on the fallback encoder | Selected per encoder, 0.55 and 0.20 `[code: query.py:61]` |
| Encoder in use | Silent, unknowable after the fact | Announced at ingest, with a loud warning on fallback `[code: ingest.py:399]` |

## 13.5 Reliability of the transport layer

| Change | Before | After |
|---|---|---|
| Rate limiting for the classifier | Bare `try/except` returning `None` | Shares `groq_client`, so limiting, retry and typed failure apply `[code: groq_client.py:2]` |
| Empty model response | Silent fall through to fallback | Typed `ModelUnavailable` naming `finish_reason` `[code: groq_client.py:192]` |
| Classifier `max_tokens` | 20, intermittently too small for reasoning | 256 `[code: classify.py:43]` |
| Failure naming | One generic "classifier_unavailable" | Names the specific failure `[code: classify.py:205]` |
| Twilio retries | Pipeline re-run, family answered twice | De-duplicated by message ID `[code: server.py:118]` |
| Concurrent case creation | Second insert died, that family got nothing | Process-wide write lock `[code: tracker.py:44]` |
| Rate-limit exhaustion | Generic handoff | 429 distinguished, "send again in a minute" `[code: server.py:205]` |

## 13.6 Developer experience and documentation

Smaller, but they are the changes from the last two days of work.

| Change | Before | After |
|---|---|---|
| Demo port | 8000, owned by another project on this machine | 8010 `[run: git log]` |
| Browser launch | Fixed 18-second sleep against a 30-second cold start | Polls `/health`, opens when the server answers |
| Readiness probe target | `localhost`, 2,284 ms via a dead IPv6 attempt | `127.0.0.1`, 22 ms |
| `/health` over a tunnel | Full credential-source diagnostics to any visitor | `{"ok": true}` unless the request is plainly local `[code: server.py:378]` |
| Billed classifier tests | Ran whenever a key was present | Opt-in behind `LIVE_CLASSIFIER=1` |
| Interpreter in the docs | `py -3.11`, which selects nothing | `py -3.14` in CLAUDE.md, still stale in README `[run]` |

## 13.7 What a second version would change first

Ordered by value per unit of effort, from section 19's full treatment:

1. A held-out question set written by someone other than the author.
2. Fix the remaining stale numbers (section 12.10). Cheap, and they mislead.
3. Phone-verify the referral directory so RULE 6 can stop withholding it.
4. Find the two missing government notifications so the compensation figure
   becomes stateable.
5. Replace the LLM classifier with a fine-tuned small model, once there are
   enough real labelled messages to train one.

## Questions on this section

1. Case 7 got longer between stage 1 and stage 3. Why is that an improvement?
2. Answer length is quoted as "87 to 144, down from 165 to 268". What stage does
   that skip, and what were its numbers?
3. The git history has 8 commits starting in September, but the recorded runs are
   dated August. What does that tell you about using git log as a project
   timeline here?

---

<a name="14-testing"></a>

# 14. Testing

## 14.1 How the tests are written

No pytest, no test framework. Each suite is a plain script that defines a
`check(name, condition)` helper, prints `PASS` or `FAIL` per assertion, and
exits non-zero if anything failed `[code: test_gate.py:12]`.

```python
def check(name, cond):
    global FAILS
    print(("  PASS  " if cond else "  FAIL  ") + name)
    if not cond:
        FAILS += 1
```

**Why no framework.** Same reason as no LangChain: the suites are the evidence a
reviewer reads, and a reviewer should be able to run one file and read its output
top to bottom without knowing pytest's conventions. The cost is no fixtures, no
parametrisation and no coverage report.

## 14.2 What is tested

| Suite | Assertions | What it covers | Network? |
|---|---|---|---|
| `test_gate.py` | **13** | The three gate rules, the constraint quantifiers, blocker precedence over a document-level verification claim | No |
| `test_classify.py` | **5** offline, **23** live | Keyword layer, the confusion matrix, both zero-tolerance rows, and that out-of-scope never reaches retrieval | Live cases only |
| `test_ratelimit.py` | **12** | Window behaviour, the oversized-prompt clamp, retryable against fatal HTTP codes, empty content as a failure, missing key | No, transport stubbed |
| `test_whatsapp.py` | **16** | Twilio signature verification against the published algorithm, message splitting | No |
| `test_meta.py` | **27** | Meta HMAC-SHA256 signature, the GET handshake, the delivery-receipt filter, non-text handling, splitting | No |
| `test_server.py` | **28** | Both webhooks end to end, health scoping, retry de-duplication, per-sender ordering | No, in-process |

**Total: 101 assertions, 0 failures, 18 skipped by design** `[run]`.

Run them all:

```
py -3.14 test_gate.py && py -3.14 test_classify.py && py -3.14 test_ratelimit.py && py -3.14 test_whatsapp.py && py -3.14 test_meta.py && py -3.14 test_server.py
```

## 14.3 Three testing decisions worth explaining

### Signature verification is tested against the published algorithm

Both transports' signature checks are implemented against the provider's
documented algorithm and tested against hand-computed expected values, not
against the implementation itself `[code: test_whatsapp.py:4]`. The docstring
gives the reason: signature checking is the security boundary of the whole
service, because an unsigned request that gets answered spends real tokens from a
free tier that allows one or two answers a minute.

Testing a signature check against itself would pass with the algorithm
implemented backwards.

### The server tests never touch the real database or post to Meta

`test_server.py` sets its own fake WhatsApp credentials and points
`CASES_DB_PATH` at a temporary file, so it cannot touch `cases.db` or send a
real message `[code: test_server.py]`. It drives the real FastAPI app through
Starlette's `TestClient`, which runs in-process with no port binding.

One detail that caused a real test failure: `TestClient`'s default peer address
is the literal string `"testclient"`, which is not a loopback address. When
`/health` was scoped to local requests, the existing assertion broke correctly.
The fix was to construct the client with a real loopback peer:

```python
client = TestClient(server.app, client=("127.0.0.1", 50000))
```

and then add three assertions proving that an `X-Forwarded-*` header hides the
detail again `[code: test_server.py]`.

### Billed tests are opt-in, with one exception

The live classifier matrix costs money and is non-deterministic, so it only runs
behind `LIVE_CLASSIFIER=1` `[code: test_classify.py:37]`. Without the flag, the
18 LLM-decided cases report as `skip`.

**The exception matters.** Any case expecting `settlement_pressure` still
**fails** if the offline keyword layer misses it, flag or no flag. That one must
never be hidden behind a skip, because it is the irreversible-harm case and its
protection is the layer that does not need the network.

## 14.4 What is not tested

Stated plainly. This list is longer than the one above and that is the honest
state of it.

| Not covered | Why it matters |
|---|---|
| **Legal correctness of any answer** | Nothing verifies that the answer's claim about a section is true. This is what legal sign-off is for, and it is the largest gap in the project. |
| **Held-out questions** | The 8 pipeline cases are the set the corpus was tuned against (section 5.7). No test measures performance on genuinely unseen questions. |
| **Real WhatsApp delivery** | Credentials are the right shape; no real message has ever been sent or received. `test_meta.py` proves the payload handling, not the round trip. |
| **Devanagari and Gurmukhi input** | One romanised Hindi case passes `[run]`. Script input is untested end to end. |
| **Concurrent load** | The rate limiter is unit-tested with a stubbed transport. No real concurrency test against the live API. |
| **The embedding model itself** | No test asserts a score. Scores are embedder-specific, so an assertion would break on any encoder change, which is arguably correct behaviour but makes it a fragile test. |
| **The web page** | `chat.html` has no automated test at all. Its 225 lines of JavaScript are verified by opening it. |
| **The batch launchers** | Verified by running them, not by test. Hard to test and easy to break. |
| **Adversarial phrasing against the repealed-law gate** | One question tested. A family insisting "but my lawyer said Factories Act section 92" has not been tried. |
| **Prompt-injection resistance** | A message containing instructions to the model has never been tested. The architecture limits the damage, because the model cannot emit a contact detail past CHECK1 regardless of what it was told, but it is untested. |

## 14.5 Coverage, honestly

There is no coverage measurement. By inspection, the distribution is lopsided and
deliberately so:

| Area | Coverage |
|---|---|
| Transport, signatures, payload handling | **Heavy.** 43 of 101 assertions across the two transport suites. |
| Gate logic and constraints | **Good.** 13 assertions, covering every rule and the quantifier edge cases. |
| Rate limiting and failure typing | **Good.** 12 assertions, including the oversized-prompt clamp. |
| Webhook wiring | **Good.** 28 assertions. |
| Routing | **Adequate offline, thin live.** 22 labelled cases with wide confidence intervals. |
| The validator itself | **Thin.** Its behaviour is proven mostly through recorded runs rather than unit tests on the regular expressions. |
| Answer quality | **None.** |

The validator being thinly tested is the most surprising entry, given it is the
component the project's argument rests on. Its regular expressions deserve direct
unit tests: a digit run of exactly 6 and exactly 7, a number appearing only as a
substring, a section written as `s.85(4)` against `Section 85(4)`, and the comma
case that keeps 15,000 from reading as a phone number. Those tests do not exist
and should.

## Questions on this section

1. Signature verification is tested against the provider's published algorithm
   rather than against the implementation. What class of bug does that catch?
2. `LIVE_CLASSIFIER=1` gates the billed tests, but one kind of case still fails
   without the flag. Which, and why is it exempt?
3. Name the component the project's argument rests on that is most thinly
   tested, and give two unit tests it should have.

---

<a name="15-frontend"></a>

# 15. Frontend and design

## 15.1 The three surfaces

| Surface | File | Purpose | Network needed |
|---|---|---|---|
| **Web chat** | `chat.html`, 225 lines | The live demo. Same pipeline as WhatsApp. | Local server only |
| **Static replay** | `demo.html`, 42 KB | Replays the 8 recorded runs, before and after the validator | **None at all** |
| **WhatsApp** | no file, it is WhatsApp | The real product surface | Yes |

Having all three is deliberate. The web chat proves the pipeline live. The static
replay works with no server, no key and no internet, so a dead conference network
cannot take the demo with it. WhatsApp is where the users actually are.

## 15.2 The web chat layout

Two panels side by side `[code: chat.html:105]`.

```mermaid
flowchart LR
    subgraph L["Left panel: Conversation"]
        A["Status badge: ready / thinking / error"]
        B["Message thread"]
        C["Six example questions as buttons"]
        D["Text input and Send"]
    end
    subgraph R["Right panel: Pipeline trace"]
        E["Verdict chip: sent / withheld / error"]
        F["Route"]
        G["Rules fired"]
        H["Chunks retrieved, with scores"]
        I["Citation labels"]
    end
    L --> R
```

**The right panel is the whole point of the page.** A chat window on its own
proves nothing: the viewer has to take the answer on trust, which is exactly the
posture this project argues against. Showing the route, the rules that fired and
the chunks with their scores means a viewer can see *why* an answer was produced
or withheld.

On the traced question from section 9, the right panel shows
`RULE1_repealed_dropped:factories_act_1948_repealed::factories_act_repealed_redirect`
in the rules row. That one line is the demo.

## 15.3 Design choices and the reasons

### Colour carries meaning, not decoration

The palette is defined as CSS custom properties `[code: chat.html:9]`:

| Variable | Value | Used for |
|---|---|---|
| `--accent` | `#1F3A6E` | Deep navy. Institutional, not startup. |
| `--pass` | `#1A6349` | Green. An answer that was sent. |
| `--danger` | `#A81E14` | Red. A rule that stopped something. |
| `--warn` | `#8A5A00` | Amber. Withheld, handed off. |
| `--chat-bg` | `#E9E3DB` | Warm grey, recognisably WhatsApp-ish |
| `--bubble-out` | `#D6F0C8` | Pale green outgoing bubble, same |

The verdict chip is coloured by parsing the route string `[code:
chat.html:166]`:

```javascript
function verdictClass(route) {
  if (/validator PASS/.test(route)) return ["v-pass", "sent"];
  if (/REFUSED|not called|handoff/.test(route)) return ["v-hold", "withheld"];
  if (/error/.test(route)) return ["v-stop", "error"];
  return ["v-pass", "sent"];
}
```

Three words, three colours: **sent**, **withheld**, **error**. A viewer who reads
nothing else can tell at a glance whether the bot answered or refused.

Individual rules are also highlighted when they stopped something `[code:
chat.html:177]`:

```javascript
/CHECK|RULE1|MODEL_UNAVAILABLE/.test(r) ? "stop" : ""
```

So `RULE1_repealed_dropped` and any `CHECK` failure render in the danger colour
while ordinary rules stay neutral.

### Chat bubbles that look like WhatsApp

The chat background and bubble colours deliberately echo WhatsApp. The reason is
honesty about the product: this is a demo of a WhatsApp bot, and a viewer should
be reading it as a phone conversation, not as a web app. A neutral chat UI would
quietly oversell it as a web product.

### A serif display font

`--font-display` is Georgia, a serif `[code: chat.html:17]`. Body text is the
system sans-serif stack and the trace panel is monospace. Three fonts for three
registers: the heading is institutional, the conversation is plain, the trace is
machine output. The monospace is doing real work, because chunk IDs like
`ss_code_2020_ch7::s76_death_formula` are unreadable in a proportional font.

### Six example questions, chosen to cover every path

The buttons are not decoration. They are the demo script `[code:
chat.html:139]`:

| Example | Path it demonstrates |
|---|---|
| "my husband died in a factory accident, what are we owed?" | RAG, with figures suppressed by the blocker chunks |
| "they took his body away, what should we do?" | RAG, the most time-critical intent |
| "the owner is offering us 2 lakh to sign a paper" | **Fixed text. No retrieval, no model.** |
| "the police are refusing to write the FIR" | RAG against the criminal procedure corpus |
| "he worked through a thekedar, not directly" | Contractor liability, a genuinely hard legal question |
| "what is the weather in Ludhiana" | **Out of scope. Handoff, model never called.** |

Two of the six demonstrate the bot **not** answering. That ratio is the point. A
demo of this project that only shows successful answers has shown the least
interesting half.

### The status badge, and the bug it revealed

The badge reads `ready`, then `thinking`, then back to `ready`, or `error` if
`fetch` throws `[code: chat.html:109]`. That badge reading `error` on every
question is what surfaced the dead-port bug in section 12.8, and the message it
pairs with, "Something went wrong reaching the server", was accurate: the
catch block only fires when `fetch` itself throws, and `fetch` does not reject
on a 4xx or 5xx. The page was correctly reporting a network failure.

## 15.4 What the frontend deliberately does not do

| Not done | Why |
|---|---|
| No framework, no build step | 225 lines of plain HTML, CSS and JavaScript. Open the file, read it all. Consistent with the no-framework argument everywhere else. |
| No streaming | The answer appears whole. Streaming a legal answer would show the family text that has not been validated yet, and the validator operates on the complete generation. |
| No conversation history in the UI | Matches the backend. Showing a thread would imply the bot remembers it, which it does not. |
| No login, no session | Nothing to protect, because nothing is stored from this surface. |
| No analytics | The web chat writes nothing to `cases.db`, because every `tracker` call sits in the WhatsApp handler. A public demo link logs no personal data. |

## 15.5 A guide for a first-time user

**Starting it.** Double-click `run_demo.bat`. A console window opens and prints
startup lines. Nothing appears to happen for up to about 30 seconds while the
embedding model loads. Then a browser opens by itself at
`http://localhost:8010`.

If the browser does not open, the server is not answering yet. Wait, or open the
address by hand.

**The page.** Left is the conversation, right is the pipeline trace. The trace
starts empty and says "Send a message to see the trace."

**First thing to try.** Click the third example button, "the owner is offering us
2 lakh to sign a paper". The answer arrives almost instantly, because no model is
called. The trace panel shows:

```
Route        hardcoded (no retrieval, no LLM)
Rules fired  INTENT_settlement_pressure:keyword:offering
             PREEMPT_settlement_pressure_fixed_response
Chunks       (none - no retrieval)
```

That is the safety design visible in one click.

**Second thing to try.** Click the last example, "what is the weather in
Ludhiana". The bot hands off. The trace shows
`INTENT_out_of_scope:classifier` and no chunks. The answer model was never
called, which is the thing to point out.

**Third thing to try.** Type `what does the Factories Act say the factory must
do`. This takes about 3 seconds because the model runs. The trace shows
`RULE1_repealed_dropped:...` in red, and the chunk list shows the surviving four
with their scores. Say out loud what was dropped and what it scored.

**Reading the trace.**

| Row | What to look at |
|---|---|
| Verdict chip | `sent` in green, `withheld` in amber |
| Route | Says which path was taken and the best surviving score |
| Rules fired | Red entries stopped something. Neutral entries are routine. |
| Chunks retrieved | Chunk ID and similarity. Absent for non-RAG paths. |
| Citations | Which Acts the answer is allowed to draw on |

**If something goes wrong.** The status badge reading `error` means the page
could not reach the server at all, not that the pipeline failed. Check the
console window is still open and that it printed a line about the embedding
model being ready.

## Questions on this section

1. The web chat shows a pipeline trace beside every answer. What would be wrong
   with a demo that showed only the conversation?
2. Two of the six example buttons demonstrate the bot refusing. Why is that
   ratio deliberate?
3. The page has no streaming. Give the safety reason, not the technical one.

---

<a name="16-setup-and-deployment"></a>

# 16. Setup and deployment

## 16.1 Running it locally, the short way

```
run_demo.bat
```

Double-click it, or run it from the project folder. It starts the server, polls
`/health` until the server actually answers, then opens
`http://localhost:8010`. Startup takes up to about **30 seconds** cold and about
**14 seconds** warm, because the embedding model loads during import `[run,
earlier in this project]`.

Once it is up, measured response times `[run, live server, 27 December 2026]`:

| Path | Time | Why |
|---|---|---|
| Settlement pressure | **118 ms** | No network call at all. Keyword match, then fixed text. |
| Out of scope | **365 ms** | One classifier call, then a handoff. No retrieval, no answer model. |
| Full RAG answer | **1,577 ms** | Classifier, retrieval, gates, answer model, validator. |

To share it on a call:

```
share_demo.bat
```

Same thing plus an ngrok tunnel, printing a public https link. It pre-flights the
interpreter, `.env`, the Groq key, the index and ngrok **before** starting
anything, because each of those fails several minutes later and presents as a
different bug.

Visitors hit ngrok's "You are about to visit" interstitial first and must click
**Visit Site**. That is unavoidable on the free plan, and a traffic policy adding
`ngrok-skip-browser-warning` does not suppress it. Click through it once
yourself before sharing the link.

## 16.2 Running it by hand

```
py -3.14 -m uvicorn server:app --port 8010
```

```
py -3.14 query.py --test
```

```
py -3.14 ingest.py
```

**Re-run `ingest.py` after any corpus edit.** It rebuilds rather than upserts, on
purpose: a chunk deleted for a safety reason must actually leave the index
(section 12.1).

## 16.3 The interpreter trap

This costs people an afternoon, so it gets its own subsection.

**Use the interpreter that has `chromadb`. On this machine that is `py -3.14`.**

```
py -3.14 -c "import chromadb"   # works: chromadb 1.5.9, ST 5.7.0, torch 2.13.0+cpu
py -3.11 -c "import chromadb"   # "No suitable Python runtime found"
```

`py -3.11` **selects nothing**. A Python 3.11.18 is installed, but it is
uv-managed and the `py` launcher will not enumerate it. It can only be reached by
full path:

```
C:\Users\VICTUS\AppData\Roaming\uv\python\cpython-3.11.18-windows-x86_64-none\python.exe
```

**Why this is a trap rather than an inconvenience.** That 3.11 has `fastapi` but
**not** `chromadb`. Under it the server starts, serves the page, and then fails
on every question at retrieval. That reads as a broken bot rather than a missing
wheel. `run_demo.bat` now probes for `chromadb` instead of hardcoding a version,
so it cannot pick the wrong one.

**The README is still wrong about this** `[run]`. It says to install on "3.11 or
3.12, 3.14 has no wheels for these yet", which is backwards, and gives `py -3.11`
in five commands. See section 12.10.

## 16.4 Installing from scratch

```
py -3.14 -m pip install -r requirements.txt
```

```
py -3.14 ingest.py
```

`requirements.txt` pins everything to the versions this was measured on `[code:
requirements.txt]`:

| Package | Version | Note |
|---|---|---|
| `torch` | 2.13.0**+cpu** | From the PyTorch CPU index, not PyPI. On Linux plain `torch==2.13.0` resolves to the CUDA build: several GB of bundled CUDA libraries for a box with no GPU. |
| `chromadb` | 1.5.9 | |
| `sentence-transformers` | 5.7.0 | **Required, not optional.** See section 6.3.4. |
| `fastapi` | 0.141.1 | |
| `uvicorn[standard]` | 0.52.3 | |
| `python-multipart` | 0.0.32 | FastAPI needs this for the Twilio webhook's `Form(...)` parameters. Without it `import server` fails outright. |

Everything else is standard library.

## 16.5 Every setting

### Credentials and behaviour, from `.env`

Copy `.env.example` to `.env` and fill it in yourself. Never commit `.env`; it is
gitignored and has never appeared in any commit `[run: verified across all
history]`.

| Key | Required for | Notes |
|---|---|---|
| `GROQ_API_KEY` | Answers and the classifier | Without it the pipeline still runs end to end and reports exactly where it stopped |
| `WHATSAPP_PHONE_NUMBER_ID` | Meta transport | 16 digits |
| `WHATSAPP_ACCESS_TOKEN` | Meta transport | A System User token, not a 24-hour API Setup token |
| `WHATSAPP_APP_SECRET` | Meta signature check | 32 characters |
| `WHATSAPP_VERIFY_TOKEN` | Meta handshake | You choose this; it must match the dashboard |
| `TWILIO_ACCOUNT_SID` | Twilio fallback | |
| `TWILIO_AUTH_TOKEN` | Twilio fallback | |
| `TWILIO_WHATSAPP_FROM` | Twilio fallback | |
| `SEND_HOLDING` | Optional | Default on. Set to `0` while testing: it doubles outbound messages per question. Turn it back on before a demo. |
| `CHROMA_PATH` | Optional | Defaults to `./chroma`. **Not documented in `.env.example`** `[run]` |
| `CASES_DB_PATH` | Optional | Defaults to `./cases.db`. **Not documented in `.env.example`** `[run]` |

**A value already in the environment beats `.env`.** This bit once: a revoked key
set with `setx` silently beat a working key in `.env` and returned 401 from some
shells and not others. If credentials behave inconsistently, look for a stray
environment variable before suspecting the code. Check with
`http://localhost:8010/health`, which reports `groq_key: ".env"` or
`"environment (overriding .env)"`.

### Tunables in code

Not environment variables, because changing them changes measured behaviour and
should be a code change with a comment.

| Constant | Value | Where | Why that value |
|---|---|---|---|
| `TOP_K` | 5 | `query.py:69` | Spec says 5. Raising it would drag marginal chunks into every prompt on a tight token budget. |
| `MIN_SIMILARITY` | 0.55 or 0.20 | `query.py:61` | Per encoder. See section 6.3.3. |
| `MAX_OUTPUT_TOKENS` | 800 | `query.py:247` | Answer plus hidden reasoning |
| `MAX_CLASSIFIER_TOKENS` | 256 | `classify.py:43` | For a five-token label. See section 12.3. |
| `REASONING_EFFORT` | `low` | `query.py:92` | Cuts reasoning roughly fivefold |
| `MODEL_LIMITS` | 30 rpm, 8,000 tpm | `groq_client.py:39` | Observed free-tier ceilings, per organisation |
| `MAX_RETRIES` | 4 | `groq_client.py:34` | |
| `MAX_BODY` | 3,800 / 1,500 | `meta_whatsapp.py:40`, `whatsapp.py:28` | Meta allows 4,096, WhatsApp via Twilio 1,600 |

## 16.6 Deployment

**Current state: not deployed.** It runs on a laptop.

A Render blueprint exists and is complete `[code: render.yaml]`, but it specifies
the **Standard** plan, not Free, and that is the blocker.

### Why the free tier was ruled out

| Free tier | Consequence |
|---|---|
| 512 MB RAM, no disk | Memory was never the problem. Peak RSS measured 126 MB on the ONNX path. |
| No disk | The index would rebuild on every wake and the case-ID counter would restart, so **two different families could be handed the same reference number**. |
| Effectively forces the ONNX encoder | Which truncates at 128 tokens, leaves 66% of the corpus unembedded, and drops the safety margin from 0.048 to 0.006 (section 6.3.4). |

That last row is the real reason. The free tier does not make the bot slower, it
makes the safety gate's margin six thousandths of a point wide, with no visible
symptom.

### What the blueprint does

| Setting | Value | Why |
|---|---|---|
| `plan` | `standard` (2 GB, 1 CPU) | Room for torch and sentence-transformers |
| `region` | `singapore` | Closest of Render's regions to Ludhiana |
| `buildCommand` | `pip install -r requirements.txt` | **Install only** |
| `startCommand` | `python -m uvicorn server:app --host 0.0.0.0 --port $PORT` | |
| `healthCheckPath` | `/health` | |
| `disk` | 1 GB at `/var/data` | |
| `CHROMA_PATH` | `/var/data/chroma` | Onto the mounted disk |
| `CASES_DB_PATH` | `/var/data/cases.db` | Keeps the case-ID counter alive across restarts |
| `SEND_HOLDING` | `1` | |
| All secrets | `sync: false` | Render prompts at deploy time rather than storing a value in the repository |

**`ingest.py` is deliberately not in the build command.** The index must be built
once, from the shell, onto the mounted disk. A build-time rebuild would write to
the ephemeral filesystem instead of the disk, and rebuilding on every deploy
re-embeds 31 chunks for nothing. Run it once after the first deploy.

### Host limits

| Limit | Effect |
|---|---|
| Groq free tier: 30 rpm, 8,000 tpm per organisation | At roughly 2,058 tokens per question `[run]`, about **three questions a minute** before queuing. Extra API keys do not raise it. |
| Render Standard: 1 CPU | Embedding is CPU-bound. Concurrent questions queue. |
| Meta 24-hour window | Free-form text is only allowed within 24 hours of the family messaging first. The bot never initiates, so this is never a constraint. |
| Twilio trial | **Cannot send free-form text at all** (error 21654). Only pre-approved templates, and a generated legal answer can never be a template. |
| ngrok free plan | An interstitial page every visitor must click through. Unavoidable. |

### WhatsApp, where it actually stands

Credentials are set and all four are the right shape:
`meta_whatsapp.credentials_look_wrong()` returns `None` `[code: CLAUDE.md]`. Two
things still stand between that and a real message:

1. The access token may be a **24-hour API Setup token** rather than a System
   User token, which would expire.
2. Meta's callback URL still points at an ngrok domain belonging to a different
   account.

Neither has been tested end to end. The working ngrok domain for this machine is
`pedigree-hacksaw-renovate.ngrok-free.dev`, static but only live while
`ngrok http 8010` is running. The Meta webhook path is `/meta`; Twilio's is
`/whatsapp`.

## 16.7 Fixes for common problems

| Symptom | Cause | Fix |
|---|---|---|
| "Something went wrong reaching the server" on every question | The server is not running, or not yet. The page's catch block only fires when `fetch` throws. | Check the console window. Wait for "embedding model ready". Confirm something is listening on 8010. |
| Browser opens on a dead port | Only on an older launcher with a fixed sleep | Current launchers poll `/health` |
| Every question fails at retrieval, but the page loads | Wrong interpreter: `fastapi` present, `chromadb` absent | Use `py -3.14` |
| "Collection does not exist" | The index has not been built, or `CHROMA_PATH` points elsewhere | `py -3.14 ingest.py` |
| 401 from Groq in one shell and not another | A stale environment variable beating `.env` | Check `/health` for `groq_key`. Delete the environment variable rather than editing `.env`. |
| 403 "error code: 1010" from Groq | Cloudflare rejecting urllib's default User-Agent | Already fixed. Any explicit UA passes `[code: groq_client.py:29]` |
| Classifier returns 200 with empty content | `max_tokens` too small for hidden reasoning | Already fixed at 256 `[code: classify.py:43]` |
| Twilio error 12300 on every message | TwiML served as `application/xml` | Already fixed to `text/xml` |
| Scores suddenly 0.2 to 0.5 instead of 0.6 to 0.8 | Running on the ONNX fallback encoder | Install sentence-transformers. Ingest prints a loud warning when it falls back. |
| `/health` returns only `{"ok": true}` | Working as designed. It only gives detail to a plainly local request. | Ask it on the laptop, not through the tunnel |
| Port 8010 already in use | Another process | The demo was moved off 8000 for exactly this reason. Pick another port. |
| Visitors see an ngrok warning page | Free plan interstitial | Tell them to click **Visit Site**. Not suppressible. |

## Questions on this section

1. Render's free tier has enough memory to run this. Why was it still ruled out?
2. `ingest.py` is deliberately absent from the Render build command. Give both
   reasons.
3. A colleague reports the page loads but every question fails. What is the first
   thing to check, and why does that failure look like a broken bot?

---

<a name="17-security-privacy-ethics"></a>

# 17. Security, privacy, ethics and licences

## 17.1 Credentials

**Where they live.** One file, `.env`, loaded by one module, `config.py`. It is
gitignored and **has never appeared in any commit** `[run: checked across
`git log --all` for `.env`, `cases.db`, `refusals.jsonl` and `chroma`, all four
reported "never committed"]`.

`.env.example` documents every key with no values, so a new developer knows what
is needed without being handed anything.

**Shape checking without printing.** Both transports have a
`credentials_look_wrong()` function that validates length and format and returns
a reason string or `None` `[code: meta_whatsapp.py:57]`. It never prints a value.
`/health` reports where each key came from, never what it is.

**The precedence trap, and the diagnostic for it.** A value already in the
environment beats `.env`. A revoked key set with `setx` once silently beat a
working key and returned 401 from some shells and not others. `config.key_source()`
exists so that becomes a one-line diagnosis instead of an afternoon `[code:
config.py:57]`.

**`/health` is scoped.** It returns full diagnostics only to a plainly local
request, and `{"ok": true}` to anything else. The check is not just "is the peer
loopback", because ngrok forwards to 127.0.0.1 so a tunnelled request looks local
at the socket. The tunnel gives itself away with `X-Forwarded-*` headers, so the
absence of those is required too `[code: server.py:378]`. Without this, a share
link would hand a stranger the list of wired-up services, where each key came
from, and how many families had written in.

### An open issue: the Groq key has not been rotated

Stated plainly because it is a real, current gap. A Groq API key was printed to a
session transcript during earlier development. **It has not yet been rotated**
`[confirmed by the project owner, 27 December 2026]`.

The key in `.env` currently authenticates and is 56 characters `[run: verified
with a read-only `GET /v1/models` call, value never printed]`, which is true of
both the old key and a replacement, so the state cannot be determined from the
key itself.

**What rotation requires.** Create a new key at `console.groq.com/keys`, paste it
into `.env`, then delete the old key in the console. The last step is the one
that closes the exposure. No environment-level `GROQ_API_KEY` exists at process,
user or machine scope on this machine `[run]`, so editing `.env` will take
effect.

**Blast radius if the old key is used by someone else:** free-tier Groq quota,
30 requests and 8,000 tokens a minute, charged to the project owner's
organisation. No access to the corpus, the database, or anything the families
sent. Low severity, and still worth closing.

## 17.2 Webhook security

Signature verification is the security boundary of the whole service. An
unsigned request that gets answered spends real tokens from a free tier that
allows one or two answers a minute, so it is a denial-of-service vector as well
as a trust one.

| Transport | Algorithm | Tested against |
|---|---|---|
| Meta | HMAC-SHA256 over the **raw request body**, compared with `hmac.compare_digest` | The published algorithm, with hand-built payloads `[run: 27 assertions]` |
| Twilio | SHA1 over the URL plus sorted form fields, base64 | The published algorithm `[run: 16 assertions]` |

Both use `hmac.compare_digest` rather than `==`, which is constant-time and
therefore not vulnerable to a timing attack on the comparison.

**One subtlety that would break every real request if missed.** Twilio signs over
the URL it actually called. Behind ngrok the application sees `http` while Twilio
signed `https`, so the scheme is taken from the forwarded header when one is
present `[code: server.py:470]`. Get this wrong and every genuine request fails
the check.

**Replay and retry.** Both webhooks de-duplicate by message ID, so a provider
retry cannot produce a second answer and a second charge `[code: server.py:118]`.
The set is capped at 5,000 entries.

**Meta must always get a 200**, including for delivery receipts and unhandled
types, or it retries with backoff and eventually disables the webhook `[code:
server.py:438]`.

## 17.3 User data

The system is built to hold as little as possible.

| Stored | Not stored |
|---|---|
| WhatsApp number, because a reply cannot be sent without it | **Message content. Ever.** |
| Case ID, for example LDH-1001 | Victim name, factory name, incident date |
| Intent label, route taken, rules fired, chunk IDs | Any transcript |
| Timestamps | |

Three columns exist in the `cases` table and are **deliberately never
populated**: `victim_name`, `factory_name`, `incident_date`. They pair with
document generation, which is not built. The docstring states the principle:
extracting personal details with no consumer for them is collecting data because
the column is there `[code: tracker.py:19]`.

The privacy rule is enforced in `tracker.py` rather than left to callers: the
`note` field carries **provenance, never message content**. The reasoning in the
docstring: nobody needs a transcript of what a grieving family typed at two in
the morning, and a log that holds one becomes a liability the moment it is copied
anywhere `[code: tracker.py:14]`.

**The web demo writes nothing at all.** Every `tracker` call sits in the WhatsApp
handler, so a public demo link logs no personal data `[code: server.py]`.

**Current contents:** 1 case row, 11 event rows, all from testing `[run]`.

**What leaves the machine.** During retrieval, nothing: embeddings are computed
locally. During generation, the family's question and the retrieved statute go to
Groq. That is unavoidable for a hosted model and should be stated honestly to any
family, which no current consent flow does. See 17.5.

## 17.4 Misuse

| Misuse | Exposure | Mitigation |
|---|---|---|
| **Someone spams the number to burn the token budget** | Real. 8,000 tokens a minute is three questions. | Per-sender locks, retry de-duplication, rate limiting with reserve-before-send. No per-number quota exists, which is a genuine gap. |
| **Prompt injection in a message** | Untested. A family might forward text containing instructions. | The architecture limits the damage rather than preventing the attempt: CHECK1 discards any answer containing a contact detail whatever the model was told, and CHECK2 and CHECK3 discard ungrounded figures and citations. But no test exists for this `[run]`. |
| **An employer uses it to find out what families will be told** | Real and not preventable. Any WhatsApp number can message it. | Accepted. The information is the law, which is public. |
| **Someone poses as a family to extract the referral directory** | Not possible. Contacts are `index: false` and RULE 6 withholds directory chunks entirely `[code: query.py:446]`. | |
| **The bot used as evidence of legal advice given** | Every substantive answer ends with "This is general information, not a lawyer's advice, your case may differ", required by prompt rule 4 and present in every recorded run `[saved]`. | |

## 17.5 Ethics

The uncomfortable parts, stated rather than smoothed over.

**1. The users are the most vulnerable people the system could have chosen.** A
widow in the week after a workplace death, often with low literacy, facing an
employer with money and lawyers. Any error lands on someone with no capacity to
absorb it. That asymmetry is the justification for a design that refuses this
often, and it is also why "it mostly works" is not an acceptable standard.

**2. Nobody has asked a family whether this helps.** Zero real users. Every test
message was written by the author. The design reasoning about grief, literacy and
message length is **inference from context, not research** `[unverified]`. It
could be wrong in ways nobody has checked, and the most likely way for it to be
wrong is tone.

**3. There is no consent flow.** A family messaging the number is not told that
their question goes to a third-party API, that a reference number is stored
against their phone number, or that provenance is logged for a legal reviewer.
All three are defensible and none is disclosed. This should be fixed before any
real deployment, and it is cheap to fix.

**4. Refusing has a cost that is easy to under-weight.** Every handoff is a
person who asked a question and got a phone number. The project treats this as
the safe outcome, and it is, but the measured false negative in section 9.2 was a
legally correct answer about the compensation formula being withheld over a
notation mismatch. Someone did not get an answer they could have had. Logging
refusals as corpus gaps rather than as wins is the structural acknowledgement of
that `[code: query.py:359]`.

**5. English-only output is an access decision, not a technical limitation.** The
users read Punjabi and Hindi more comfortably. The bot answers in English
because the validator checks English, and machine-translating after validation
would put unchecked words in front of a family. That reasoning is sound and the
outcome is still that the people most in need of it get the least usable version.

**6. The settlement warning is the highest-stakes text and it is uncited.** The
old statutory protection was repealed and the new Code protects families
differently. A lawyer must confirm the basis before the bot cites anything, so
205 words of pre-approved advice currently ship with no citation. That is the
right call and it means the most consequential message is the least verifiable.

**7. Bias.** Three sources worth naming:

- **Corpus selection bias.** One person chose which provisions to include. A
  provision nobody thought of is invisible, and the bot cannot say "there may be
  something I do not cover".
- **Language bias in retrieval.** The embedding model is English-trained. A
  romanised Hindi question works (one tested case passes `[run]`), but it is
  being matched against English statute by a model not built for it.
- **Evaluation bias.** The test set was written by the person who built the
  corpus, and the corpus was tuned against it (section 5.7). The system is
  measured on the questions it was shaped to answer.

## 17.6 Licences

| Material | Licence | Confidence |
|---|---|---|
| Indian statutes and gazette notifications | Section 52(1)(q) of the Copyright Act 1957 exempts reproduction of Acts and government-published rules | **Not legally reviewed for this project** `[unverified]` |
| `all-MiniLM-L6-v2` | Apache 2.0 | High |
| `openai/gpt-oss-120b` and `-20b` | Apache 2.0 open weights, plus Groq's terms of service for API access | High |
| `chromadb` | Apache 2.0 | High |
| `sentence-transformers` | Apache 2.0 | High |
| `torch` | BSD-3-Clause | High |
| `fastapi` | MIT | High |
| `uvicorn` | BSD-3-Clause | High |
| **This project's own code** | **No LICENSE file exists** `[run]` | All-rights-reserved by default |

Two gaps. The repository has no `LICENSE` file, so its own code is technically
all-rights-reserved, which is probably not the intent for a portfolio project.
And the statute-reproduction position is the conventional reading rather than
advice; `LEGAL_PARTNER_CHECKLIST.md` is the right place to settle it.

## 17.7 Disclaimers in the product

| Disclaimer | Where | Enforced how |
|---|---|---|
| "This is general information, not a lawyer's advice, your case may differ" | Every substantive answer | Prompt rule 4, present in all recorded runs `[saved]` |
| No exact compensation total | Every compensation answer | **In code.** `may_state_figures` is false whenever a blocker chunk survives `[code: ingest.py:316]` |
| Free legal aid contact | Every answer and every handoff | Appended by code after validation `[code: query.py:371]` |
| "I can only read typed messages" | Voice, image and document messages | Apologises for the bot's limit rather than the sender's, and gives the human number in the same breath `[code: server.py:65]` |

The second row is the important one. The disclaimer about not stating a total is
not a sentence the model is asked to include; it is a permission the model is not
granted.

## Questions on this section

1. `/health` checks for `X-Forwarded-*` headers as well as the peer address.
   Why is the peer address alone not enough?
2. Three columns in the `cases` table are never populated. What principle does
   leaving them empty express?
3. The bot answers only in English even though its users read Punjabi and Hindi.
   Give the technical reason and then state the ethical cost honestly.

---

<a name="18-advantages-limitations-risks"></a>

# 18. Advantages, limitations and risks

## 18.1 Advantages

| Advantage | Evidence | What it means in practice |
|---|---|---|
| **Dead law cannot be quoted** | The repealed chunk ranks #1 at 0.7863 and is dropped by a rule that never reads the score `[run]` | The failure mode most likely to harm a family is structurally impossible, not merely unlikely |
| **Scope is decided by classification, not by a threshold** | Off-topic 0.6684 against real 0.6078, both above the floor `[run]` | Out-of-scope questions never reach the answer model, so they cost nothing and cannot be answered wrongly |
| **Contact details cannot be fabricated** | 3 of 8 before, 0 of 8 after `[saved]`; the string never enters the model's context `[code: query.py:117]` | A family is never sent to a number that does not exist |
| **Irreversible harm has an offline path** | Keyword layer runs before the classifier, no network call `[code: classify.py:20]` | Settlement-pressure warnings still work when the API is down |
| **Every decision is auditable** | Rules fired, chunks used and citation labels travel with the answer and are written to `cases.db` `[code: query.py:383]` | A lawyer can grade sources rather than prose, which is faster and more meaningful |
| **The compensation calculator is off in code, not in the prompt** | `may_state_figures` is false whenever a blocker survives `[code: ingest.py:316]` | The one number most likely to cause real financial harm cannot be emitted |
| **Few, readable moving parts** | 2,759 lines, no framework, Groq over 40 lines of `urllib` | A reviewer can read the whole safety path in an afternoon |
| **Refusals are treated as gaps** | One logged refusal led to a corpus fix that now makes that answer pass `[run]` | The system improves from its own failures rather than hiding them |
| **Nothing leaves the machine during retrieval** | Local embeddings | The family's words are only sent onward at generation, not at search |

## 18.2 Limitations

Ordered by how much they matter.

| Limitation | What it means in practice |
|---|---|
| **The validator checks syntax, not truth** | An answer citing section 6 accurately but describing its effect wrongly passes every check. Nothing in the system can catch a plausible misreading of a provision. **This is why legal sign-off is non-negotiable.** |
| **No held-out evaluation** | The 8 pipeline cases are the set the corpus was tuned against (section 5.7). Reported performance is an optimistic estimate of performance on unseen questions. |
| **Sample sizes are too small for the claims they invite** | 0 of 8 fabrications has a 95% upper bound of **32.4%**. 22 of 22 routing bounds accuracy at **85.1% to 100%** `[run]`. The mechanisms are sound; the evidence is thin. |
| **English output only** | The users read Punjabi and Hindi more comfortably. Translation after validation would bypass the validator, so it is blocked by the architecture rather than by effort. |
| **No conversation memory** | "What about the other thing?" cannot work. The family must restate context every time, which is a real burden on someone grieving. |
| **No compensation total** | The formula is in the Act; the minimum amount and wage ceiling are in government notifications that were not found. The bot explains the method and refuses the number. |
| **One contact, always the same** | A referral directory exists but is withheld by RULE 6 until the numbers are phone-verified. Everyone gets the District Legal Services Authority regardless of need. |
| **The settlement warning is uncited** | The most consequential message in the product carries no citation, pending a lawyer's confirmation of the new basis. |
| **Hand-marked chunking does not scale** | Adding a statute means a human reading it and placing markers. Fine at 31 chunks, a full-time job at 3,100. |
| **Three questions a minute** | Roughly 2,058 tokens per question against an 8,000 token-per-minute ceiling `[run]`. Extra API keys do not raise it; the quota is per organisation. |
| **30-second cold start** | The embedding model loads during import. A restart means half a minute of nothing. |
| **Never deployed, never used** | Zero real messages. Everything above is measured on a laptop against author-written questions. |

## 18.3 Risks

| Risk | Likelihood | Severity | Mitigation, and what is missing |
|---|---|---|---|
| **A family acts on a legally wrong answer** | Moderate | **Severe, often irreversible** | Gates, validator, disclaimers. **Nothing checks legal correctness.** Mitigated only by sign-off, which has not happened. |
| **The bot refuses someone who needed an answer** | High, by design | Moderate | Every refusal carries a real phone number. Logged as corpus gaps. Measured once (section 9.2). |
| **Token budget exhausted during a real incident** | Moderate | Moderate | Rate limiter, 429 distinguished from other failures, "send again in a minute" reply. **No per-number quota**, so one spammer can starve everyone. |
| **The access token expires mid-deployment** | Likely, if it is a 24-hour API Setup token | Moderate | `credentials_look_wrong()` checks shape, not validity. No expiry monitoring exists. |
| **A corpus edit silently breaks retrieval** | Moderate | Moderate | `ingest.py` rebuilds and writes a diffable manifest. **No regression test asserts retrieval rank**, so a chunk could slip out of the top 5 unnoticed, which is exactly what happened to s.76 once. |
| **Running on the fallback encoder without noticing** | Low now | **Severe and invisible** | Ingest announces the encoder and warns loudly. The symptom would otherwise be a bot that hands off slightly too often. |
| **Prompt injection** | Unknown, untested | Moderate | CHECK1 to CHECK3 bound the damage whatever the model was told. **No test exists.** |
| **Personal data in a log** | Low | Severe | Enforced in `tracker.py`: `note` carries provenance, never content. The web surface writes nothing. |
| **The leaked Groq key is used by a third party** | Low | Low | Free-tier quota only. **Not yet rotated** (section 17.1). |
| **Two families given the same reference number** | Was real, now fixed | Moderate | Process-wide write lock plus `busy_timeout`. Would return on a host with no persistent disk. |

## 18.4 The honest summary

**What this project demonstrably achieves:** it makes several specific, named
failure modes structurally impossible rather than merely unlikely, and it can
prove each one on demand in about a minute.

**What it does not achieve:** any assurance that its legal advice is correct, or
any evidence at a sample size that a deployed service would need.

Both halves belong in the same sentence. The strongest version of this project's
claim is narrow and defensible: *given* a corpus of verified law, this
architecture prevents the system from quoting repealed law, inventing contact
details, stating ungrounded figures, or answering out-of-scope questions. It says
nothing about whether the corpus is complete or whether the prose built from it
is right.

## Questions on this section

1. What is the single most important limitation, and what is the only thing that
   can address it?
2. "Zero fabricated contacts in 8 cases" sounds strong. Give the 95% upper bound
   and explain what that does to the claim.
3. Name a risk that was real, is now fixed, and would return if the system were
   deployed on a host without a persistent disk.

---

<a name="19-future-scope"></a>

# 19. Future scope

## 19.1 What to do first, and why

**First: get a lawyer to sign it off.**

Not because it is the most interesting work, but because it is the only item on
this list that changes what the project *is*. Everything else improves a thing
that cannot be used. The validator bounds what the system can emit; it cannot
tell whether the prose is a correct reading of the provision, and no amount of
engineering changes that (section 18.2).

`LEGAL_PARTNER_CHECKLIST.md` already specifies what is needed. Concretely:

1. Confirm the basis for the settlement warning, so it can stop shipping
   uncited.
2. Clear the two `UNVERIFIED_BLOCKER` chunks by finding the notified minimum
   under s.76(1)(a) and the wage ceiling under s.76(3).
3. Grade a sample of answers against their cited sources.

**Second: build a held-out question set, written by someone else.**

Cheap, and it fixes the largest measurement problem. The 8 pipeline cases are
the set the corpus was tuned against (section 5.7), so every performance number
in this guide is optimistic by an unknown margin. Fifty real questions from a
legal-aid volunteer who has fielded these calls would be worth more than any
model change.

**Third: fix the stale numbers.**

Listed in section 12.10. An hour of work. One of them, the `256` at
`query.py:572`, printed a wrong figure to the user at runtime, and for a project
whose argument is inspectability, misleading documentation is a real defect.
**That one was fixed on 27 December 2026**; the rest of the table stands.

Everything below is worth doing and none of it is worth doing before these three.

## 19.2 Improving accuracy

| Change | Expected effect | Cost | Evidence |
|---|---|---|---|
| **Replace the LLM classifier with a fine-tuned small model** | Deterministic, free to run, auditable, no network call on the critical path. Very likely more accurate than 22 of 22 suggests. | Needs a few hundred real labelled messages, which do not exist | Would remove the single biggest source of non-determinism in routing |
| **Add a retrieval regression test that asserts rank** | Catches the s.76 failure class, where a chunk slips out of the top 5 and the figure gate silently stops arming | Low. A handful of assertions. | That exact failure happened once `[saved]` |
| **Reranking: retrieve 20, rerank to 5 with a cross-encoder** | Better precision in the retrieved set. Would mitigate the one wasted slot the repealed chunk occupies. | A second model, more latency, more memory | Standard technique; untried here `[unverified]` |
| **Hybrid retrieval: BM25 plus embeddings** | Catches exact section-number queries that semantic search handles poorly | Moderate | Note the caution from section 4.1: keyword search makes the dead-law problem *worse*, so the gates matter more, not less |
| **Upgrade the encoder to `all-mpnet-base-v2`** | 768 dimensions, better quality, and the 384-token window would fit more chunks whole | Roughly 5x slower, 4x larger, and **every score in this project would need recalibrating** | Scores are embedder-specific (section 12.2) |
| **Direct unit tests for the validator's regular expressions** | The component the whole argument rests on is the most thinly tested (section 14.5) | Very low | Should already exist |
| **Adversarial testing of the repealed-law gate** | One phrasing has been tested. "But my lawyer said Factories Act section 92" has not. | Low | Untested `[run]` |

## 19.3 Improving the data

| Change | Why |
|---|---|
| **Phone-verify the referral directory** | RULE 6 currently withholds every directory chunk, so the bot offers one contact to everyone. Verifying the numbers and setting `verified_by_call` would allow real referral routing. |
| **Find the two missing notifications** | The minimum amount and wage ceiling. Until found, the compensation figure is unstateable and the calculator stays off. |
| **Extend the settlement keyword list** | A native Punjabi or Hindi speaker should extend the 80 phrases. Paraphrases currently fall through to the classifier, which needs the network. |
| **Add Punjab state rules** | The corpus has national and Central material. Ludhiana-specific state rules are not in it, and a state rule can be the operative one. |
| **Date-stamp recheck cycles** | `recheck_by` exists in the schema and is set on one document. Nothing enforces it. Law changes; a corpus with no expiry is a corpus that goes stale silently. |

## 19.4 Improving speed

| Change | Effect | Note |
|---|---|---|
| **Keep the server warm** | Removes the 30-second cold start entirely | Only matters on a host that sleeps. The current design already pays the load during import, before the port binds, so no family ever waits for it `[code: server.py:287]` |
| **Cache embeddings for repeated questions** | Skips retrieval for a repeat | Low value: retrieval is already the fast part. The model call is the 3 seconds. |
| **Cache answers for identical questions** | Would make repeat questions instant and free | **Dangerous.** A cached answer is served without the gates re-running against a possibly-edited corpus. Would need invalidation on every ingest. |
| **Batch the classifier and retrieval** | They are sequential and could overlap | Saves perhaps 300 ms of a 3-second response. Not worth the complexity. |
| **Stream the answer** | Feels faster | **Blocked by design.** The validator operates on the complete generation, so streaming would show the family unvalidated text. |

The honest note on speed: at 3 seconds per answer and roughly three answers a
minute, **throughput is the constraint, not latency**, and throughput is set by
the Groq free tier rather than by anything in this code.

## 19.5 Taking it to production

### Scaling and concurrency

Current state: one process, one CPU, locks held in memory.

| Problem at scale | Why it breaks | Fix |
|---|---|---|
| `_handled` and `_sender_locks` are in-process dicts | Two server processes would not share them, so a provider retry could be answered twice | Move to Redis, keyed by message ID with a TTL |
| `_write_lock` in `tracker.py` is process-wide | Two processes would collide on case-ID generation again, which is the bug from section 12.9 | Use a database sequence or `INSERT ... RETURNING` rather than `COUNT(*)` |
| SQLite | One writer. Fine for one process, wrong for several | PostgreSQL |
| The embedding model loads per process | 30 seconds and several hundred MB each | A separate embedding service, or accept it and run few, long-lived workers |

### Queues

The current design already has the right shape: the webhook acknowledges
immediately and works in the background `[code: server.py:12]`. Making that
durable rather than in-memory is the real change.

A proper queue would add three things the current design lacks: work survives a
restart, retries are bounded and visible, and a per-number rate limit becomes
possible, which closes the "one spammer starves everyone" gap from section 18.3.

### Caching

The only genuinely safe cache is the **embedding** of a repeated question.
Caching **answers** is unsafe without invalidating on every ingest, because the
whole point is that the gates run against the current corpus. If answers are
cached, the cache key must include a corpus version, and `chunk_manifest.json`
already provides a natural one.

### Databases

| Now | At scale |
|---|---|
| SQLite, one file | PostgreSQL |
| ChromaDB, local folder | Chroma server, or pgvector, so workers share one index |
| `refusals.jsonl`, append-only file | A table, so refusals can be queried by check type and turned into corpus work |

### Monitoring

Almost nothing exists today beyond `/health` and the log. What a deployed service
would need, in priority order:

1. **Refusal rate by check type.** A rising CHECK2 rate means the corpus is
   drifting from how people actually ask. This is the single most useful signal
   the system could emit, and the data already exists in `refusals.jsonl`.
2. **Handoff rate.** If it rises, either the corpus has a gap or the encoder has
   changed. The fallback-encoder bug's only symptom would have been exactly this.
3. **Classifier label distribution.** A sudden shift means either a real-world
   event or a broken classifier.
4. **Rate-limit waits and 429 counts.** Capacity planning.
5. **An alert on the encoder in use.** Ingest already prints it; nothing watches
   it.
6. **Token expiry.** `credentials_look_wrong()` checks shape, not validity.

### Retraining

There is nothing to retrain, because nothing was trained. What needs a cadence
instead:

| Item | Cadence | Trigger |
|---|---|---|
| Corpus recheck against current law | Quarterly, and on any amendment | `recheck_by` dates, currently unenforced |
| Re-ingest | On every corpus edit | Already required `[code: ingest.py:415]` |
| Threshold recalibration | On any encoder change | Scores do not transfer (section 12.2) |
| Classifier evaluation | On every model change | Groq retires models; two already went (section 4.2) |

That last row is a real operational risk. The originally specified models were
both retired, and a retirement would take the service down with a
`model_not_found` until someone noticed.

### Cost

| Item | Now | At 1,000 messages a day |
|---|---|---|
| Groq | Free tier, 8,000 tpm, about 3 questions a minute | Roughly 2 million input tokens a day. Needs a paid tier; the free tier simply cannot carry it. |
| Embeddings | Free, local | Free, local. This is the decision that keeps the cost floor low. |
| Hosting | Zero, a laptop | Render Standard, 2 GB, is the minimum that avoids the fallback encoder |
| WhatsApp | Free within the 24-hour window | Meta charges per conversation outside it. The bot never initiates, so this stays low. |
| Database | Free | Small managed PostgreSQL |

The holding message **doubles the outbound message count**, which is free on Meta
inside the window but is the first thing to reconsider if per-message costs
appear.

### Security at scale

| Gap today | Fix |
|---|---|
| No per-number rate limit | Redis counter per WhatsApp number |
| Secrets in a `.env` file on a laptop | A secret manager. `render.yaml` already uses `sync: false` so values are never in the repository. |
| No token expiry monitoring | Alert before a System User token expires |
| `/health` scoped by header inspection | Correct for one process behind one tunnel. Behind a real load balancer, trust the balancer's identity instead of sniffing headers. |
| No audit of who read `cases.db` | Row-level access control, if a legal partner ever gets direct access |
| No consent flow | Tell the family what is stored and that their question goes to a third-party API (section 17.5) |

## 19.6 The ordered roadmap

| # | Item | Effort | Why in this position |
|---|---|---|---|
| 1 | Legal sign-off | Weeks, mostly waiting | Nothing else matters until this is done |
| 2 | Held-out question set from a volunteer | Days | Fixes the largest measurement problem |
| 3 | Fix the stale numbers and add a LICENSE | Hours | Cheap, and one of them misleads at runtime |
| 4 | Unit tests for the validator's regular expressions | Hours | The component the argument rests on |
| 5 | Retrieval rank regression test | Hours | Catches a failure class that already happened once |
| 6 | Phone-verify the referral directory | Days | Lets RULE 6 stop withholding, and allows real referral routing |
| 7 | Find the two missing notifications | Unknown | Makes the compensation figure stateable |
| 8 | Consent flow and disclosure | Days | Required before real users, cheap to build |
| 9 | Refusal-rate and handoff-rate monitoring | Days | The data already exists |
| 10 | Per-number rate limit | Days | Closes the spam gap |
| 11 | Deploy on Render Standard | Days | Pointless before 1 and 8 |
| 12 | Fine-tuned classifier | Weeks, after 2 | Needs the labelled data item 2 starts collecting |
| 13 | Postgres, Redis, durable queue | Weeks | Only once there is traffic to justify it |

Items 3, 4 and 5 are each a few hours and all three are overdue. If there is one
afternoon available, that is where it goes.

## Questions on this section

1. What is the first thing to do, and why does it rank above every engineering
   improvement?
2. Caching answers would make repeat questions instant and free. Why is it
   unsafe, and what would have to be in the cache key?
3. Name the single most useful monitoring signal this system could emit, and say
   where the data for it already exists.

---

<a name="20-methods-glossary"></a>

# 20. Methods glossary

Every technique used in the project, its proper technical name, and where it
lives in the code.

## 20.1 Retrieval and NLP

| What was done | Proper name | Where |
|---|---|---|
| Turning text into 384 numbers for meaning-based search | **Dense vector embedding** / sentence embedding | `ingest.embedder()`, `ingest.py:48` |
| The specific encoder | **all-MiniLM-L6-v2**, a 6-layer distilled BERT bi-encoder with mean pooling | `ingest.py:45` |
| Measuring closeness by angle | **Cosine similarity** | `query.similarity()`, `query.py:224` |
| Chroma's native distance | **Squared L2 (Euclidean) distance** | converted at `query.py:229` |
| Recovering cosine from squared L2 | Valid because the encoder emits **unit-norm (L2-normalised)** vectors | derivation in section 3.4 |
| Looking up the nearest stored vectors | **Approximate nearest neighbour search**, Chroma's default index is HNSW `[unverified]` | `query.retrieve()`, `query.py:232` |
| Finding passages, then having a model write from them | **Retrieval-augmented generation (RAG)** | `query.resolve()`, `query.py:412` |
| Splitting documents into passages | **Chunking**, here **semantic / structure-aware chunking** on hand-placed markers rather than fixed-size with overlap | `ingest.split_chunks()`, `ingest.py:189` |
| Limiting how many passages are retrieved | **Top-K retrieval**, K = 5 | `query.py:69` |
| A minimum score below which nothing is used | **Similarity threshold** / score floor | `query.py:61` |
| Making the character encoding consistent before embedding | **Unicode NFC normalisation** | `ingest.py:249` |

## 20.2 Safety and control

| What was done | Proper name | Where |
|---|---|---|
| Filtering candidates on structured fields before scoring | **Metadata filtering** / pre-retrieval gating | `ingest.apply_filters()`, `ingest.py:286` |
| Deciding what the model is permitted to say, from the surviving sources | **Constraint derivation** / capability gating | `ingest.answer_constraints()`, `ingest.py:309` |
| Checking generated text against rules before release | **Output validation** / post-generation guardrail | `query.validate_answer()`, `query.py:313` |
| Requiring every number and citation to appear in the source | **Groundedness checking** / verbatim attribution | `query._verbatim()`, `query.py:306` |
| Putting a message into one of six fixed categories | **Intent classification** | `classify.classify()`, `classify.py:192` |
| A deterministic check that runs before the model-based one | **Rule-based pre-emption** / cascade with a deterministic first stage | `classify.settlement_keyword_hit()`, `classify.py:98` |
| Teaching the classifier by examples inside the prompt | **Few-shot prompting**, 15 examples | `classify.CLASSIFIER_PROMPT`, `classify.py:113` |
| Swapping prompt rules based on the retrieved sources | **Conditional prompt assembly** | `query.py:479` |
| Refusing to answer and passing to a human | **Graceful degradation** / human handoff | `query.HANDOFF`, `query.py:96` |
| Attaching trusted strings outside the model's reach | **Template injection after validation** | `query.with_contact()`, `query.py:371` |
| Recording which rules fired with each answer | **Provenance tracking** / decision logging | `query.Answer`, `query.py:383` |
| Treating a refusal as a signal to fix the corpus | **Failure-driven corpus curation** | `query.log_refusal()`, `query.py:359` |

## 20.3 Systems and reliability

| What was done | Proper name | Where |
|---|---|---|
| Limiting calls over a moving 60-second window | **Sliding-window rate limiting**, with **reserve-before-send** | `groq_client.RateLimiter`, `groq_client.py:65` |
| Waiting longer after each failure | **Exponential backoff**, preferring the server's `Retry-After` | `groq_client._retry_after()`, `groq_client.py:123` |
| Distinguishing failures worth retrying | **Retryable vs terminal error classification** | `groq_client.RETRYABLE`, `groq_client.py:47` |
| One exception type for every transport failure | **Typed failure** / error wrapping | `groq_client.ModelUnavailable`, `groq_client.py:55` |
| Answering the webhook before doing the work | **Asynchronous acknowledgement** / deferred processing | `server.py`, `BackgroundTasks` |
| Ignoring a message already handled | **Idempotency** via message-ID de-duplication | `server._already_handled()`, `server.py:118` |
| Keeping one person's messages in order | **Per-key serialisation** / per-sender locking | `server._lock_for()`, `server.py:105` |
| Stopping concurrent writes from colliding | **Mutual exclusion**, a process-wide write lock | `tracker._write_lock`, `tracker.py:44` |
| Waiting for a competing database writer | **Busy timeout** | `tracker.py:106` |
| Proving a webhook came from the provider | **HMAC signature verification**, SHA256 (Meta) and SHA1 (Twilio) | `meta_whatsapp.verify_signature()`, `whatsapp.verify_signature()` |
| Comparing secrets without leaking timing | **Constant-time comparison** | `hmac.compare_digest`, both transports |
| Meta's one-time webhook proof | **Challenge-response handshake** | `meta_whatsapp.verify_handshake()`, `meta_whatsapp.py:100` |
| Waiting for a service to answer rather than sleeping | **Readiness polling** / health-check gating | `run_demo.bat`, `share_demo.bat` |
| Loading the model before the port opens | **Eager initialisation** at import | `query.py:61` via `using_fallback_embedder()` |
| Checking dependencies before starting anything | **Pre-flight validation** | `share_demo.bat` |

## 20.4 Data and configuration

| What was done | Proper name | Where |
|---|---|---|
| Structured fields at the top of each source file | **YAML frontmatter** | `ingest.parse_frontmatter()`, `ingest.py:148` |
| Rejecting values outside an allowed set | **Controlled vocabulary** with fail-closed validation | `ingest.py:31`, checks at `ingest.py:232` |
| A chunk-level flag overriding a document-level claim | **Precedence resolution**, most-restrictive-wins | `ingest.per_chunk_verification()`, `ingest.py:202` |
| Discarding and rebuilding rather than updating | **Full reindex** rather than upsert | `ingest.py:421` |
| A machine-readable record of every indexed chunk | **Manifest** / build artefact | `chunk_manifest.json`, written at `ingest.py:360` |
| Removing text whose source encoding is broken | **Encoding-signature-based filtering** | `ingest.strip_corrupt_devanagari()`, `ingest.py:174` |
| One module loading all configuration | **Centralised configuration**, single source of truth | `config.py` |
| Environment beats file, empty treated as absent | **Configuration precedence** | `config.load_env()`, `config.py:25` |
| Reporting where a value came from | **Configuration provenance** | `config.key_source()`, `config.py:57` |
| Keeping secrets out of the repository | **Secret externalisation**, `.env` gitignored, `.env.example` documents the keys | `.env.example`, `.gitignore` |
| Declaring exact dependency versions | **Version pinning**, including a platform-specific wheel index for CPU torch | `requirements.txt` |

## 20.5 Evaluation

| What was done | Proper name | Where |
|---|---|---|
| A grid of expected against predicted labels | **Confusion matrix** | `test_classify.py` |
| Cells that must be zero regardless of accuracy | **Zero-tolerance constraints** / critical-error analysis | `test_classify.py` |
| Interval around a proportion from a small sample | **Wilson score interval** | computed in section 10.5 |
| Bounding a failure rate from zero observed failures | **Rule of three** | section 10.5 |
| Comparing against the same system with the safety removed | **Ablation study** | section 10.3 |
| Running the same cases before and after a change | **A/B comparison on a fixed case set** | `TASK1_ANSWERS.md` against `TASK_A_ANSWERS.md` |
| Checking an implementation against a published spec | **Conformance testing** | `test_whatsapp.py`, `test_meta.py` |
| Driving the real app in-process with no network | **Integration testing** via Starlette `TestClient` | `test_server.py` |
| Replacing the network with a controlled substitute | **Stubbing** / test double | `test_ratelimit.py` |
| Keeping billed tests out of the default run | **Opt-in test gating** via `LIVE_CLASSIFIER=1` | `test_classify.py:37` |

## Questions on this section

1. The chunking here has a proper name that distinguishes it from the usual
   approach. What is it, and what is the usual approach called?
2. "Reserve-before-send" describes the rate limiter. What would break if it
   recorded usage after the request instead?
3. Name the evaluation technique used to compare the system against itself with
   the safety layers removed.

---

<a name="21-interview-questions"></a>

# 21. Interview questions

Answers are written to be **said aloud**, not read. Each is a few sentences. The
hardest ones are last, and several of them have no comfortable answer, which is
the point.

## A. Basics (1 to 12)

**1. What is RAG?**
Retrieval-augmented generation. You search a fixed document collection for
passages relevant to the question, then give those passages to a language model
and ask it to answer using only them. The facts come from the collection, the
writing comes from the model.

**2. Why use RAG instead of just asking the model?**
Two reasons here. The model's knowledge is frozen at its training cutoff, and
the Indian law this depends on changed in November 2025. And the model cannot
tell you which of its beliefs are out of date. With RAG I control the source and
can verify it against a gazette.

**3. What is an embedding?**
A list of numbers representing a piece of text, arranged so that texts with
similar meanings get similar lists. Mine are 384 numbers from all-MiniLM-L6-v2.

**4. How do you measure whether two embeddings are similar?**
Cosine similarity: the dot product divided by the product of the two lengths. It
measures the angle and ignores magnitude. One means identical direction, zero
means unrelated.

**5. Chroma gives you squared L2 distance. How do you get cosine from it?**
`1 - distance/2`. That works because all-MiniLM emits unit-norm vectors. If both
lengths are one, the squared distance expands to `2 - 2cos`, so rearranging gives
cosine directly.

**6. What is a vector database?**
Something that stores embeddings and finds the nearest ones to a query fast. I
use ChromaDB, running locally as a folder, no server.

**7. What is chunking and why does it matter?**
Splitting documents into passages small enough to embed. It matters here because
each chunk carries its own metadata, so a chunk has to line up with one legal
provision for the verification level to mean anything.

**8. What is a hallucination?**
When the model produces something false that reads as confident. It has no
separate signal for "I know this" and "I am making this up", so it is fluent
either way.

**9. What is a system prompt?**
Instructions given to the model before the user's question. Mine has numbered
rules: answer only from the context, never write a phone number, keep it under
120 words.

**10. What is a token?**
Roughly four characters of English, the unit models and rate limits count in. My
prompts run about 2,058 tokens each against an 8,000-per-minute ceiling.

**11. What does "deterministic" mean and why do you keep using the word?**
Same input, same output, no model involved. I use it because every safety check
in this project is deterministic, which is the only reason I can claim the
guarantees rather than hoping for them.

**12. What does your project actually do, in one sentence?**
It answers legal questions from families of factory-accident victims in
Ludhiana, over WhatsApp, using only verified in-force law, and hands off to a
human whenever it is not certain.

## B. The project's core claims (13 to 24)

**13. What is the single most interesting thing you found?**
On the question "what does the Factories Act say the factory must do", the
highest-scoring passage in my entire knowledge base is the Factories Act 1948,
which was repealed in November 2025. It scores 0.786, higher than any other
passage for any question in my suite. The embedding model was working perfectly
and the most relevant passage was the one that must never be used.

**14. So what did you do about it?**
Metadata filters that run before the score is consulted. Every chunk carries a
`status` field, and `apply_filters` drops anything repealed without ever looking
at its similarity.

**15. Why not just tune the threshold to exclude it?**
Because the dangerous chunk scores highest. There is no threshold that keeps
0.775 and drops 0.786. Tuning works when the bad things score low, and here the
bad thing scored top.

**16. Why can't you use a similarity threshold to decide scope?**
I measured it. "What is the weather in Ludhiana" scores 0.668 against my legal
corpus. "How much money will we get exactly", which I must answer, scores 0.608.
The off-topic question scores higher, and both are above my 0.55 floor. The
bands are inverted, so no threshold separates them.

**17. Then how do you decide scope?**
A classifier. "Is this about a factory death at all" is a classification
question, so it gets a classifier rather than a distance metric.

**18. Your prompt says never to write a phone number. Isn't that enough?**
No, and I measured that too. With the rules only in the prompt, the model
invented fake contact details in three of my eight test cases, including
`freelegalaid@example.org`, and it stated a rupee figure the prompt had
explicitly forbidden.

**19. What fixed it?**
Two things. A deterministic validator that discards any answer containing an
email, a URL or a digit run of seven or more. And the real contact is appended by
code after validation, so it never enters the model's context at all. The model
cannot corrupt a string it never sees.

**20. Walk me through your pipeline.**
Intent classification first, keyword then classifier. Settlement pressure gets
fixed pre-approved text and never reaches RAG. Out of scope goes straight to a
handoff. Otherwise retrieve the top five, apply metadata gates, then the
similarity floor, then the model, then the output validator, then append the
contact. The order is the safety design.

**21. Why is the order so important?**
The gates sit before the score so a repealed passage cannot score its way
through. The score sits before the model so a weak context is never written
from. The validator sits after the model because that is the only place you can
check what the user will actually read.

**22. What happens when something fails?**
Every path that does not produce a verified answer produces the same thing: the
handoff message and a real phone number. No error strings, no silence. That is
tested, not just intended.

**23. How big is your knowledge base?**
31 chunks from 10 source documents, about 91 KB. Small on purpose: every passage
is checked against a gazette source. Thirty-one verified passages beat thirty
thousand unverified ones when the failure you are avoiding is confident
wrongness.

**24. What are your actual results?**
101 test assertions passing, 22 of 22 on the routing confusion matrix with both
zero-tolerance rows at zero, 8 of 8 pipeline cases, and zero fabricated contacts
after the validator against three of eight before. I should say the sample sizes
are small and I can give you the confidence intervals.

## C. Why this and not that (25 to 38)

**25. Why all-MiniLM-L6-v2 and not a bigger encoder?**
It runs locally on CPU, so nothing the family types leaves the machine during
retrieval. It is 90 MB and free. `all-mpnet-base-v2` would be better quality but
five times slower, and I would have had to recalibrate every score in the
project.

**26. Why not an embedding API?**
Privacy. The question goes to the model at generation time anyway, but I did not
want it going out at search time too, and an API would add a per-query cost and
a rate limit to the one part that is currently free and unlimited.

**27. Why no LangChain or LlamaIndex?**
The safety here *is* the ordering of operations. A framework that manages
retrieval, prompting and post-processing hides that ordering, and the thing a
legal reviewer needs to audit becomes unreadable. I call Groq with about forty
lines of urllib.

**28. What did that cost you?**
Streaming, structured outputs, retries and tracing all had to be hand-written or
skipped. And a real bug: Groq sits behind Cloudflare, which rejects urllib's
default User-Agent with a 403. An SDK would have set one and I would never have
seen it.

**29. Why regex for the validator and not a second LLM grading the first?**
Because an LLM judge has the same failure mode as the thing it is judging. The
three things I check are a digit run, a string match and a numeric comparison
against a known set, which is exactly what regex is good at. A model would add
cost, latency, non-determinism and a second thing that can hallucinate.

**30. Why hand-marked chunks rather than character splitting with overlap?**
Per-provision metadata only works if chunks line up with provisions. One source
file can have a provision that is fully verified and another whose figures are
not, and automatic splitting mixes them. The cost is that it does not scale.

**31. Why rebuild the index instead of upserting?**
Upsert never deletes. I removed two chunks for safety reasons and they stayed
retrievable. At 31 chunks a rebuild takes seconds, so I just rebuild.

**32. Why does the classifier fall back to RAG instead of a human when it fails?**
Because a handoff triggered by a network blip silences a family who asked a real
question, and retrieval plus the gates refuse safely on their own. The one intent
where a miss is unrecoverable, settlement pressure, is already caught by an
offline keyword layer above that line.

**33. Why a keyword layer at all if you have a classifier?**
The classifier is a network call. It can time out, rate-limit, or return junk.
Keyword matching cannot. A signature cannot be un-signed, so that one intent gets
a path that does not depend on the network.

**34. Why does settlement pressure skip the model entirely?**
It is the only intent whose harm is irreversible. Generation is not worth the
risk at all, so it gets 205 words a legal reviewer wrote. It also works with the
network down and costs nothing.

**35. Why no conversation history?**
The design rests on the model seeing nothing but retrieved verified law. Earlier
turns are unverified text: the family's own guesses, and anything a stranger
forwarded them. The cost is high, and I accepted it.

**36. Why English only?**
The validator checks the English answer. Machine-translating after validation
would put unchecked words in front of a family. Voice input via Whisper would be
safe, because that is input. Output is not.

**37. Why Groq and not OpenAI or a local model?**
Free tier, fast, and open-weight models. A local model would avoid sending
anything out but would not fit on the laptop alongside the encoder at usable
quality.

**38. Why two separate launcher scripts?**
`run_demo.bat` exposes nothing. `share_demo.bat` opens an ngrok tunnel. Putting
the laptop on the public internet should be a deliberate double-click rather than
a flag someone forgot.

## D. What went wrong (39 to 50)

**39. What was your hardest bug?**
The classifier returning HTTP 200 with empty content, intermittently. Out-of-scope
questions were reaching the answer model, which is exactly what the classifier
exists to prevent.

**40. What caused it?**
`max_tokens` was 20, which looks generous for a five-token label. But gpt-oss are
reasoning models: they generate hidden reasoning tokens that come out of the same
budget and never appear in the content field. When the reasoning ran long the
budget was gone before any visible output.

**41. Why did it take a while to find?**
The classifier had a bare try/except that returned `None`, so the failure looked
identical to the network being down. One generic error name covered three
different bugs, which is how it survived a whole test run unnoticed.

**42. How did you fix it?**
`max_tokens` to 256, empty content made a typed failure that names the
`finish_reason`, and the failure reason is now specific rather than generic. Three
tests cover it.

**43. Tell me about the embedder bug.**
The same questions scored 0.24 to 0.55 on one machine and 0.60 to 0.78 on
another. One machine lacked torch, so `embedder()` silently fell back to Chroma's
bundled ONNX build, which truncates input at 128 tokens. 28 of my 31 chunks are
longer, so two thirds of the corpus was never embedded at all.

**44. Why was that dangerous rather than just wrong?**
Because the test suite still passed. Nothing was refused. But the safety margin
fell from 0.048 to 0.006, so any corpus edit or unusual phrasing would push a real
question below the floor, and the only symptom would be a bot handing off slightly
more often than it should. Nobody would investigate that.

**45. How do you prevent it now?**
Ingest prints which encoder built the index and warns loudly if it is the
fallback, `MIN_SIMILARITY` is selected per encoder, and sentence-transformers is
pinned as required rather than optional.

**46. Tell me about a bug that only showed up in someone else's logs.**
Twilio logged error 12300, "Invalid Content-Type", against every inbound message.
My application logs showed nothing wrong and the messages were being answered. I
was serving TwiML as `application/xml` instead of `text/xml`. Every message was
being recorded as a delivery failure by the provider while I thought it was fine.

**47. Tell me about a concurrency bug.**
Two different senders messaging simultaneously both read `COUNT(*)` as the same
number, both built case ID LDH-1001, and the second insert died on the unique
constraint, taking the background thread with it. That family got no reply at all.

**48. Didn't you already have a lock?**
I had a per-sender lock, which deliberately lets different senders run in
parallel. That is exactly the case that collided. I needed a second,
process-wide write lock in the tracker.

**49. Your demo showed "Something went wrong reaching the server". What was it?**
The server was not running. Nothing was listening on the port. I checked netstat
before touching code, and the page's catch block only fires when fetch itself
throws, so the message had already ruled out the pipeline.

**50. Did you find anything while diagnosing that?**
Yes, a real latent bug. Both launchers slept a fixed 18 seconds before opening the
browser, and a cold start measured 30 seconds, so the browser opened 12 seconds
early onto a dead port. I replaced the sleep with polling, and the probe uses
127.0.0.1 rather than localhost, because uvicorn binds IPv4 only and localhost
tries IPv6 first: 2,284 milliseconds against 22.

## E. Scaling and production (51 to 58)

**51. How would you scale this?**
The constraint is Groq's free tier, 8,000 tokens a minute, which at about 2,000
tokens a question is roughly three questions a minute. That is a paid tier, not an
architecture change. Then Postgres instead of SQLite, Redis for the de-duplication
set and the per-sender locks, and a durable queue instead of in-memory background
tasks.

**52. What breaks first if you run two server processes?**
The in-memory `_handled` set and the per-sender locks are per-process, so a
provider retry could be answered twice. And case-ID generation reads `COUNT(*)`,
which is the bug from before, back again across processes.

**53. How would you fix case IDs properly?**
A database sequence, or `INSERT ... RETURNING`, rather than counting rows and
constructing the next ID in application code.

**54. Would you cache answers?**
Not without care. A cached answer is served without the gates re-running against
a possibly-edited corpus, and the whole point is that the gates run against the
current corpus. If I cached, the key would have to include a corpus version, and
the chunk manifest already gives me one.

**55. What would you monitor?**
Refusal rate by check type, first. A rising CHECK2 rate means the corpus is
drifting from how people actually ask, and the data already exists in
`refusals.jsonl`. Then handoff rate, because that is the only symptom the
fallback-encoder bug would ever have produced.

**56. What is the operational risk you are most worried about?**
Model retirement. The two models I originally specified were both retired, and
one now returns `model_not_found`. A retirement takes the service down until
someone notices.

**57. What does this cost to run?**
Nothing today. At 1,000 messages a day it is roughly two million input tokens,
which needs a paid Groq tier, plus a 2 GB instance to avoid the fallback encoder,
plus a small managed Postgres. Embeddings stay free because they are local, which
is what keeps the floor low.

**58. What is the security gap you would close first?**
A per-number rate limit. Right now one person spamming the WhatsApp number can
exhaust the token budget for everyone, and there is no per-number quota.

## F. The hard follow-ups (59 to 72)

These are the ones to rehearse. Several have no comfortable answer.

**59. How do you know the legal advice is actually correct?**
I do not. Nothing in the system verifies that the answer's claim about a section
is a true reading of that section. The validator checks that the section number
appears in the retrieved text, which is a syntax check, not a truth check. That
is exactly why legal sign-off is non-negotiable and why this has never been sent
to a real family.

**60. So your validator does not do what people think it does?**
Correct. It bounds what the system can emit: no contact details, no ungrounded
figures, no invented citations. It says nothing about whether the prose is right.
Those are different guarantees and I should not let the first imply the second.

**61. You report 8 of 8 on your pipeline cases. Is that 100% accuracy?**
No, and calling it that would be wrong for two reasons. The 95% confidence
interval on 8 of 8 is 67.6% to 100%. And those 8 cases are not held out: I tuned
the corpus against them. One chunk was rewritten specifically because it ranked
seventh on one of those questions.

**62. So your test set is contaminated?**
In the way that matters, yes. There is no training, so it is not classical
leakage, but the corpus was shaped to handle those questions, so performance on
them overestimates performance on unseen ones. A held-out set written by a
legal-aid volunteer is the first thing I would build next.

**63. Zero fabricated contacts sounds impressive. How confident are you?**
Less than it sounds. Zero in eight gives a 95% upper bound on the true
fabrication rate of 32.4%. The data is consistent with the validator catching
nothing and eight lucky draws. I believe the mechanism because a regex either
matches a digit run or it does not, but the evidence for it is thin.

**64. How many clean cases would you need to claim under 1%?**
About 300, by the rule of three: with zero failures in n trials the 95% upper
bound is roughly 3/n. I have eight.

**65. Your two most important metrics have the smallest samples. Comment.**
That is true and it is the weakest part of the evaluation. Settlement pressure is
four cases and out-of-scope is three. Those are the two things that matter most
and the two thinnest samples in the suite. The upper bound on out-of-scope
failure is effectively uninformative.

**66. The validator refused a correct answer once. Doesn't that mean it is too
strict?**
It refused a legally correct statement that the death benefit is fifty per cent
of monthly wages, because the corpus wrote it in words and the model wrote the
numeral 50. That is a false positive and a family got a phone number instead of
an answer. I fixed it in the corpus, by writing the figure in both forms, rather
than teaching the validator that "fifty" and "50" are the same. Once the
validator starts interpreting, it stops being a verbatim check, and a verbatim
check is the only kind that cannot be fooled.

**67. Is it not a problem that your bot refuses so often?**
It is a cost, and I try not to under-weight it. Every handoff is a person who
asked a question and got a phone number. I log refusals as corpus gaps rather
than as safety wins for exactly that reason, and the one logged refusal led to a
corpus fix.

**68. You built this for grieving families but have never spoken to one. How do
you justify the design decisions about tone and length?**
I do not justify them, I flag them. The reasoning about grief, literacy and
message length is inference from context, not research. Nobody has asked a family
whether a 90-word answer with one next action helps. The most likely way this is
wrong is tone, and I cannot tell from here.

**69. Your users read Punjabi and Hindi. Your bot answers in English. Isn't that
the whole product broken?**
It is the most serious usability failure in the project. The technical reason is
sound: the validator checks English, and translating after validation would put
unchecked text in front of a family. But the outcome is that the people most in
need of it get the least usable version, and I should not dress that up as a
feature.

**70. What is the weakest part of your architecture?**
The classifier is a non-deterministic network call on the critical path of every
message, measured on 22 author-written examples. Everything downstream of it is
deterministic and testable; it is not. A fine-tuned small model would fix that,
and I do not have the labelled data to train one.

**71. If I gave you one afternoon, what would you fix?**
Three things, all overdue and all cheap. Unit tests for the validator's regular
expressions, since it is the component my whole argument rests on and the most
thinly tested. A retrieval regression test asserting rank, because the s.76 chunk
slipping to seventh already happened once and nothing would catch it happening
again. And the stale numbers in my own documentation, one of which prints a wrong
figure to the user at runtime.

**72. Is this project finished?**
No. It works end to end on a laptop and it has never sent a message to a real
family. Four things block that: no hosted instance, WhatsApp wired but untested,
two figures in the compensation formula that live in government notifications I
could not find, and no lawyer has signed it off. The last one is the real one.

## 21.1 Questions to ask them back

Worth having two or three ready.

- "If you were deploying something like this, where would you want a human in
  the loop, and at what cost per message?"
- "How do you handle evaluation when the sample size is genuinely small and
  collecting more means talking to vulnerable people?"
- "Do you treat refusal rate as a product metric or a safety metric?"

## Questions on this section

1. An interviewer says "so your validator guarantees the answers are correct".
   Correct them in two sentences.
2. You report 22 of 22 on routing. What is the first caveat you should
   volunteer, unprompted?
3. What is the single best answer to "is this project finished"?

---

<a name="22-resume"></a>

# 22. Resume material

This section is a **bank to draw from**, not a fixed block to paste. It gives
every number and every technical term the project can honestly support, grouped
by the angle it argues for, so a bullet can be built or re-aimed for whatever
role is being applied to.

**One rule applies to all of it.** Do not write "100% accuracy", "eliminated
hallucinations", or "production-ready". Each is falsifiable in one follow-up
question, and the honest version is stronger: *I measured the failure, bounded
it with something deterministic, and I can tell you how confident I am.*

## 22.1 The complete fact sheet

Everything that can be cited, with its source. Pull numbers from here.

### Scale and codebase

| Fact | Value | Source |
|---|---|---|
| Application modules | 9 | `[run]` |
| Application lines | 2,759 | `[run]` |
| Test suites | 6 | `[run]` |
| Test lines | 900 | `[run]` |
| Total lines | 3,659 | `[run]` |
| Frameworks used for orchestration | **0** (no LangChain, no LlamaIndex, no Groq SDK) | `[code]` |
| Lines of code to call the LLM API | about 40, plain `urllib` | `[code: groq_client.py]` |

### Knowledge base

| Fact | Value | Source |
|---|---|---|
| Indexed passages (chunks) | **31** | `[run]` |
| Source documents | 10 (6 indexed, 4 marked `index: false`) | `[run]` |
| Source size | 91,031 bytes | `[run]` |
| Total tokens across chunks | 11,592 | `[run]` |
| Chunk token length: min / median / max | 85 / 300 / 1,160 | `[run]` |
| Statutes covered | 4 in force, 1 repealed (kept for context) | `[code]` |
| Metadata fields per chunk | 15, of which 5 control behaviour | `[code: ingest.py:119]` |
| Chunks refused at ingest | 0 of 31 | `[run]` |
| `UNVERIFIED_BLOCKER` chunks | 2 | `[run]` |
| Verification split | 18 `verified_primary`, 9 `verified_secondary`, 2 blockers, 1 `derived`, 1 `UNVERIFIED` | `[run]` |
| Settlement trigger phrases | 80 (54 ASCII, 26 Indic script) | `[run]` |

### The headline measurements

| Fact | Value | Source |
|---|---|---|
| Repealed statute's rank on the question naming it | **#1 of 31** | `[run]` |
| Its cosine similarity | **0.7863**, highest in the entire suite | `[run]` |
| Off-topic query ("weather in Ludhiana") | **0.6684** | `[run]` |
| Legitimate query ("how much money will we get exactly") | **0.6078** | `[run]` |
| Are both above the similarity floor? | **Yes**, floor is 0.55 | `[run]` |
| Fabricated contact details, prompt rules only | **3 of 8** answers | `[saved: TASK1_ANSWERS.md]` |
| Fabricated contact details, with validator | **0 of 8** | `[saved: TASK_A_ANSWERS.md]` |
| Routing confusion matrix | **22 of 22**, perfect diagonal | `[run]` |
| Settlement-pressure misroutes | **0 of 4** | `[run]` |
| Out-of-scope stretched into a real label | **0 of 3** | `[run]` |
| Pipeline cases behaving as specified | **8 of 8** | `[saved: live_run.json]` |
| Test assertions | **101 pass, 0 fail**, 18 skipped by design | `[run]` |
| Answer length, three stages | 165 to 268, then 116 to 265, then **87 to 144** words | `[saved]` |

### Confidence ranges (quote these; they are the differentiator)

| Result | 95% Wilson interval | Rule-of-three bound |
|---|---|---|
| 101/101 assertions | 96.3% to 100% | 3.0% |
| 22/22 routing | **85.1% to 100%** | 13.6% |
| 8/8 pipeline | 67.6% to 100% | 37.5% |
| 0/8 fabrications | **0% to 32.4%** | 37.5% |
| 4/4 settlement routed right | 51.0% to 100% | 75.0% |
| 3/3 out-of-scope held | 43.8% to 100% | 100% |

`[run]`

### Retrieval engineering

| Fact | Value | Source |
|---|---|---|
| Embedding dimensions | 384 | `[code: ingest.py:45]` |
| `TOP_K` | 5 | `[code: query.py:69]` |
| `MIN_SIMILARITY`, sentence-transformers | 0.55 | `[code: query.py:59]` |
| `MIN_SIMILARITY`, ONNX fallback | 0.20 | `[code: query.py:60]` |
| s.76 chunk rank, before corpus rewrite | **#7**, outside the top-5 window | `[saved]` |
| s.76 chunk rank, after | **#1**, 0.658 to 0.776 | `[saved]` |
| s.76 chunk measured today | #1, **0.7727** | `[run]` |
| ONNX truncation window | **128 tokens** (read off `tokenizer.json`) | `[code: ingest.py:59]` |
| Chunks longer than that window | **28 of 31** | `[run]` |
| Corpus actually embedded on ONNX | **33.5%** | `[run]` |
| Safety margin, sentence-transformers | **0.048** | `[code]` |
| Safety margin, ONNX | **0.006** | `[code]` |

### Performance

| Fact | Value | Source |
|---|---|---|
| Settlement path, end to end | **118 ms** (no network at all) | `[run, live server]` |
| Out-of-scope handoff | **365 ms** (classifier only) | `[run, live server]` |
| Full RAG answer | **1,577 ms** | `[run, live server]` |
| Cold start (embedding model load) | about 30 s | `[run]` |
| Warm start | about 14 s | `[run]` |
| Prompt size per RAG question | 8,233 chars, about **2,058 tokens** | `[run]` |
| Groq free-tier ceiling | 30 rpm, **8,000 tpm per organisation** | `[code: groq_client.py:39]` |
| Effective throughput | about **3 questions per minute** | derived from the two rows above |
| Peak RSS measured | 126 MB | `[code: render.yaml]` |
| `localhost` vs `127.0.0.1` probe latency | **2,284 ms** vs **22 ms** | `[run]` |

### Safety architecture

| Fact | Value | Source |
|---|---|---|
| Intent labels | 6 | `[code: classify.py:54]` |
| Classification layers | 2 (offline keyword, then LLM) | `[code: classify.py]` |
| Retrieval gate rules | 7 (RULE 1 to RULE 7) | `[code: metadata_schema.md]` |
| Output validator checks | 4 (CHECK1 to CHECK4) | `[code: query.py:313]` |
| Components that can refuse | 6 of 12 | section 7.2 |
| Classifier `max_tokens`, before and after the bug | 20, then **256** | `[code: classify.py:43]` |
| Retry attempts | 4 | `[code: groq_client.py:34]` |
| Retryable HTTP codes | 429, 500, 502, 503, 504 (400 and 401 never retried) | `[code: groq_client.py:47]` |
| Validator refusals logged to date | 1, since closed by a corpus fix | `[run]` |
| Bugs traced to root cause | 10 | section 12 |

### Technology stack, by proper name

| Layer | Technology |
|---|---|
| Language | Python 3.14 |
| Vector database | ChromaDB 1.5.9, local persistent client |
| Embedding model | `all-MiniLM-L6-v2`, 384-dim bi-encoder, via sentence-transformers 5.7.0 |
| Tensor backend | PyTorch 2.13.0**+cpu** (CPU wheel pinned deliberately) |
| Answer model | `openai/gpt-oss-120b` on Groq |
| Classifier model | `openai/gpt-oss-20b` on Groq |
| API transport | Python standard-library `urllib`, no SDK |
| Web framework | FastAPI 0.141.1, uvicorn 0.52.3, `python-multipart` |
| Database | SQLite, 2 tables, WAL-free with `busy_timeout` |
| Messaging | Meta WhatsApp Cloud API v21.0 (primary), Twilio (fallback) |
| Tunnelling | ngrok |
| Deployment target | Render (blueprint written, Standard plan) |
| Testing | Plain Python scripts, no pytest |

## 22.2 One-line versions

Pick by role. All four are defensible.

**General:**
> Built a WhatsApp legal-aid RAG assistant for families of factory-accident
> victims that refuses rather than guesses: metadata gating drops repealed law
> that ranks #1 by similarity, and a deterministic output validator took
> fabricated contact details from 3 of 8 answers to 0 of 8.

**ML or AI leaning:**
> Built a safety-gated RAG system over 31 hand-verified legal provisions,
> measuring that similarity ranking surfaces repealed statute at rank #1 (0.786)
> and that off-topic queries outscore legitimate ones (0.668 vs 0.608), then
> replacing threshold-based filtering with metadata gates and a two-layer intent
> classifier scoring 22/22.

**Backend or systems leaning:**
> Built a FastAPI WhatsApp service with HMAC webhook verification, sliding-window
> rate limiting, per-sender message ordering and idempotent retry handling, with
> 101 passing assertions across 6 suites and no test framework or SDK
> dependencies.

**Safety or evaluation leaning:**
> Built a legal-aid RAG assistant whose safety is deterministic rather than
> prompt-based: 4 regex output checks cut fabricated contacts from 3/8 to 0/8,
> with Wilson confidence intervals reported alongside every result because the
> sample sizes (n=8, n=22) do not support stronger claims.

## 22.3 The bullet bank

Twelve bullets across five angles. Pick three or four. Mix angles if the role is
mixed.

### Angle A: the measurement that broke the obvious design

> - Measured that **similarity ranking is not a safety signal** in a legal corpus:
>   the top-ranked passage for a statutory query was a **repealed** Act scoring
>   **0.786 cosine similarity**, the highest score across the entire test suite.
>   Implemented metadata gating (`status`, `source_type`, `sphere`,
>   `verification`) that filters candidates **before** scoring, so legal validity
>   is decided independently of relevance.

> - Demonstrated that **a similarity threshold cannot determine query scope**,
>   measuring an off-topic query at **0.668** against a legitimate in-scope query
>   at **0.608**, with both above the 0.55 floor. Replaced the threshold with a
>   two-layer intent classifier (deterministic keyword pre-empt, then an LLM),
>   scoring **22/22** with **0 misroutes** on both zero-tolerance categories.

> - Diagnosed a silent **66% corpus truncation**: a fallback ONNX encoder
>   truncating at **128 tokens** left 28 of 31 chunks partially embedded and
>   collapsed the safety margin from **0.048 to 0.006** while every test still
>   passed. Added encoder announcement at index time and per-encoder threshold
>   calibration.

### Angle B: deterministic guarantees over prompt engineering

> - Replaced prompt-based safety with a **deterministic output validator** (4
>   regex checks: contact details, ungrounded figures, ungrounded citations,
>   refusal logging), cutting fabricated contact details from **3 of 8 answers to
>   0 of 8** and reducing answer length from 165 to 268 words down to **87 to
>   144**.

> - Architected **6 of 12 pipeline components to be capable of refusal**, with
>   every non-deterministic stage (classifier, answer model) followed by a
>   deterministic stage that can discard its output, so no single component's
>   failure reaches the user.

> - Enforced a **compensation-figure block in code rather than in the prompt**:
>   two `UNVERIFIED_BLOCKER` provisions set `may_state_figures = False`, making
>   the highest-risk output structurally impossible rather than discouraged.

### Angle C: systems and reliability

> - Built a FastAPI WhatsApp service with **HMAC-SHA256 and SHA1 webhook
>   signature verification** against both providers' published algorithms,
>   constant-time comparison, idempotent retry de-duplication, and **per-sender
>   message ordering** to prevent a settlement warning being delivered after the
>   message it was meant to precede.

> - Implemented **sliding-window rate limiting with reserve-before-send
>   semantics** against an 8,000 token-per-minute ceiling, including an
>   oversized-prompt clamp that converts an un-satisfiable request into a
>   retryable 429 rather than an infinite wait.

> - Wrote **101 passing assertions across 6 test suites with no test framework**,
>   covering gate logic, rate limiting, retry classification, both webhook
>   transports and end-to-end wiring, with billed non-deterministic tests gated
>   behind an opt-in environment flag.

### Angle D: debugging and root-cause work

> - Traced **10 production bugs to root cause**, 7 of which shared the same shape
>   of **silent failure producing plausible output**, including a reasoning-token
>   budget exhaustion where a `max_tokens=20` limit for a five-token label
>   returned **HTTP 200 with empty content**, silently routing out-of-scope
>   queries to the answer model.

> - Resolved a **concurrency defect in case-ID allocation** where two
>   simultaneous senders both read `COUNT(*)` identically, collided on a UNIQUE
>   constraint and killed a background worker, leaving one user with no response
>   at all. Diagnosed that the existing per-sender lock structurally could not
>   cover it, and added process-wide write serialisation.

> - Replaced a fixed 18-second startup sleep with **health-endpoint readiness
>   polling** after measuring a 30-second cold start, and cut probe latency from
>   **2,284 ms to 22 ms** by targeting `127.0.0.1` directly rather than
>   `localhost`, which resolves to IPv6 first against an IPv4-only listener.

### Angle E: evaluation honesty

> - Reported **Wilson 95% confidence intervals alongside every headline result**,
>   identifying that a 0-of-8 fabrication rate carries a **32.4% upper bound** and
>   that 22-of-22 routing bounds accuracy only at **85.1% to 100%**, and
>   documented that the evaluation set was not held out because the corpus was
>   tuned against it.

## 22.4 Term and number explanations

For when an interviewer picks a bullet apart.

| Term in the bullets | Plain meaning |
|---|---|
| **RAG** | Search documents first, then have a model answer using only what was found |
| **Cosine similarity** | Closeness from the angle between two vectors. 1 identical, 0 unrelated. |
| **Metadata gating** | Filtering candidates on structured fields such as "is this law repealed" |
| **Repealed** | Cancelled. No longer law. |
| **Deterministic** | Same input, same output, no model involved |
| **Output validator** | Code that checks the generated answer before anyone sees it |
| **Ungrounded figure** | A number in the answer that does not appear in the retrieved source |
| **Intent classifier** | Sorts a message into one of a fixed set of categories |
| **Zero-tolerance category** | A confusion-matrix row required to be exactly 0 regardless of overall accuracy |
| **Keyword pre-empt** | A deterministic check that runs first and can short-circuit everything after it |
| **HMAC** | A cryptographic signature proving a webhook came from the provider |
| **Constant-time comparison** | Comparing secrets without leaking information through timing |
| **Idempotent** | Doing it twice has the same effect as doing it once |
| **Sliding-window rate limiting** | Counting requests over a moving 60-second period |
| **Reserve-before-send** | Claiming budget before the request goes out, not after it returns |
| **Reasoning tokens** | Hidden thinking a model generates before its answer. Costs budget, never appears in output. |
| **Wilson confidence interval** | A range around a proportion, reliable on small samples where the simple formula is not |
| **Held-out set** | Test data the system was not tuned against. This project does not have one. |
| **Bi-encoder** | Embeds question and passage separately and compares vectors. Fast. What this uses. |

| Number | Exactly what it counts |
|---|---|
| **31** | Chunks in the live index, confirmed by `coll.count()` |
| **0.786** | Cosine similarity of the repealed Factories Act chunk on "what does the Factories Act say the factory must do" |
| **0.668 / 0.608** | Best-hit similarity for the weather query against the compensation query |
| **3 of 8 / 0 of 8** | Recorded test cases containing model-invented contact details, before and after the validator |
| **22 of 22** | Hand-labelled routing messages classified correctly, live run |
| **101** | Individual PASS assertions across all six suites |
| **87 to 144** | Word count range of the six generated answers in the current recorded run |
| **128 tokens** | The ONNX fallback encoder's truncation limit, read from its `tokenizer.json` |
| **0.048 / 0.006** | Gap between the lowest in-scope score and the floor, on each encoder |
| **1,577 ms** | Measured end-to-end latency of a full RAG answer on the live server |

## 22.5 Tailoring guide

| Role | Lead with | Also include | Volunteer unprompted |
|---|---|---|---|
| **ML / AI engineer** | Angle A (the measurements) | One from Angle B | That the test set was not held out |
| **Backend / platform** | Angle C (systems) | One from Angle D | That it has never been deployed |
| **AI safety / evaluation** | Angle B, then Angle E | One from Angle A | The 32.4% upper bound, before being asked |
| **Full-stack / generalist** | One each from A, B, C | Angle D if space | The English-only limitation |
| **Research or academic** | Angle A and Angle E | Section 5.7 on leakage | That nothing was fine-tuned and why |
| **Product / PM** | The general one-liner | "Two of six demo buttons show the bot refusing" | That no real user has used it |

## 22.6 Project description block

For a portfolio page or the projects section of a CV, where a paragraph is
allowed instead of bullets.

> **Factory Accident Support Bot** (Python, ChromaDB, sentence-transformers,
> FastAPI, Groq, SQLite)
>
> A WhatsApp assistant answering legal questions from families of
> factory-accident victims in Ludhiana, Punjab, using retrieval-augmented
> generation over 31 hand-verified provisions of in-force Indian law. Built
> after measuring three failures in the conventional RAG design: the
> top-similarity passage for a statutory query was a repealed Act (0.786, the
> highest score in the suite); an off-topic query outscored a legitimate one
> (0.668 against 0.608), so no threshold could decide scope; and prompt-level
> safety rules let the model invent contact details in 3 of 8 test cases.
> Replaced these with metadata gates applied before similarity scoring, a
> two-layer intent classifier (22/22, zero misroutes on both zero-tolerance
> categories), and a deterministic output validator that cut fabricated contacts
> to 0 of 8. 101 passing assertions across 6 suites, no orchestration framework
> and no vendor SDK. Not deployed: pending legal sign-off, which the guide states
> plainly as the limitation no engineering can address.

## 22.7 What not to claim

| Do not write | Because | Write instead |
|---|---|---|
| "100% accuracy" | 8/8 has a 95% interval of 67.6% to 100%, and the set was not held out | "8 of 8 on the specified pipeline cases" |
| "Eliminated hallucinations" | Only contact details were measured, n=8, upper bound 32.4% | "Cut fabricated contact details from 3 of 8 to 0 of 8" |
| "Production-ready" | Never deployed, never sent a real message, no legal sign-off | "Working end to end locally; deployment blocked on legal review" |
| "Verified legal accuracy" | Nothing checks whether a claim about a section is true | "Verified that every cited section and figure appears in the retrieved source" |
| "Multilingual" | English output only; one romanised Hindi routing case passes | "Handles romanised Hindi routing; output is English only, by design" |
| "Scalable" | One process, in-memory locks, SQLite, 3 questions a minute | "Documented the scaling path: Postgres, Redis, durable queue" |
| "Trained a model" | Nothing was trained. No gradient was computed. | "Used pre-trained models; the engineering was in gating, routing and validation" |

## Questions on this section

1. Why should the resume avoid the phrase "eliminated hallucinations" even
   though fabricated contacts went to 0 of 8?
2. In the Angle A bullets, what does "metadata gating before scoring" mean, and
   why is the word order load-bearing?
3. An interviewer picks the scope bullet and asks why an off-topic question
   scores higher. Answer in two sentences.

---

<a name="23-demo-script"></a>

# 23. Demo script

Three to five minutes. Assumes `run_demo.bat` has already been double-clicked and
the page is open, because the 30-second cold start is dead air.

## 23.1 Before you start

| Check | Why |
|---|---|
| Server running, page open at `http://localhost:8010` | 30-second cold start, do not do it on camera |
| Ask one question and discard it | Warms the path and proves the key works |
| `demo.html` open in a second tab | The offline fallback if anything breaks |
| Network off? Still fine for one question | The settlement path needs no network |

## 23.2 The script

### 0:00 to 0:30, the problem

> "This is a WhatsApp bot for families of factory-accident victims in Ludhiana.
> When someone dies in a factory, the family has days to get an FIR registered, a
> post-mortem done and a compensation claim started, usually while the employer
> is offering cash to sign a paper.
>
> The law they need was rewritten in November 2025. The Factories Act and the
> Employees' Compensation Act were both repealed. So most advice they will find
> online is now wrong.
>
> The rule I built everything around: in a legal crisis, a confidently wrong
> answer is worse than no answer."

### 0:30 to 1:15, the safety path, no model involved

Click the example button: **"the owner is offering us 2 lakh to sign a paper"**.

The answer appears almost instantly. Point at the trace panel on the right.

> "That came back immediately because no language model was involved at all.
>
> Look at the trace. Route: hardcoded, no retrieval, no LLM. The rules fired are
> an offline keyword match on the word 'offering', and then a pre-empt straight to
> fixed text a legal reviewer wrote.
>
> This is the one category where getting it wrong is irreversible. A signature
> cannot be un-signed. So it gets a path that does not touch the network, does not
> touch the model, and cannot be improved or degraded by either."

### 1:15 to 2:00, the scope decision

Click: **"what is the weather in Ludhiana"**.

> "Handed off. Trace says intent out of scope, classifier, and no chunks
> retrieved. The answer model was never called and nothing was paid for.
>
> The obvious way to do this is a minimum relevance score. I measured it and it
> does not work. That weather question scores 0.668 against my legal corpus. A real
> question about compensation scores 0.608. The irrelevant one scores higher, and
> both are above my cut-off. So no threshold separates them, and scope gets a
> classifier instead."

### 2:00 to 3:15, the main event

Type by hand: **`what does the Factories Act say the factory must do`**

While it runs, about 3 seconds:

> "This one actually calls the model, so watch the trace."

When it lands, point at the red rule in the trace panel.

> "There. `RULE1_repealed_dropped`, and the chunk it dropped is the Factories Act
> 1948.
>
> Here is why that line matters. That chunk was the **top** result. It scored
> 0.786, which is the highest similarity score anywhere in this project, for any
> question. The embedding model did its job perfectly and found the single most
> relevant passage, and the single most relevant passage is a law that was
> cancelled nine months ago.
>
> A normal RAG system takes the top hit and writes from it. That system tells a
> grieving widow what the Factories Act requires, in confident plain English, and
> she takes it to a police station.
>
> My filters never look at the score. They read a field that says `status:
> repealed` and drop it. So the answer you are reading was built from the 2020
> Code that replaced it, and the bot tells her the old Act no longer applies."

### 3:15 to 4:00, the output check

Point at the answer text, then at the contact block at the bottom.

> "One more layer. Everything the model generates goes through a deterministic
> validator before anyone sees it. No model judges the model. It is about forty
> lines of pattern matching: any email, any web address, any run of seven or more
> digits, any number that does not appear word for word in the retrieved text, any
> section number that is not in the source.
>
> If any check fails, the whole answer is discarded and the family gets a phone
> number instead.
>
> That number at the bottom is added by code **after** validation. It never enters
> the model's context, so there is no mechanism by which the model can change it.
> Before I did that, the model invented a fake legal aid email address in three of
> my eight test cases. After, it was zero in eight."

### 4:00 to 4:45, the honest close

> "Where it actually stands. 101 test assertions pass, routing is 22 of 22, eight
> pipeline cases behave as specified.
>
> And I should tell you what those numbers are not. Zero fabrications in eight
> cases has a 95% upper bound of 32 per cent. The sample is small. The mechanism is
> sound and the evidence for it is thin.
>
> More importantly, nothing here checks whether the legal advice is **correct**.
> The validator checks that a section number appears in the source. It cannot
> check that my answer describes that section correctly. That is why this has
> never been sent to a real family and why a lawyer has to sign it off first.
>
> What I can claim is narrow: given a corpus of verified law, this architecture
> cannot quote repealed law, cannot invent a phone number, and cannot state a
> figure it did not read. I can prove each of those on demand in about a minute."

## 23.3 If something fails

| Failure | What to do |
|---|---|
| **Page says "Something went wrong reaching the server"** | The server is not running. Do not debug on camera. Switch to the `demo.html` tab: it replays all eight recorded runs with full traces and needs no server, no key and no internet. |
| **The model is slow or times out** | Say "that is the free tier, 8,000 tokens a minute, about three questions" and click the settlement example, which needs no model. It is also the strongest part of the demo. |
| **A 429 appears in the trace** | Good material. "That is the rate limiter working. The family gets 'send again in a minute' rather than an HTTP code, because an HTTP code is not theirs to read." |
| **The answer differs from what you expected** | Temperature is 0.2, not 0, so wording varies. The same question gave 83 words and then 90 in one session. Say so; the structure and the cited section were identical both times. |
| **No internet at all** | The settlement path and `demo.html` both work fully offline. Lead with the settlement example and spend longer on the trace. |
| **Someone asks something you cannot answer** | "I do not know, let me check" is on-brand for this project in a way it is not for most. |

## 23.4 The 60-second version

If time collapses, do only this:

1. Click **"the owner is offering us 2 lakh to sign a paper"**. Point at
   `hardcoded (no retrieval, no LLM)`. *"Irreversible harm, so no model touches
   it."*
2. Type **`what does the Factories Act say the factory must do`**. Point at
   `RULE1_repealed_dropped`. *"That chunk was the top hit at 0.786, the highest
   score in the project. It is a repealed Act. My filters never look at the
   score."*
3. *"And nothing here verifies the advice is legally correct, which is why a
   lawyer has to sign it off."*

That is the project.

## Questions on this section

1. The server dies thirty seconds before you present. What do you switch to, and
   what does it still demonstrate?
2. Why open with the settlement-pressure example rather than a compensation
   question?
3. The honest close gives away two weaknesses. Why is that stronger than leaving
   them out?

---

<a name="24-glossary"></a>

# 24. Glossary and references

## 24.1 Glossary, in plain words

### Machine learning and NLP

| Term | Plain meaning |
|---|---|
| **Large language model (LLM)** | A program trained on huge amounts of text to predict the next word. At scale that produces something that writes fluently and follows instructions. |
| **Hallucination** | When a model states something false as if it were certain. It has no internal signal separating "I know" from "I am inventing". |
| **Embedding** | A list of numbers representing a piece of text, arranged so similar meanings get similar lists. Here, 384 numbers. |
| **Vector** | The list of numbers itself. Think of it as coordinates in a space with many axes. |
| **Unit-norm** | A vector whose length is exactly 1. The encoder here produces these, which is what makes the distance-to-cosine conversion valid. |
| **Cosine similarity** | Closeness measured by the angle between two vectors, ignoring length. 1 is identical direction, 0 unrelated. |
| **Squared L2 distance** | Straight-line distance squared. What ChromaDB reports by default. |
| **Transformer** | The neural network design behind modern language models. Lets every part of the input look at every other part. |
| **BERT** | An early transformer for understanding text rather than generating it. all-MiniLM is a cut-down version. |
| **Mean pooling** | Averaging the per-word vectors into one vector for the whole text. |
| **Token** | Roughly four characters of English. The unit models and rate limits count in. |
| **Reasoning tokens** | Hidden thinking some models generate before the visible answer. They cost budget and never appear in the output. |
| **Temperature** | How much randomness in word choice. 0 is most predictable; this project uses 0.2. |
| **Fine-tuning** | Further training a pre-trained model on your own data. **Not done here.** |
| **Zero-shot / few-shot** | Asking a model to do something with no examples, or with a handful in the prompt. The classifier here is few-shot, with 15 examples. |
| **Cross-encoder** | A model that reads a question and a passage together and scores the pair. More accurate than embeddings, far slower. Not used here. |
| **BM25** | A keyword-based ranking method, older than embeddings. Not used here. |

### Retrieval

| Term | Plain meaning |
|---|---|
| **RAG** | Retrieval-augmented generation. Search documents, then have a model answer from what was found. |
| **Corpus** | The document collection being searched. |
| **Chunk** | One passage from a document, small enough to embed. Here, one legal provision. |
| **Chunking** | Splitting documents into chunks. This project does it by hand-placed markers. |
| **Vector database** | Stores embeddings and finds the nearest ones to a query quickly. |
| **Top-K** | How many passages to retrieve. Here, 5. |
| **Approximate nearest neighbour (ANN)** | Finding close vectors fast by not checking every one. Irrelevant at 31 vectors. |
| **HNSW** | A graph structure commonly used for ANN. Chroma's documented default. |
| **Reranking** | Retrieving many passages, then reordering the best few with a more accurate model. Not used here. |
| **Ingestion** | The build step: parse documents, embed them, write them to the database. |
| **Groundedness** | Whether a claim in the answer actually appears in the retrieved source. |

### This project's own vocabulary

| Term | Meaning here |
|---|---|
| **Gate** | A filter on metadata that runs before similarity is consulted. |
| **RULE 1 to RULE 7** | The seven retrieval rules in `metadata_schema.md`. 1, 2 and 5 are in `apply_filters`; 3, 4 and 6 in `answer_constraints` and `resolve`; 7 is the similarity floor. |
| **CHECK1 to CHECK4** | The output validator's checks: contact details, ungrounded figures, ungrounded citations, and logging the refusal. |
| **Blocker** | A chunk marked `UNVERIFIED_BLOCKER`. Its presence forbids the answer from stating any figure. |
| **Handoff** | The refusal message plus a real legal-aid phone number. Every non-answer path produces this. |
| **Holding message** | "One moment, I'm checking this against the law", sent before the slow part begins. |
| **Sphere** | Which government's rules apply: national, central or state. A Central-sphere rule is wrong for a Ludhiana factory. |
| **Provenance** | The record of which law produced which answer and which rules fired. |
| **Pre-empt** | A check that short-circuits everything after it. Settlement pressure is pre-empted before retrieval. |

### Indian legal terms

| Term | Plain meaning |
|---|---|
| **FIR** | First Information Report. The police document that formally starts a criminal case. |
| **Inquest** | The official investigation into a death, including the post-mortem. |
| **Post-mortem** | Medical examination of the body to establish cause of death. The most time-critical step. |
| **Thana** | Police station. |
| **Thekedar** | Labour contractor. A worker hired through one has a different chain of liability. |
| **Lakh** | One hundred thousand. "2 lakh" is 200,000 rupees. |
| **Gazette** | The government's official publication. The authoritative text of a law. |
| **Repealed** | Cancelled. No longer law. |
| **In force** | Currently valid law. |
| **Primary source** | The statute itself, as opposed to commentary about it. |
| **Full and final** | A settlement framed as closing the claim permanently. |
| **ESI** | Employees' State Insurance. A state scheme; whether it covers the worker changes the whole compensation route. |
| **DLSA** | District Legal Services Authority. Free government legal aid. The one contact this bot gives out. |
| **BNSS / BNS** | Bharatiya Nagarik Suraksha Sanhita and Bharatiya Nyaya Sanhita, 2023. Replaced the Criminal Procedure Code and the Indian Penal Code. |
| **OSHWC Code** | Occupational Safety, Health and Working Conditions Code, 2020. Replaced the Factories Act 1948. |
| **Code on Social Security, 2020** | Replaced the Employees' Compensation Act 1923. Chapter VII is the compensation chapter. |

### Engineering

| Term | Plain meaning |
|---|---|
| **Deterministic** | Same input, same output, every time. No model involved. |
| **Idempotent** | Doing it twice has the same effect as doing it once. Why a webhook retry cannot produce two answers. |
| **HMAC** | A cryptographic signature proving a message came from someone holding the shared secret. |
| **Constant-time comparison** | Comparing secrets without leaking information through how long it takes. |
| **Webhook** | A URL a provider calls when something happens. |
| **Sliding window** | Counting events over a moving time period, here 60 seconds. |
| **Exponential backoff** | Waiting longer after each successive failure. |
| **Upsert** | Insert or update. Notably, it never deletes. |
| **Regex** | Regular expression. A pattern for matching text. |
| **Lookaround** | A regex feature asserting what is beside a match without consuming it. Used so `50` is not satisfied by `150`. |
| **Frontmatter** | Structured fields at the top of a markdown file, between `---` markers. |
| **Wilson interval** | A way of putting a confidence range around a proportion, reliable on small samples where the simple formula is not. |
| **Rule of three** | With zero failures in n trials, the 95% upper bound on the failure rate is about 3/n. |
| **Ablation study** | Measuring a system with a component removed, to see what that component contributed. |

## 24.2 References

### Models

| Model | Where |
|---|---|
| all-MiniLM-L6-v2 | `https://huggingface.co/sentence-transformers/all-MiniLM-L6-v2` |
| openai/gpt-oss-120b | `https://huggingface.co/openai/gpt-oss-120b` |
| openai/gpt-oss-20b | `https://huggingface.co/openai/gpt-oss-20b` |

### Libraries

| Library | Where |
|---|---|
| sentence-transformers | `https://www.sbert.net` |
| ChromaDB | `https://docs.trychroma.com` |
| FastAPI | `https://fastapi.tiangolo.com` |
| PyTorch | `https://pytorch.org` |

### APIs

| Service | Docs |
|---|---|
| Groq | `https://console.groq.com/docs` |
| Meta WhatsApp Cloud API | `https://developers.facebook.com/docs/whatsapp/cloud-api` |
| Twilio WhatsApp | `https://www.twilio.com/docs/whatsapp` |
| ngrok | `https://ngrok.com/docs` |
| Render | `https://render.com/docs` |

### Papers and methods behind the techniques

| Idea | Paper |
|---|---|
| Retrieval-augmented generation | Lewis et al., 2020, *Retrieval-Augmented Generation for Knowledge-Intensive NLP Tasks* |
| Sentence embeddings via a bi-encoder | Reimers and Gurevych, 2019, *Sentence-BERT* |
| The transformer architecture | Vaswani et al., 2017, *Attention Is All You Need* |
| BERT | Devlin et al., 2019, *BERT: Pre-training of Deep Bidirectional Transformers* |
| MiniLM distillation | Wang et al., 2020, *MiniLM* |
| Approximate nearest neighbour with HNSW | Malkov and Yashunin, 2018, *Efficient and robust approximate nearest neighbor search using HNSW graphs* |
| Confidence intervals on proportions | Wilson, 1927, *Probable Inference, the Law of Succession, and Statistical Inference* |
| The rule of three | Hanley and Lippman-Hand, 1983, *If nothing goes wrong, is everything all right?* |

These are the standard references for the methods used. **This project did not
implement any of them from a paper**; it used library implementations. They are
listed so the vocabulary can be traced to its source.

### Legal sources in the corpus

| Source | Citation |
|---|---|
| Compensation | Code on Social Security, 2020 (Act 36 of 2020), Chapter VII and Sixth Schedule. In force 21 Nov 2025. |
| FIR and inquest | Bharatiya Nagarik Suraksha Sanhita, 2023; Bharatiya Nyaya Sanhita, 2023. In force 1 Jul 2024. |
| Employer duties | Occupational Safety, Health and Working Conditions Code, 2020 (Act 37 of 2020). In force 21 Nov 2025. |
| Accident notification | OSH and WC (Central) Rules, 2026, G.S.R. 345(E), 8 May 2026. |
| Repealed, kept for context | The Factories Act, 1948. Repealed 21 Nov 2025. |

### This project's own documents

| File | What it holds |
|---|---|
| `CLAUDE.md` | Context for a new session. The traps and measured results. |
| `PROGRESS_SUMMARY.md` | The whole story in one page, including the source audit. |
| `metadata_schema.md` | Field definitions and the seven retrieval rules. |
| `LEGAL_PARTNER_CHECKLIST.md` | What a lawyer must sign off. |
| `NOTES_engineering_log.md` | The measurement log, including the threshold experiments. |
| `TASK1_ANSWERS.md` | The eight cases before the validator, verbatim. |
| `TASK_A_ANSWERS.md` | The same eight after it. |
| `live_run.json` | The current recorded run with full provenance. |
| `REQUIREMENTS_VS_DELIVERED.md` | Brief against plan against what exists. |
| `chunk_manifest.json` | Every indexed chunk and its metadata. |

## Questions on this section

1. What is the difference between a bi-encoder and a cross-encoder, and which
   does this project use?
2. What does "sphere" mean in Indian labour law, and which value does the
   retrieval gate drop by default?
3. The references list papers the project never implemented. Why list them at
   all?

---

<a name="answers-to-the-section-questions"></a>

# Answers to the section questions

## Section 1, Summary

**1. Why can a similarity threshold not be used to decide scope? Give the
measurement.**
Because the bands are inverted. "What is the weather in Ludhiana" scores 0.6684
against this corpus while "how much money will we get exactly", which must be
answered, scores 0.6078. Both are above the 0.55 floor. No threshold keeps one
and drops the other, so scope needs a classifier.

**2. What is the single most dangerous passage, and what stops it from being
used?**
The Factories Act 1948 chunk. On the question that names that Act it ranks #1 at
0.7863, the highest score anywhere in the suite. `apply_filters` drops it on
`status == "repealed"` without ever reading the score, and records
`RULE1_repealed_dropped` in the trace.

**3. Name two of the four things blocking a real deployment.**
Any two of: no hosted instance, because the free tier forces a weaker encoder;
WhatsApp wired but never tested end to end; two figures in the compensation
formula that live in government notifications nobody has found; and no legal
sign-off, which is the real blocker.

## Section 2, Problem statement

**1. What is the sphere concept, and why does it change what can be retrieved?**
Some Indian labour rules are made by the Central Government and apply only to
establishments it controls, such as mines and railways; others apply through the
state. A Central-sphere rule is simply wrong for a Ludhiana garment factory, so
RULE 5 drops Central-sphere chunks unless the case is confirmed to be one.

**2. What is missing from the compensation calculation, and why refuse rather
than estimate?**
The formula is in section 76 (half of monthly wages times an age factor), but the
minimum amount under s.76(1)(a) and the wage ceiling under s.76(3) are set by
government notifications not in the Act and not found. Without them any total is a
guess, and a family that accepts a settlement based on a wrong figure often
cannot undo it.

**3. Why no conversation memory? Name the specific risk.**
The whole design rests on the model seeing nothing but retrieved, verified law.
Earlier turns are unverified text: the family's own guesses about their case, and
anything a stranger forwarded them. Feeding those back in would put unchecked
content into the context an answer is built from.

## Section 3, Basics

**1. Why is `1 - distance/2` valid, and what does it depend on?**
It depends on the encoder emitting unit-norm vectors. If both have length 1, then
the squared L2 distance expands to `1 + 1 - 2cos`, which is `2 - 2cos`.
Rearranging gives `cos = 1 - d/2`. If the vectors were not normalised the
conversion would be wrong.

**2. Why hand-marked chunks? Give the safety reason.**
So each chunk carries its own verification level. One source file can hold a
provision that is fully verified and another whose figures are not; automatic
splitting would mix them into one chunk and the figure gate could not refuse at
the level of a single fact.

**3. Why does the classifier fall back to RAG rather than a handoff?**
Because retrieval and the metadata gates refuse safely on their own, whereas a
handoff triggered by a transport blip silences a family who asked a real
question. The one intent where a miss is unrecoverable, settlement pressure, is
already caught by the offline keyword layer above that line.

## Section 4, Models and algorithms

**1. Why would BM25 have made the headline failure worse?**
Because "Factories Act" appears literally in the repealed chunk. Keyword search
would rank it even more strongly than semantic search does, so the dead-law
problem gets worse, not better. It is an argument for the metadata gates, not
against embeddings.

**2. Two reasons the validator is regex, and the one thing it cannot check.**
An LLM judge shares the failure mode of the thing it is judging, and the three
checks are exactly what regex is good at: a digit run, a string match, a numeric
comparison. It cannot check truth. An answer citing section 6 accurately but
describing its effect wrongly passes everything.

**3. Why was `max_tokens = 20` not enough, and what did it look like?**
gpt-oss models generate hidden reasoning tokens that come out of the same budget
and never appear in the content field. When the reasoning ran long the budget was
gone, so the API returned HTTP 200 with `finish_reason: length` and an empty
content. From outside it looked exactly like the network being down.

## Section 5, Data

**1. Why is 8 of 8 not 100% accuracy?**
Two reasons. The 95% interval on 8 of 8 is 67.6% to 100%. And the corpus was
tuned against those cases: the s.76 chunk was rewritten specifically because it
ranked seventh on one of them. They are not held out, so performance on them
overestimates performance on unseen questions.

**2. Why reject an unrecognised `status` rather than defaulting it?**
Because a chunk that cannot be classified is exactly the chunk you do not want
silently entering a legal corpus. Defaulting to `unknown` would let a typo
produce a chunk whose legal status nobody has established, and the gates read
that field to decide whether it can be used.

**3. Name the three never-filled columns and why that is a decision.**
`victim_name`, `factory_name`, `incident_date`. They pair with document
generation, which is not built. Extracting personal details with no consumer for
them is collecting data because the column exists, and a log holding a grieving
family's details becomes a liability the moment it is copied anywhere.

## Section 6, Training

**1. A reason for not fine-tuning that is not about data or compute.**
It would not fix the actual problem. Fine-tuning changes tendencies, not
guarantees. A fine-tuned model would still have no mechanism *preventing* an
invented phone number, it would just do it less often, and "less often" is not
the standard. It would also make the system less inspectable: "the model learned
not to do that" is not something a legal partner can check.

**2. The s.76 chunk ranked #7. What went wrong, and why fix the corpus?**
With `TOP_K = 5`, rank 7 means absent. The figure gate reads the metadata of
retrieved chunks, so an absent blocker means the gate never arms and the model is
free to state a figure. Raising `TOP_K` would have dragged four more marginal
chunks into every prompt on a tight token budget, so the chunk was rewritten
instead and now ranks #1.

**3. The ONNX encoder passed the whole suite. Why reject it?**
Because the safety margin collapsed invisibly. It truncates at 128 tokens, 28 of
31 chunks are longer, two thirds of the corpus is never embedded. The lowest
in-scope score fell to 0.2058 against a 0.20 floor: a margin of 0.006 against
0.048 on the real encoder. Nothing was refused, so nothing failed, but any corpus
edit would push a real question under the line with no visible symptom.

## Section 7, Architecture

**1. Why share `apply_filters` between ingest and query?**
Because the gate must behave identically whether a chunk is being indexed or
retrieved, and two copies of a safety rule drift. `to_chunk()` rebuilds a `Chunk`
from Chroma's flat metadata specifically so the same function can be reused
unchanged.

**2. Top hit 0.7863, answer built from 0.7753. What happened?**
The top hit was the repealed Factories Act chunk. `RULE1` dropped it on its
`status` field, without reading its score, leaving four survivors. The best
survivor was `which_law_applies_now` at 0.7753, and the similarity floor was then
applied to that rather than to the discarded top hit.

**3. Why one lock per number rather than one global lock?**
Distressed people send several short messages in a row. Without per-sender
ordering, "the owner is offering us money" and "what should we do" can be
answered out of order, so the settlement warning arrives second. A global lock
would fix that but would also serialise unrelated people, so different senders
still run in parallel.

## Section 8, Code walkthrough

**1. Why do the quantifiers differ in `answer_constraints`?**
Citations use `all(... == "primary")` because one secondary source in the context
is enough to make a section number unverifiable. Figures use `not any(... ==
"UNVERIFIED_BLOCKER")` because one blocker chunk is enough to make a total a
guess. Each quantifier is set to whichever direction fails closed.

**2. What breaks if `_NUMBER` does not have to end on a digit?**
It captures trailing punctuation. "Sanhita, 2023, the police" yields `"2023,"`
with a comma attached, which then fails the verbatim grounding check against the
context, and a correct answer is refused over a punctuation mark.

**3. Why does the per-sender lock not cover the case-ID collision?**
Because the colliding writes come from *different* senders, which is exactly the
case the per-sender lock deliberately allows to run in parallel. Two senders both
read `COUNT(*)` as the same value and both built LDH-1001. It needs a separate
process-wide write lock.

## Section 9, Worked example

**1. Why could no threshold have produced that outcome?**
Because the dangerous chunk scored *highest*, at 0.7863, above the 0.7753 the
answer was actually built from. Any threshold low enough to keep the good chunk
keeps the repealed one too. Thresholds work when bad things score low.

**2. What was wrong with the fifty-per-cent answer, and why fix the corpus?**
Nothing was legally wrong. The corpus wrote the figure as "fifty per cent" in
words and the model wrote the numeral `50`, so CHECK2's verbatim comparison found
no match. Teaching the validator that "fifty" and "50" are equivalent would make
it start interpreting, and a verbatim check is the only kind that cannot itself
be fooled. The corpus now writes both forms.

**3. Why append the contact after validation?**
Because the number contains a ten-digit run, which CHECK1 would reject. More
importantly it means the string never enters the model's context, so there is no
mechanism by which the model could alter it.

## Section 10, Evaluation

**1. The interval on 22 of 22, and what it means.**
85.1% to 100%. It means the true routing accuracy could plausibly be as low as
86%, so roughly one message in seven could be misrouted and this test would still
come back perfectly clean.

**2. Which is sacrificed, precision or recall, and at what cost?**
Recall is sacrificed for precision. A false negative costs a handoff: the family
gets a real phone number instead of an answer. A false positive costs a
confidently wrong legal answer that someone may act on irreversibly. The costs
are asymmetric, so the system refuses more than it needs to.

**3. Two unmeasured things, and which sign-off covers.**
Any two of: legal correctness of answers, performance on held-out questions, real
user outcomes, Devanagari and Gurmukhi input, sustained load, answer
helpfulness, adversarial phrasing. Legal sign-off covers the first, and only the
first.

## Section 11, Design decisions

**1. Why not use Chroma's `where` filter?**
It would move the filter from readable Python into a database query, and the drop
would stop appearing in the rules list that travels with the answer. The project
trades one wasted retrieval slot for a refusal that is visible, testable and
loggable, because inspectability is the whole argument.

**2. Which decision costs the most usability, and why accept it?**
No conversation memory. "What about the other thing?" cannot work and the family
must restate context every message. Accepted because the design rests on the
model seeing nothing but verified law, and earlier turns are unverified text,
including anything a stranger forwarded them.

**3. Why fall back to RAG, and what makes it safe?**
Because a handoff on a network blip silences someone who asked a real question.
It is safe because the metadata gates and the validator still apply downstream,
and because the one irreversible intent is caught by the offline keyword layer
that runs before any network call.

## Section 12, Bugs

**1. The shared shape, with two examples.**
Silent failure producing plausible output. Examples: upsert left a deleted chunk
still retrievable; the fallback encoder returned real-looking scores while two
thirds of the corpus was unembedded; the classifier returned HTTP 200 with empty
content; an empty environment variable looked like a set one; Twilio recorded
delivery failures the application believed were successes.

**2. The empty-content mechanism, and why 256 for five tokens.**
Reasoning tokens come out of the same `max_tokens` budget and never appear in the
content field. With 20, long reasoning consumed the whole allowance before any
visible output, so the API returned success with nothing in it. 256 leaves room
for the reasoning plus the label.

**3. Why the per-sender lock did not prevent it.**
It deliberately allows different senders to run in parallel, and the collision was
between two different senders. Both read `COUNT(*)` as the same number and both
constructed LDH-1001.

## Section 13, Improvements

**1. Why is case 7 getting longer an improvement?**
Because at stage 1 the weather question reached the answer model and was paid
for; the 18 words were a model-generated refusal. At stage 3 the classifier stops
it before retrieval, so the 44 words are a handoff that costs nothing. A longer
free message beats a shorter one that burns a token slot.

**2. What stage does "87 to 144, down from 165 to 268" skip?**
The middle one. After the validator was added but before the length rules were
tightened, answers ran 116 to 265 words. Both quoted endpoints are real, but the
sequence was 165 to 268, then 116 to 265, then 87 to 144.

**3. What does the git history tell you?**
That it is not the project timeline. There are 8 commits starting 13 September,
but the recorded runs are dated 18 August and most source files were last written
22 to 23 August. The repository was created long after the work started, so file
dates and dated write-ups are the better record.

## Section 14, Testing

**1. What does testing against the published algorithm catch?**
An implementation that is wrong in the same way as its test. Testing a signature
check against itself would pass even with the algorithm implemented backwards,
and the signature check is the security boundary of the whole service.

**2. Which case fails without `LIVE_CLASSIFIER=1`, and why?**
Any case expecting `settlement_pressure`. It is exempt because the offline
keyword layer is deterministic and needs no network, so there is no excuse for
skipping it, and settlement pressure is the one intent where a miss is
irreversible.

**3. The most thinly tested critical component, and two tests it needs.**
The output validator. It needs direct unit tests on its regular expressions: a
digit run of exactly six against exactly seven, a number appearing only as a
substring (50 inside 150), `s.85(4)` against `Section 85(4)`, and the comma case
that keeps 15,000 from reading as a phone number.

## Section 15, Frontend

**1. What is wrong with a conversation-only demo?**
The viewer has to take the answer on trust, which is the exact posture this
project argues against. The trace panel lets them see the route, the rules that
fired and the chunks with scores, so they can check *why* an answer was produced
or withheld.

**2. Why do two of six buttons show refusals?**
Because the refusals are the interesting half. A demo that only shows successful
answers has shown the part any RAG tutorial produces and skipped everything this
project added.

**3. Why no streaming? The safety reason.**
The validator operates on the complete generation. Streaming would show the
family text that has not yet been checked, and text that may be discarded
entirely once the validator runs.

## Section 16, Setup and deployment

**1. Render's free tier has enough memory. Why rule it out?**
Because it effectively forces Chroma's bundled ONNX encoder, which truncates at
128 tokens and leaves two thirds of the corpus unembedded, dropping the safety
margin from 0.048 to 0.006. Also no disk, so the index would rebuild on every
wake and the case-ID counter would restart, letting two families receive the same
reference number.

**2. Two reasons `ingest.py` is not in the build command.**
A build-time rebuild would write to the ephemeral filesystem rather than the
mounted disk, so the index would vanish. And rebuilding on every deploy re-embeds
31 chunks for no reason. It is run once from the shell after the first deploy.

**3. Page loads but every question fails. First check, and why it looks broken.**
Check the interpreter. The 3.11 on this machine has `fastapi` but not
`chromadb`, so the server starts and serves the page, then fails on every
question at retrieval. That reads as a broken bot rather than a missing wheel.

## Section 17, Security, privacy, ethics

**1. Why is the peer address alone not enough for `/health`?**
Because ngrok forwards to 127.0.0.1, so a tunnelled request from a stranger looks
loopback at the socket. The tunnel gives itself away with `X-Forwarded-*`
headers, so their absence is required as well as a loopback peer.

**2. What principle do the empty columns express?**
That you do not collect personal data because a column exists. `victim_name`,
`factory_name` and `incident_date` pair with document generation, which is not
built, so there is no consumer for them and they stay empty.

**3. English-only: technical reason and ethical cost.**
Technically, the validator checks the English answer, and translating after
validation would put unchecked words in front of a family. Ethically, the users
read Punjabi and Hindi more comfortably, so the people most in need of the service
get the least usable version, and that is an access failure rather than a feature.

## Section 18, Advantages, limitations, risks

**1. The most important limitation, and the only thing that addresses it.**
The validator checks syntax, not truth: an answer that cites a section accurately
but describes its effect wrongly passes every check. Only legal review addresses
it. No engineering change can.

**2. The upper bound on 0 of 8, and what it does to the claim.**
32.4% at 95% confidence. The data is consistent with the validator catching
nothing and eight lucky draws, so the claim has to be about the mechanism being
sound rather than about the rate being low.

**3. A fixed risk that would return without a persistent disk.**
Two families being given the same reference number. It was fixed with a
process-wide write lock, but on a host with no persistent disk the case database
resets on every wake and the counter starts again from LDH-1001.

## Section 19, Future scope

**1. What comes first, and why above every engineering improvement?**
Legal sign-off. It is the only item that changes what the project *is*;
everything else improves a thing that cannot be used. The validator cannot tell
whether the prose is a correct reading of a provision, and no engineering changes
that.

**2. Why is caching answers unsafe, and what must be in the key?**
Because a cached answer is served without the gates re-running against a
possibly-edited corpus, and the gates running against the current corpus is the
entire guarantee. The cache key would need a corpus version;
`chunk_manifest.json` already provides a natural one.

**3. The most useful monitoring signal, and where the data already is.**
Refusal rate by check type. A rising CHECK2 rate means the corpus is drifting
from how people actually phrase things. The data already exists in
`refusals.jsonl`, which records the question, the check and the offending items.

## Section 20, Methods glossary

**1. The chunking's proper name, and the usual approach.**
Semantic or structure-aware chunking, on hand-placed `## chunk:` markers. The
usual approach is fixed-size or recursive character splitting with overlap.

**2. What breaks if the limiter records usage after the request?**
Two callers arriving together would both see an empty window and both fire,
because neither has recorded anything yet. Reserving before sending means the
second caller sees the first one's reservation and waits.

**3. The technique for comparing the system against itself without the safety.**
An ablation study. Here it is section 10.3: the same corpus and model with the
gates, classifier and validator removed, which is also exactly what a standard
RAG tutorial produces.

## Section 21, Interview questions

**1. Correct "your validator guarantees the answers are correct" in two
sentences.**
It guarantees what the system cannot emit: no contact details, no ungrounded
figures, no invented citations. It says nothing about whether the prose is a
correct reading of the provision, which is a truth check it cannot perform and
the reason a lawyer still has to sign off.

**2. The first caveat to volunteer about 22 of 22.**
That the 95% confidence interval is 85% to 100%, and that I wrote the 22 test
messages myself. Both matter more than the headline number.

**3. The best answer to "is this project finished".**
No. It works end to end on a laptop and has never sent a message to a real
family. Four things block that, and the real one is that no lawyer has signed it
off.

## Section 22, Resume

**1. Why avoid "eliminated hallucinations"?**
Because it is falsifiable in one follow-up. The measurement is zero fabricated
contacts in eight cases, with a 95% upper bound of 32.4%, and only for contact
details rather than hallucination in general. The honest version is stronger: I
measured a specific failure, bounded it deterministically, and can state my
confidence.

**2. What does "metadata gates before similarity scoring" mean, and why is word
order load-bearing?**
It means filters on structured fields such as `status: repealed` run before the
relevance score is consulted. The order is the entire claim: the repealed chunk
scores highest, so a gate applied after scoring would already have lost, and no
threshold could recover.

**3. Why does an off-topic question score higher? Two sentences.**
The encoder measures general topical overlap, and "Ludhiana" runs through a
corpus about Ludhiana factories, so a weather question about Ludhiana looks
related. It is not measuring whether the question can be answered from the text,
which is the thing that actually matters.

## Section 23, Demo script

**1. The server dies before you present. What do you switch to?**
`demo.html`, which replays all eight recorded runs with their full pipeline
traces and needs no server, no API key and no internet. It still demonstrates the
gates firing, the settlement pre-empt and the validator, which is most of the
argument.

**2. Why open with settlement pressure?**
It returns instantly because no model is involved, so there is no dead air at the
start. And its trace is the clearest single illustration of the design: hardcoded
route, offline keyword match, no retrieval, no LLM.

**3. Why is giving away two weaknesses stronger?**
Because both are discoverable in one follow-up question, so volunteering them
converts a vulnerability into evidence of judgement. It also makes the narrow
claim that remains, about what the architecture structurally prevents, far more
credible.

## Section 24, Glossary and references

**1. Bi-encoder against cross-encoder, and which is used.**
A bi-encoder embeds the question and each passage separately and compares the
vectors, which is fast and lets you precompute. A cross-encoder reads the pair
together and scores it, which is more accurate and far slower. This project uses
a bi-encoder, all-MiniLM-L6-v2.

**2. What is sphere, and which value is dropped by default?**
Which government's rules apply: `national`, `central` or `state`. RULE 5 drops
`central` by default, because Central-sphere rules apply only to establishments
the Central Government controls, which a Ludhiana garment factory is not.

**3. Why list papers the project never implemented?**
So the vocabulary can be traced to its source. The project used library
implementations rather than building from the papers, and saying so prevents the
reference list from implying work that was not done.

---

<a name="appendix-verification"></a>

# Appendix: what was verified, and what was not

Written so a reader can tell how much weight each claim in this guide carries.

## A.1 How the claims were checked

Everything marked `[run]` was measured on 27 December 2026 on the machine the
project lives on, using `py -3.14`. Nothing in this guide is recalled or
estimated.

| Check | Method | Result |
|---|---|---|
| All test suites | Ran all six, full output captured | 101 PASS, 0 FAIL, 18 skip |
| Live classifier matrix | `LIVE_CLASSIFIER=1 py -3.14 test_classify.py` (billed) | 22 of 22, perfect diagonal |
| Groq credentials | Read-only `GET /v1/models` | Authenticated, both models visible. **No value printed.** |
| Corpus size and metadata | `py -3.14 ingest.py --dry-run` | 31 chunks, 0 refused |
| The two headline scores | Direct query bypassing the classifier | Repealed chunk #1 at 0.7863; weather 0.6684 vs 0.6078 |
| The full 10-stage trace | Purpose-written script, real pipeline | Captured in section 9 |
| Chunk token lengths | HuggingFace tokenizer, same one the encoder uses | 28 of 31 over the 128-token window |
| Response latency | Live server, three real questions | 118 ms / 365 ms / 1,577 ms |
| The logged refusal | Replayed against today's corpus | Now passes; the corpus fix worked |
| Module dependency graph | AST parse of every import | Matches the diagram in section 7 |
| Constants and counts | 26 values read from the modules themselves | 26 of 26 match this guide |
| Confidence intervals | Wilson score, computed not quoted | Reported in section 10 |
| Credentials in files | Every git-tracked file searched for the live values | See A.4 |

## A.2 What could not be verified

Listed plainly. These are gaps, not details.

| Claim or area | Why it could not be checked |
|---|---|
| **Whether any answer is legally correct** | Requires a lawyer. Nothing in the system or this guide establishes it. This is the project's central limitation. |
| **The two missing notification figures** | The minimum amount under s.76(1)(a) and the wage ceiling under s.76(3) are set by Central Government notifications that were searched for and not found. |
| **WhatsApp delivery end to end** | Never tested. Credentials are present and the right shape, but the access token may be a 24-hour API Setup token rather than a System User token, and Meta's callback URL points at an ngrok domain belonging to a different account. |
| **Twilio free-form delivery** | Structurally blocked. A trial account cannot send free-form text at all (error 21654), only pre-approved templates. |
| **Behaviour under real load** | Never tested with concurrent users. The concurrency defects in section 12 were found by reading, not by load testing. |
| **Devanagari or Gurmukhi input** | The keyword file holds 26 Indic phrases, but no test sends a message written in either script. |
| **The original "3 of 6" fabrication figure** | CLAUDE.md records "3 of 6 answers". The recorded run shows 3 of 8 cases (1, 3 and 6). The denominator 6 could not be reconstructed, so this guide uses 3 of 8 throughout. |
| **Whether the tone is right for a grieving family** | No affected family has been spoken to. The reasoning about grief, literacy and message length is inference from context, not research. |
| **Render deployment** | `render.yaml` is written and the host limits are documented from Render's published tiers, but nothing has been deployed. |
| **The project timeline before 13 September 2026** | The repository was created long after the work started. File modification dates and dated write-ups are the only record of the earlier period. |

## A.3 Where the code and the notes disagree

Found while writing this guide. **The code is treated as correct** and the notes
as stale, except where stated. Items 1 and 2 have since been fixed; the rest are
recorded here so the next person is not misled.

| # | Disagreement | What is actually true |
|---|---|---|
| 1 | `query.py:57` and `query.py:572` said the ONNX fallback truncates at **256 tokens** | It is **128**, as `ingest.py:56` states and `tokenizer.json` confirms. Line 572 printed the wrong number to the user at runtime. **Fixed on 27 December 2026**: the comment now carries the correction and its date, and the runtime warning at `query.py:577` says 128 and adds that 28 of the 31 chunks exceed the window, so about two thirds of the corpus goes unembedded. All five offline suites still pass, 101 assertions unchanged. |
| 2 | `README.md` said to install on "3.11 or 3.12, 3.14 has no wheels for these yet" | Backwards. 3.14 has the wheels; the 3.11 on this machine is uv-managed and the `py` launcher will not select it. **Fixed in the README as part of this work.** |
| 3 | `server.py:5` and `test_server.py:3` still say `py -3.11` | That command selects nothing on this machine and exits non-zero. Not changed: they are comments in files outside this task's scope. |
| 4 | CLAUDE.md: "Fabricated contacts, prompt rules only: 3 of 6 answers" | The recorded run shows 3 of 8 cases. The denominator 6 cannot be reconstructed. |
| 5 | CLAUDE.md: "Weather 0.653 vs a real one 0.598" | Those compare the weather question's best hit against the real question's *third* hit. Best against best is **0.6684 vs 0.6078**, which this guide uses. |
| 6 | CLAUDE.md: answer length "87 to 144, down from 165 to 268" | Skips the middle stage. The real sequence is 165 to 268, then 116 to 265, then 87 to 144. |
| 7 | `PROGRESS_SUMMARY.md`, `TASK_A_ANSWERS.md` and `ingest.py:420` say the corpus is **28 chunks** | It is **31**. The corpus grew after the recorded runs, which is why `live_run.json` scores sit slightly below those in `NOTES_engineering_log.md` for the same cases. |
| 8 | `test_classify.py:182` prints "set GROQ_API_KEY to run them" | The real gate is `LIVE_CLASSIFIER=1`, and the key is already set. The message sends the reader to the wrong switch. |
| 9 | `.env.example` documents neither `CHROMA_PATH` nor `CASES_DB_PATH` | Both are read by `config.py` and both are set by `render.yaml`. |
| 10 | No `LICENSE` file exists | The guide's licence section describes the position rather than citing a file, because there is no file to cite. |

## A.4 Credentials check

Every file git tracks was searched for the live values of all seven credentials
(`GROQ_API_KEY`, the four `WHATSAPP_*` values, and the two `TWILIO_*` values).
**No value was printed at any point**, by shape comparison only.

**Two findings, both now cleared from the working tree:**

`RESTART_GUIDE.md` and `SETUP_GUIDE.md` contained the live
`WHATSAPP_VERIFY_TOKEN` (28 characters) and `WHATSAPP_PHONE_NUMBER_ID` (16
digits), written in as worked examples. Both files have been in the repository
since the initial commit, and the repository is **public on GitHub**. Both values
have been replaced with placeholders.

What this does and does not mean:

- The **access token** and **app secret**, which are the values that actually
  matter, were never in any tracked file. They are only in `.env`, which is
  gitignored.
- The **phone number ID** is an identifier rather than a secret. Anyone who
  receives a message from the number can obtain it.
- The **verify token** is a genuine shared secret, though a narrow one: Meta
  sends it back once, when a callback URL is first registered, to prove the
  registrant controls the app. On its own it does not grant access to anything.
- Because the repository is public and the values were pushed, removing them from
  the files does not un-publish them. GitHub keeps the old commits reachable, and
  forks and clones keep their own copies. **Rotating the verify token in the Meta
  dashboard is the actual fix**, and only the project owner can do that.

`.env` is not tracked. `.env.example` is tracked and contains no values.

## A.5 What this guide leaves out

- **The contents of `.env`.** Deliberately. The settings are documented by name
  and shape in section 16; no value appears anywhere.
- **Line-by-line commentary on every function.** Section 8 covers every module
  and the functions that carry a decision. The rest are read directly.
- **The full text of the corpus.** Section 5 describes the sources and their
  verification state. `knowledge_base/` holds the text.
- **Instructions for weakening any safety check.** None of the gates, the
  classifier fallback or the validator are documented in a way that explains how
  to turn them off, because the point of the project is that they cannot be.
- **A reproducible benchmark harness.** The measurements in this guide were taken
  with purpose-written scripts that were not kept. The commands that reproduce
  each one are given, but there is no single script that regenerates the whole
  table. Section 19 lists building one as overdue work.

---


*End of guide.*
