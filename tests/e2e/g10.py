"""The three exercise tiers (24 Nov): checked, measured against a target, counted and timed. Needs the app server on :8000 (the current main) and the synthetic-pose helper on :8010."""
from lib import *
c = boot(video=None, fake_cam=False); inject_synth(c)
c.ev("""window.__T=(k,secs,fps=20)=>{ const out=[]; for(let i=0;i<secs*fps;i++){ const t=i/fps, lm=Array.from({length:33},()=>[.5,.2,0]);
  const body=(hipy=.6,lean=0)=>{ const sy=hipy-.25, sx=.5+.25*Math.sin(lean); lm[11]=[sx+.06,sy,0]; lm[12]=[sx-.06,sy,0]; lm[23]=[.54,hipy,0]; lm[24]=[.46,hipy,0]; lm[0]=[sx,sy-.08,0]; lm[25]=[.55,hipy+.15,0]; lm[26]=[.45,hipy+.15,0]; lm[27]=[.55,hipy+.3,0]; lm[28]=[.45,hipy+.3,0]; };
  const arm=a=>{ const r=a*Math.PI/180; for(const [sg,s,e,w] of [[1,11,13,15],[-1,12,14,16]]){ const [sx,sy]=lm[s]; lm[e]=[sx+sg*.1*Math.sin(r),sy+.1*Math.cos(r),0]; lm[w]=[sx+sg*.2*Math.sin(r),sy+.2*Math.cos(r),0]; } };
  if(k.arm){ body(); const j=Math.floor((t-1)/3), u=((t-1)%3)/3; arm(j>=0&&j<k.arm.length?k.arm[j]*Math.sin(Math.PI*u):0); }
  else if(k.sts){ const ph=.5-.5*Math.cos(2*Math.PI*t/30*k.sts); body(.72-.12*ph); arm(10); }
  else { body(); arm(5); }
  out.push({t_ms:i*1000/fps,landmarks:lm}); } return out; }
 window.__bodies=[]; window.__rf=window.fetch; window.fetch=(...a)=>{ if(String(a[0]).includes('/api/session')) window.__bodies.push(JSON.parse(a[1].body)); return window.__rf(...a)};
 window.__go=async(ex,kind,secs)=>{ __rehab.state.exercise=ex; await __rehab.submit(__T(kind,secs),{width:720,height:1280},'standard',true); }; 1""")
SENT = "document.getElementById('patientText').textContent===__rehab.state.result.feedback.text"
def result(c, ex, kind, secs, t=30): c.ev("__rehab.go('choose')"); c.ev(f"__go({json.dumps(ex)}, {json.dumps(kind)}, {secs})"); wait(c, "__rehab.state.screen==='result' || !document.getElementById('anaErr').hidden", t); time.sleep(0.9)

# ======== A. the picker and the set-up step
check("picker: eight exercises in three tiers, each with a heading", c.ev("document.querySelectorAll('.exrow').length")==8 and c.ev("document.querySelectorAll('.tierhead').length")==3)
groups = json.loads(c.ev("JSON.stringify([...document.querySelectorAll('#exList li')].reduce((a,li)=>{ if(li.classList.contains('tierhead')) a.push([li.querySelector('h2').textContent,[]]); else a.at(-1)[1].push(li.querySelector('.exrow').dataset.ex); return a},[]))"))
check("picker: the groups hold the right exercises", groups == [["Checked against clinicians", ["CTK","ELK"]], ["Measured against your target", ["ARM_SIDE","ARM_V","BEND_SIDE"]], ["Counted and timed", ["STS30","SQUAT","ROTATE"]]], str(groups))
check("picker: every row has its own one-line description", c.ev("[...document.querySelectorAll('.exrow span span')].every(s=>s.textContent.length>20)"))
c.shot(f"{S}/shots/g10-picker.png")
pick(c, "ARM_SIDE")
check("set-up (measured): shows the exercise's own instruction", "up to the height your physio set" in c.ev("document.getElementById('sessLead').textContent"))
check("set-up (measured): a target field with the default 90°", c.ev("!document.getElementById('targetBox').hidden && document.getElementById('target').value")=="90" and c.ev("__rehab.state.target")==90)
click(c, "#tgtUp"); check("target: + adds 5", c.ev("__rehab.state.target")==95 and c.ev("document.getElementById('target').value")=="95")
for _ in range(6): click(c, "#tgtUp")
check("target: stops at the exercise's maximum (110°)", c.ev("__rehab.state.target")==110, c.ev("__rehab.state.target"))
click(c, "#tgtDn"); click(c, "#tgtDn"); check("target: − subtracts 5", c.ev("__rehab.state.target")==100)
c.ev("(()=>{const i=document.getElementById('target'); i.value='200'; i.dispatchEvent(new Event('input'))})()")
check("target: a value above the limit is flagged and not used", c.ev("document.getElementById('target').getAttribute('aria-invalid')")=="true" and c.ev("__rehab.state.target")==100 and "110" in c.ev("document.getElementById('tgtNote').textContent"))
c.ev("document.getElementById('target').dispatchEvent(new Event('change'))"); check("target: leaving the field restores the last good value", c.ev("document.getElementById('target').value")=="100")
check("set-up (measured): Open camera is on screen at 360x640", c.ev("document.getElementById('btnCam').getBoundingClientRect().bottom<=innerHeight"), c.ev("Math.round(document.getElementById('btnCam').getBoundingClientRect().bottom)"))
c.shot(f"{S}/shots/g10-gate-measured.png")
c.ev("__rehab.go('choose')"); pick(c, "STS30")
check("set-up (counted): no target field, the 30-second instruction is shown", c.ev("document.getElementById('targetBox').hidden") and c.ev("__rehab.state.target")is None and "30 seconds" in c.ev("document.getElementById('sessLead').textContent"))
check("set-up (counted): Open camera is on screen at 360x640", c.ev("document.getElementById('btnCam').getBoundingClientRect().bottom<=innerHeight"))
c.ev("__rehab.go('choose')"); pick(c, "ELK"); check("set-up (checked): no target field", c.ev("document.getElementById('targetBox').hidden"))

