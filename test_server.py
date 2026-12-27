#!/usr/bin/env python3
"""
End-to-end webhook tests. Run: py -3.11 test_server.py

Drives the real FastAPI app with simulated Twilio requests. Nothing is sent and
no model is called — the transport and the pipeline are both stubbed — so this
proves the wiring rather than the answers, which the other suites cover.

Needs the full stack (fastapi, uvicorn, python-multipart, httpx, chromadb).
"""

import base64
import hashlib
import hmac
import os
import tempfile

TOKEN = "test_auth_token_not_real"
os.environ["TWILIO_ACCOUNT_SID"] = "AC" + "0" * 32
os.environ["TWILIO_AUTH_TOKEN"] = TOKEN
os.environ["TWILIO_WHATSAPP_FROM"] = "whatsapp:+14155238886"

# Give Meta its own test credentials rather than inheriting the real ones.
#
# This is the cause-level fix for the bug the sender stubs below treat. Every
# import here runs config.load_env(), which pulls the LIVE WhatsApp token and
# Groq key out of .env into os.environ for the whole run. That is what made
# server.transport() flip from Twilio to Meta the day .env was filled in, and
# it is what made a unit test one missing stub away from messaging a real
# phone. Pinned values here mean the suite tests the same wiring on every
# machine, whatever .env happens to hold. test_meta.py already does this.
os.environ["WHATSAPP_PHONE_NUMBER_ID"] = "123456789012345"
os.environ["WHATSAPP_ACCESS_TOKEN"] = "test_access_token_not_real"
os.environ["WHATSAPP_APP_SECRET"] = "test_app_secret_not_real"
os.environ["WHATSAPP_VERIFY_TOKEN"] = "test_verify_token_not_real"

# Keep the tracker out of the real cases.db.
#
# _handle_locked() calls tracker.connect(), get_or_create_case() and
# log_turn(), none of them stubbed - so every run of this suite was issuing a
# real LDH-xxxx case ID for the fake number below into the file a legal
# partner is meant to audit. Found one already there. tracker reads this at
# import, so it has to be set before "import server" below.
os.environ["CASES_DB_PATH"] = os.path.join(
    tempfile.gettempdir(), "fsb_test_cases.db"
)

# Removed at startup so the run is deterministic. Otherwise the suite's result
# depends on whether a previous run left the file behind: the FIRST message
# from a sender creates the case and the answer then carries a reference
# number, and every later one does not.
if os.path.exists(os.environ["CASES_DB_PATH"]):
    os.remove(os.environ["CASES_DB_PATH"])

import meta_whatsapp  # noqa: E402
import query  # noqa: E402
import server  # noqa: E402
import whatsapp  # noqa: E402
from fastapi.testclient import TestClient  # noqa: E402

FAILS = 0
SENT: list[tuple[str, str]] = []


def check(name, cond):
    global FAILS
    print(("  PASS  " if cond else "  FAIL  ") + name)
    if not cond:
        FAILS += 1


# Stub the transport and the pipeline. load_env() would otherwise overwrite the
# test credentials above with whatever is in the real .env.
whatsapp.send = lambda to, body: SENT.append((to, body))
server.whatsapp.send = whatsapp.send
whatsapp.load_env = lambda *a, **kw: None

# Pin the transport instead of trusting server.transport() to choose Twilio.
#
# transport() returns "Meta when it is configured, Twilio otherwise", so
# patching only the Twilio sender left this suite silently depending on Meta
# being BROKEN. The day the four WHATSAPP_* values were filled in, transport()
# began returning meta_whatsapp, the patch above stopped being reached, SENT
# stayed empty, and the suite died on SENT[0] with an IndexError.
#
# The red test was the lesser problem. meta_whatsapp.send is a real POST to
# graph.facebook.com, so this suite had quietly started making live Cloud API
# calls against a production token. Stub that too: a unit test must never be
# one filled-in credential away from messaging a real phone.
server.transport = lambda: whatsapp
meta_whatsapp.send = whatsapp.send

_FAKE = query.Answer(
    text="Do not let the body go without a post-mortem.",
    route="RAG -> test",
    rules=["INTENT_body_postmortem:classifier"],
)


def fake_resolve(question, *, on_progress=None):
    if on_progress:
        on_progress(query.HOLDING)
    return _FAKE


server.query.resolve = fake_resolve

URL = "http://testserver/whatsapp"
# client=("127.0.0.1", ...) because /health returns its diagnostic detail only
# to a local request, and TestClient's default peer is the literal string
# "testclient", which is not a loopback address. This is what a browser on the
# laptop actually looks like to the server.
client = TestClient(server.app, client=("127.0.0.1", 50000))


