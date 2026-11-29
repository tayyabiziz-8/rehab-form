"""Language-model wording and tap-to-open moments. Starts its own stand-in model API (stub_llm.py, port 9001) and a second app server (port 8001), plus one without a model (port 8003)."""
from lib import *
import subprocess, urllib.request, atexit, os, signal
ROOT = os.path.abspath(os.path.join(S, "..", ".."))
procs = []
def start(cmd, env=None):
    p = subprocess.Popen(cmd, cwd=ROOT, env={**os.environ, **(env or {})}, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True); procs.append(p); return p
def stop_all():
    for p in procs:
        try: os.killpg(os.getpgid(p.pid), signal.SIGTERM)
        except Exception: pass
atexit.register(stop_all)
start([sys.executable, f"{S}/stub_llm.py", "9001"])
start([os.path.join(ROOT, ".venv/bin/python"), "app/server.py", "--host", "127.0.0.1", "--port", "8001", "--llm", "--llm-cache", "off", "--base-url", "http://127.0.0.1:9001", "--llm-model", "stub", "--api-key-env", "STUB_KEY"], {"STUB_KEY": "x"})
start([os.path.join(ROOT, ".venv/bin/python"), "app/server.py", "--host", "127.0.0.1", "--port", "8003", "--env-file", os.devnull])   # no model, whatever runs on 8000
for _ in range(40):
    try: urllib.request.urlopen("http://127.0.0.1:8001/api/health", timeout=1); urllib.request.urlopen("http://127.0.0.1:8003/api/health", timeout=1); urllib.request.urlopen("http://127.0.0.1:9001/_stats", timeout=1); break
    except Exception: time.sleep(0.25)
def mode(m): urllib.request.urlopen(urllib.request.Request("http://127.0.0.1:9001/_mode", json.dumps({"mode": m}).encode(), {"Content-Type": "application/json"})).read()
SENT = "document.getElementById('patientText').textContent===__rehab.state.result.feedback.text"