# ======== B. measured: the set is compared with the target
c.ev("__rehab.go('choose')"); pick(c, "ARM_SIDE"); c.ev("__rehab.state.target=90"); c.ev("__bodies.length=0")
c.ev("__go('ARM_SIDE', {arm:[60,50,95]}, 11)"); wait(c, "__rehab.state.screen==='result'", 30); time.sleep(1)
b = c.ev("__bodies.at(-1)")
check("measured: the request carries the target and the exercise", b["exercise"]=="ARM_SIDE" and b["target"]==90, str({k:b[k] for k in ("exercise","target")}))
check("measured: result is the measured tier and says so", c.ev("__rehab.state.result.tier")=="measured" and c.ev("__rehab.state.result.target")==90)
check("measured: the patient sees exactly the server's text, which names the target", c.ev(SENT) and "90°" in c.ev("__rehab.state.result.feedback.text"), c.ev("__rehab.state.result.feedback.text"))
check("measured: a sentence about falling short can be tapped to see that repetition", c.ev("document.querySelectorAll('#patientText .tap').length")>=1)
check("measured: the result plate draws typical repetition against the target (both numbers are in the text)", c.ev("__rehab.PP.d.gauge?.label")=="target", str(c.ev("__rehab.PP.d.gauge")))
c.shot(f"{S}/shots/g10-result-measured.png")
click(c, "#btnClin"); time.sleep(1.4)
check("measured clinician: the tier is named and the target shown", "Measured against your target" in c.ev("document.getElementById('clinMeta').textContent") and "Target 90°" in c.ev("document.getElementById('clinMeta').textContent"), c.ev("document.getElementById('clinMeta').textContent"))
check("measured clinician: strictness is hidden (it only moves a checked exercise's band)", c.ev("document.getElementById('seg').hidden"))
det = c.ev("document.getElementById('det').textContent")
check("measured clinician: says it is below the target and how many repetitions reached it", "Below target" in det and "1 of 2" in det, det[:160])
check("measured clinician: the ruler and the chart both show the target line", "target 90°" in c.ev("document.querySelector('#det .ruler')?.textContent||''") and "target 90°" in c.ev("document.getElementById('wave').textContent"), c.ev("document.getElementById('wave').textContent")[:80])
check("measured clinician: explains what this tier means and the trust note", "compared with the target" in det and "Vicon" in det)
c.ev("window.scrollTo(0,0)"); c.shot(f"{S}/shots/g10-clin-measured.png")
result(c, "ARM_SIDE", {"arm":[95,92,96]}, 11)
check("measured, target reached: praise, nothing to fix", "3 of 3" in c.ev("__rehab.state.result.feedback.text") and c.ev(SENT) and c.ev("__rehab.PP.d.praise"), c.ev("__rehab.state.result.feedback.text"))
c.ev("__rehab.state.target=100; __bodies.length=0"); c.ev("__rehab.go('choose')"); c.ev("__go('ARM_SIDE', {arm:[95,92,96]}, 11)"); wait(c, "__rehab.state.screen==='result'", 30)
check("measured: a different target is sent and used", c.ev("__bodies.at(-1).target")==100 and c.ev("__rehab.state.result.target")==100)
c.ev("__rehab.state.target=200"); c.ev("__rehab.go('choose')"); c.ev("__go('ARM_SIDE', {arm:[95,92,96]}, 11)"); wait(c, "!document.getElementById('anaErr').hidden", 20)
check("measured: a target the server refuses shows the server's reason and keeps the set", "between 5 and 110" in c.ev("document.getElementById('anaErrMsg').textContent") and (not c.ev("document.getElementById('btnRetry').hidden")), c.ev("document.getElementById('anaErrMsg').textContent"))
c.ev("__rehab.state.target=90")