def sign(form, url=URL):
    payload = url + "".join(f"{k}{form[k]}" for k in sorted(form))
    return base64.b64encode(
        hmac.new(TOKEN.encode(), payload.encode(), hashlib.sha1).digest()
    ).decode()


def post(form, signature=None):
    return client.post(
        "/whatsapp",
        data=form,
        headers={"X-Twilio-Signature": signature if signature is not None else sign(form)},
    )


print("\nunsigned requests are refused")
form = {"From": "whatsapp:+919876543210", "Body": "hello", "MessageSid": "SM_a"}
check("a forged request gets 403", post(form, signature="forged").status_code == 403)
check("nothing was sent for it", SENT == [])

print("\na properly signed message is answered")
SENT.clear()
r = post(form)
check("returns 200", r.status_code == 200)
check("returns TwiML", "<Response/>" in r.text)
check("two messages sent: holding, then answer", len(SENT) == 2)
check("holding message goes first", SENT[0][1] == query.HOLDING)
# This was a bare equality against _FAKE.text, and it passed only because the
# real cases.db already held this number from an earlier run, so is_new_case
# was False and no reference line was appended. The suite was reading leftover
# production state. With a fresh DB the case is always new, so assert what a
# family actually receives - answer first, reference number after it.
check("answer follows", SENT[1][1].startswith(_FAKE.text))
check("and a new case carries its reference number",
      "Your reference number is LDH-" in SENT[1][1])
check("both go to the sender", all(to == form["From"] for to, _ in SENT))

print("\na Twilio retry does not answer twice")
SENT.clear()
r = post(form)  # same MessageSid
check("retry returns 200", r.status_code == 200)
check("but sends nothing", SENT == [])

print("\na new message is answered again")
SENT.clear()
form2 = dict(form, MessageSid="SM_b", Body="the police refuse to write the FIR")
post(form2)
check("new MessageSid is processed", len(SENT) == 2)

print("\nan empty body is ignored")
SENT.clear()
post(dict(form, MessageSid="SM_c", Body="   "))
check("whitespace-only message sends nothing", SENT == [])

print("\na pipeline crash still reaches the family")
SENT.clear()


def exploding(question, *, on_progress=None):
    raise RuntimeError("retrieval died")


server.query.resolve = exploding
post(dict(form, MessageSid="SM_d", Body="what are we owed?"))
check("a crash still sends one message", len(SENT) == 1)
check("and it carries the legal aid number", "0161-2400051" in SENT[0][1])
server.query.resolve = fake_resolve

print("\nSEND_HOLDING protects the trial message budget")
SENT.clear()
os.environ["SEND_HOLDING"] = "0"
post(dict(form, MessageSid="SM_e", Body="what are we owed?"))
check("with SEND_HOLDING=0, one message per question", len(SENT) == 1)
check("and it is the answer, not the holding text", SENT[0][1] == _FAKE.text)

for off in ("false", "no", "off", "0"):
    SENT.clear()
    os.environ["SEND_HOLDING"] = off
    post(dict(form, MessageSid=f"SM_off_{off}", Body="what are we owed?"))
    check(f"SEND_HOLDING={off!r} disables it", len(SENT) == 1)

SENT.clear()
os.environ["SEND_HOLDING"] = "1"
post(dict(form, MessageSid="SM_f", Body="what are we owed?"))
check("back on, two messages again", len(SENT) == 2)

del os.environ["SEND_HOLDING"]
SENT.clear()
post(dict(form, MessageSid="SM_g", Body="what are we owed?"))
check("default with the flag unset is ON", len(SENT) == 2)

print("\nhealth endpoint")
h = client.get("/health").json()
check("reports ok", h.get("ok") is True)
check("reports credential state", h.get("twilio") == "configured")

# ...but only to whoever is at the laptop. A visitor arriving down the ngrok
# tunnel hits the same loopback socket, so the peer address cannot tell them
# apart; the X-Forwarded-* headers the tunnel adds are the only giveaway.
# Without this guard, a share link would hand a stranger the list of wired-up
# services, where each key came from, and how many families have written in.
for _h in ("X-Forwarded-For", "X-Forwarded-Proto", "X-Forwarded-Host"):
    tunnelled = client.get("/health", headers={_h: "203.0.113.9"}).json()
    check(f"{_h} hides the detail", tunnelled == {"ok": True})

print(f"\n{'ALL PASS' if not FAILS else str(FAILS) + ' FAILURE(S)'}\n")
raise SystemExit(1 if FAILS else 0)