# ======== A. a server without a language model: tap-to-open works on the template wording
c = boot(video=None, fake_cam=False, url="http://localhost:8003/"); inject_synth(c)
c.ev("__submit([10,7,10])"); wait(c, "__rehab.state.screen==='result'", 20); time.sleep(1)
check("patient: the sentence about a mistake is tappable and its text is unchanged", c.ev("document.querySelectorAll('#patientText .tap').length")==1 and c.ev(SENT))
check("patient: a hint says what tapping does", c.ev("!document.getElementById('tapHint').hidden"))
check("patient: on a 360x640 phone the hint and the whole sentence sit above the action bar", c.ev("(()=>{const bar=document.querySelector('#s-result .sbar').getBoundingClientRect().top, r=id=>document.getElementById(id).getBoundingClientRect(); return r('tapHint').top>0 && r('patientText').bottom<=bar+1})()"), c.ev("JSON.stringify((()=>{const r=id=>document.getElementById(id).getBoundingClientRect(); return [Math.round(r('tapHint').top), Math.round(r('patientText').bottom), Math.round(document.querySelector('#s-result .sbar').getBoundingClientRect().top)]})())"))
tap = c.ev("(()=>{const f=__rehab.state.result.findings[0]; return [f.start_s,f.end_s]})()")
click(c, "#patientText .tap"); time.sleep(0.8)
check("tap: the moment sheet opens as a dialog", c.ev("!document.getElementById('moment').hidden && __rehab.MOM.on && document.querySelector('.msheet').getAttribute('role')==='dialog'"))
check("tap: it says which repetition (the timestamp) and shows that window", f"{tap[0]:g} to {tap[1]:g} s" in c.ev("document.getElementById('momWhen').textContent"), c.ev("document.getElementById('momWhen').textContent"))
a = sig(c, "#momCanvas"); time.sleep(0.8); check("tap: the replay plays (exposures, wrist path, moving pose)", a != sig(c, "#momCanvas") and pixels(c, "#momCanvas") > 100)
c.ev("document.getElementById('momScrub').value=700; document.getElementById('momScrub').dispatchEvent(new Event('input'))"); time.sleep(0.2)
check("tap: scrubbing pauses and moves to that point", c.ev("__rehab.MOM.playing===false && Math.abs(__rehab.MOM.pos/__rehab.MOM.dur-0.7)<0.02"))
c.ev("document.getElementById('momClose').focus()"); c.cmd("Input.dispatchKeyEvent", type="keyDown", key="Tab", code="Tab", windowsVirtualKeyCode=9); c.cmd("Input.dispatchKeyEvent", type="keyUp", key="Tab", code="Tab", windowsVirtualKeyCode=9)
check("tap: keyboard focus stays inside the open sheet", c.ev("document.getElementById('moment').contains(document.activeElement)"))
c.cmd("Input.dispatchKeyEvent", type="keyDown", key="Escape", code="Escape", windowsVirtualKeyCode=27); c.cmd("Input.dispatchKeyEvent", type="keyUp", key="Escape", code="Escape", windowsVirtualKeyCode=27); time.sleep(0.4)
check("Escape closes it, scrolling returns, focus goes back to the sentence", c.ev("document.getElementById('moment').hidden && document.body.style.overflow==='' && document.activeElement.classList.contains('tap')"))
click(c, "#patientText .tap"); time.sleep(0.4); click(c, "#momClose"); time.sleep(0.3); check("the Close button works", c.ev("document.getElementById('moment').hidden"))
click(c, "#patientText .tap"); time.sleep(0.3); c.ev("__rehab.go('choose')"); time.sleep(0.4); check("leaving the screen closes an open sheet", c.ev("document.getElementById('moment').hidden && !__rehab.MOM.on"))
c.ev("__submit([16,16,16])"); wait(c, "__rehab.state.screen==='result'", 20); time.sleep(0.8)
check("borderline set: nothing to tap, no hint (the clinician view keeps it)", c.ev("document.querySelectorAll('#patientText .tap').length")==0 and c.ev("document.getElementById('tapHint').hidden") and c.ev(SENT))
c.ev("__rehab.go('choose')"); c.ev("__submit([30,30,30])"); wait(c, "__rehab.state.screen==='result'", 20); time.sleep(0.8)
check("good set: praise is plain text, not tappable", c.ev("document.querySelectorAll('#patientText .tap').length")==0 and c.ev(SENT))
c.ev("__rehab.go('choose')"); c.ev("__submit([10,7,10])"); wait(c, "__rehab.state.screen==='result'", 20); click(c, "#btnClin"); time.sleep(1.2)
check("this server has no model: the Language model option is disabled and says how to enable it", c.ev("document.querySelector('#wseg [data-w=llm]').disabled") and "--llm" in c.ev("document.getElementById('wnote').textContent"), c.ev("document.getElementById('wnote').textContent"))
done(c, "tap without a model")

# ======== B. a server with a language model
c = boot(video=None, fake_cam=False, url="http://localhost:8001/"); inject_synth(c)
c.ev("window.__bodies=[]; window.__rf=window.fetch; window.fetch=(...a)=>{ if(String(a[0]).includes('/api/session')) window.__bodies.push(JSON.parse(a[1].body).use_llm); return window.__rf(...a)}")
mode("good"); c.ev("__submit([10,7,10])"); wait(c, "__rehab.state.screen==='result'", 20); time.sleep(0.8)
check("llm server: wording is Template until a clinician chooses otherwise (nothing is sent to the model)", c.ev("__bodies.at(-1)===false") and c.ev("__rehab.state.result.feedback.source")=="template_only")
click(c, "#btnClin"); time.sleep(1.2)
check("llm server: the Language model option is enabled", c.ev("!document.querySelector('#wseg [data-w=llm]').disabled"))
click(c, "#wseg [data-w=llm]"); wait(c, "__rehab.state.result.feedback.source==='llm'", 20); time.sleep(0.8)
check("switching on sends use_llm and shows the model's wording", c.ev("__bodies.at(-1)===true") and c.ev("__rehab.state.result.feedback.source")=="llm", c.ev("__rehab.state.result.feedback.text"))
check("clinician: says it was written by a language model and checked", "language model" in c.ev("document.getElementById('wnote').textContent") and "checked" in c.ev("document.getElementById('wnote').textContent"))
check("clinician: the model's draft is available to read", c.ev("!!document.querySelector('#det .draft')"))
check("clinician: its sentence is still linked to the finding (tap opens the replay)", c.ev("document.querySelectorAll('.sent').length>=1 && document.querySelector('.sent').dataset.cites.includes('F1')"))
check("the model's sentence names the moment (the 'where')", "around 4.1" in c.ev("__rehab.state.result.feedback.text") or "around" in c.ev("__rehab.state.result.feedback.text"), c.ev("__rehab.state.result.feedback.text"))
c.ev("__rehab.go('result')"); time.sleep(0.8)
check("patient: the model's sentence is shown exactly and is tappable", c.ev(SENT) and c.ev("document.querySelectorAll('#patientText .tap').length")>=1)
click(c, "#patientText .tap"); time.sleep(0.6); check("patient: tapping the model's sentence opens the same moment", c.ev("!document.getElementById('moment').hidden && __rehab.MOM.f.id==='F1'")); click(c, "#momClose")
def reswitch(m):
    mode(m); click(c, "#btnClin"); time.sleep(0.8); click(c, "#wseg [data-w=template]"); wait(c, "!document.getElementById('wseg').classList.contains('busy')", 20); time.sleep(0.5)
    click(c, "#wseg [data-w=llm]"); wait(c, "!document.getElementById('wseg').classList.contains('busy')", 40); time.sleep(0.6)
    return json.loads(c.ev("JSON.stringify({src:__rehab.state.result.feedback.source, text:__rehab.state.result.feedback.text, note:document.getElementById('wnote').textContent, screen:__rehab.state.screen, draft:document.querySelector('#det .draft')?.textContent||''})"))