# ======== C. counted: repetitions, time and pace; never a correction
result(c, "STS30", {"sts":12}, 30)
check("counted: the request has no target", "target" not in c.ev("__bodies.at(-1)"))
t = c.ev("__rehab.state.result.feedback.text")
check("counted: the patient sees exactly the server's text, with the count and the time", c.ev(SENT) and "12 stands" in t and "30 s" in t, t)
check("counted: nothing to tap and no advice", c.ev("document.querySelectorAll('#patientText .tap').length")==0 and c.ev("__rehab.state.result.findings.every(f=>f.status!=='error')"))
click(c, "#btnClin"); time.sleep(1.4)
check("counted clinician: tier named, strictness hidden", "Counted and timed" in c.ev("document.getElementById('clinMeta').textContent") and c.ev("document.getElementById('seg').hidden"))
check("counted clinician: a big count with the noun, the time and the pace", c.ev("document.querySelector('#det .bigfig b')?.textContent")=="12" and "stands in 30 s" in c.ev("document.querySelector('#det .bigfig').textContent") and "steady" in c.ev("document.querySelector('#det .bigfig').textContent"), c.ev("document.querySelector('#det .bigfig')?.textContent"))
check("counted clinician: no ruler, no numbers claimed for size", c.ev("!document.querySelector('#det .ruler')") and "no size is judged" in c.ev("document.getElementById('det').textContent"))
check("counted clinician: the movement over time is drawn with its repetitions", c.ev("document.querySelectorAll('#wave polyline').length")>=2 and c.ev("document.querySelectorAll('#wave line').length")>=8)
c.ev("window.scrollTo(0,0)"); c.shot(f"{S}/shots/g10-clin-counted.png")
for ex, kind, secs, noun in (("SQUAT", {"sts":0}, 12, None), ("ROTATE", {"sts":0}, 12, None)):
    result(c, ex, kind, secs); check(f"{ex}: a set with no movement says no repetitions were found, in the server's words", c.ev("__rehab.state.result.status")=="no_reps" and c.ev(SENT), c.ev("__rehab.state.result.status"))
c.ev("__rehab.go('clinician'); __rehab.renderClinician()"); time.sleep(0.8)
check("no_reps clinician view: says so and shows no chart", "No repetitions were found" in c.ev("document.getElementById('det').textContent") and c.ev("document.getElementById('cplate').hidden"))
c.shot(f"{S}/shots/g10-result-noreps.png")

# ======== D. live: the counter, the 30-second clock and the automatic stop
c.ev("__rehab.go('choose')"); pick(c, "STS30")
c.ev("""(()=>{ const mk=()=>{ const st=__rehab.state, t=st.recording?(performance.now()-st.recStart)/1000:0, ph=.5-.5*Math.cos(2*Math.PI*t/2.5), hipy=.72-.12*ph, sy=hipy-.25, lm=Array.from({length:33},()=>({x:.5,y:.2,z:0}));
  const set=(i,x,y)=>{lm[i]={x,y,z:0}}; set(11,.56,sy); set(12,.44,sy); set(23,.54,hipy); set(24,.46,hipy); set(0,.5,sy-.08); set(25,.55,hipy+.15); set(26,.45,hipy+.15); set(27,.55,hipy+.3); set(28,.45,hipy+.3); set(13,.62,sy+.08); set(14,.38,sy+.08); set(15,.55,sy+.12); set(16,.45,sy+.12); return lm };
  const st=__rehab.state; st.source='camera'; st.mirrorOn=true; st.sim={fn:mk,size:[720,1280],t0:performance.now()}; __rehab.enterLive() })()""")
wait(c, "__rehab.state.found", 10); click(c, "#btnRec"); wait(c, "__rehab.state.phase==='recording'", 10)
check("live (counted): a big counter is on the stage", c.ev("!document.getElementById('bigCount').hidden"))
time.sleep(4); clk = c.ev("document.getElementById('clock').textContent")
check("live (counted): the clock counts down from 0:30", clk in ("0:26", "0:25", "0:27", "0:24"), clk)
time.sleep(5); n = int(c.ev("document.getElementById('bigN').textContent"))
check("live (counted): the counter is counting stands", 2 <= n <= 6, n)
c.shot(f"{S}/shots/g10-live-counted.png")
ok = wait(c, "__rehab.state.screen==='result' || !document.getElementById('anaErr').hidden", 40)
check("live (counted): the set ends by itself at 30 s and is analysed", ok and c.ev("__rehab.state.result?.tier")=="counted", c.ev("__rehab.state.screen"))
cnt = c.ev("__rehab.state.result.findings[0].counts.count")
check("live (counted): the server's count is close to the 12 stands performed", 10 <= cnt <= 13, cnt)
done(c, "G10")