r = reswitch("bad")
check("a draft that invents a body part is rejected: template used, reason shown", r["src"]=="template" and "rejected" in r["note"] and "unsupported_side" in r["note"] and r["text"].startswith("Bend your upper body"), r["note"])
check("the rejected draft can be read and is marked not used", "not used" in r["draft"] and "left shoulder" in r["draft"], r["draft"][:80])
for m, word in (("error", "could not be used"), ("limit", "could not be used"), ("empty", "could not be used")):
    r = reswitch(m); check(f"model {m}: the patient still gets feedback (no error screen), clinician is told why", r["screen"]=="clinician" and r["text"].startswith("Bend your upper body") and word in r["note"], r["note"][:90])
t0 = time.time(); mode("slow"); click(c, "#wseg [data-w=template]"); wait(c, "!document.getElementById('wseg').classList.contains('busy')", 20); click(c, "#wseg [data-w=llm]"); wait(c, "!document.getElementById('wseg').classList.contains('busy')", 60); dt = time.time() - t0
r = json.loads(c.ev("JSON.stringify({src:__rehab.state.result.feedback.source, note:document.getElementById('wnote').textContent})"))
check("a model that never answers: template within ~25 s, not minutes", r["src"]=="template" and dt < 40 and "Timeout" in r["note"], f"{dt:.0f}s {r['note'][:60]}")
mode("good"); click(c, "#wseg [data-w=template]"); wait(c, "!document.getElementById('wseg').classList.contains('busy')", 20); time.sleep(0.5)
check("switching back to Template sends use_llm false", c.ev("__bodies.at(-1)===false") and c.ev("__rehab.state.result.feedback.source")=="template_only")
click(c, "#wseg [data-w=llm]"); wait(c, "__rehab.state.result.feedback.source==='llm'", 20)
c.goto("http://localhost:8001/", wait=2); wait(c, "__rehab.state.model!=='loading'", 45); inject_synth(c)
check("the choice is remembered after a reload", c.ev("__rehab.state.useLlm===true"))
c.ev("window.__b2=[]; window.__rf=window.fetch; window.fetch=(...a)=>{ if(String(a[0]).includes('/api/session')) window.__b2.push(JSON.parse(a[1].body).use_llm); return window.__rf(...a)}")
c.ev("__submit([10,7,10])"); wait(c, "__rehab.state.screen==='result'", 20); time.sleep(0.8)
check("a new set after the reload uses the model, and the text is the model's", c.ev("__b2.at(-1)===true") and c.ev("__rehab.state.result.feedback.source")=="llm" and c.ev(SENT))
click(c, "#btnClin"); time.sleep(1); click(c, "#wseg [data-w=template]"); wait(c, "__rehab.state.useLlm===false", 10)
done(c, "with a model")
