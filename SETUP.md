# Setting up Rehab Form (laptop + Android phone)

You need a laptop (Windows, Mac or Linux), an Android phone, and one Wi-Fi network that both are connected to.

The laptop runs the **backend** (it checks your exercise). The phone runs the **app** (camera and screens). Your video
never leaves the phone. Only body points are sent to the laptop.

## Part A: set up the laptop (do this once)

**1. Install two programs**
- **Python 3.11**, from python.org/downloads. On Windows, tick **"Add python.exe to PATH"** in the first screen.
- **Git**, from git-scm.com.

**2. Get the code.** Open a terminal (Windows: search "PowerShell"; Mac: "Terminal") and run these one at a time:

```
git clone https://github.com/tayyabiziz-8/rehab-form.git
cd rehab-form
git checkout mobile/flutter-app
```

**3. Install what the backend needs**

Windows:

```
python -m venv .venv
.venv\Scripts\activate
pip install numpy scipy
```

Mac or Linux:

```
python3 -m venv .venv
source .venv/bin/activate
pip install numpy scipy
```

You will see `(.venv)` at the start of the line. That means it worked.

**4. Download the pose model** (one file, about 9 MB):

```
mkdir models
curl -L -o models/pose_landmarker_full.task https://storage.googleapis.com/mediapipe-models/pose_landmarker/pose_landmarker_full/float16/latest/pose_landmarker_full.task
```

Part A is done. You never repeat it.

## Part B: start the backend (every time you want to use the app)

**5. Open a terminal in the `rehab-form` folder and start the server.**

Windows:

```
.venv\Scripts\activate
python app/server.py --host 0.0.0.0
```

Mac or Linux:

```
source .venv/bin/activate
python app/server.py --host 0.0.0.0
```

- Leave this window open. Closing it stops the server.
- **Windows only:** a firewall window may pop up. Tick **Private networks** and click **Allow access**. Without this,
  the phone cannot connect.
- **Check it works:** open `http://localhost:8000` in the laptop's browser. You should see the Rehab Form page.

**6. Find your laptop's address.** Open a second terminal and run:

- Windows: `ipconfig`, then look for **IPv4 Address**. It looks like `192.168.1.25`.
- Mac: `ipconfig getifaddr en0`
- Linux: `hostname -I`

Your server address is `http://` + that number + `:8000`, for example `http://192.168.1.25:8000`.

## Part C: the phone

**7. Join the same Wi-Fi as the laptop.** If it is a university or guest Wi-Fi that blocks devices from seeing each
other, turn on your phone's **hotspot** and connect the laptop to it.

**8. Install the app.** Get `RehabForm-android.apk` (ask the team) onto the phone and open it. Allow "install unknown
apps" when asked.

**9. Connect the app to the laptop.**

1. Open **Rehab Form**.
2. Tap the **sliders icon** at the top right.
3. Type the server address from step 6 and tap **Connect**.
4. Wait for the line at the bottom of the home screen to say **"Pose model ready"**. The first time, it downloads the
   model from your laptop.

If the app cannot reach the laptop, the home screen shows a card with the address it is trying. It keeps trying every
5 seconds, so you can fix the Wi-Fi and it connects by itself.

<img src="docs/setup/1-home.png" width="260" alt="The home screen: exercises in three groups">

**10. Use it.** Pick an exercise. The set-up step shows what to do and how to stand. Exercises measured against a
target (side arm raise, V arm raise, side bend) have a **target** box: use **+** and **−** to set it.

<img src="docs/setup/2-setup.png" width="260" alt="Set-up step with the target box">

Tap **Open camera** and allow the camera. There is a switch at the top right to use the front or back camera. You can
also tap **Use a video file instead** to check a video you already recorded.

Press **Record**. With **Hands-free** on (the default) you can walk back from the phone: it tells you where to stand,
counts you in, and stops when you walk back to the phone.

<img src="docs/setup/3-countdown.png" width="200" alt="The 3, 2, 1 countdown"> <img src="docs/setup/4-live.png" width="200" alt="Recording the 30-second sit-to-stand with the big counter">

When it finishes you get your result. If the feedback mentions a time such as "4–8 s", tap it to watch that moment of
your own video. **Clinician view** shows the measurements, the replay and the evidence.

<img src="docs/setup/5-result.png" width="200" alt="The result"> <img src="docs/setup/6-clinician.png" width="200" alt="The clinician view">

(The screenshots use a built-in test person instead of a camera.)

## If something does not work

| Problem | Fix |
|---|---|
| The app says it cannot reach the app server | Is the server window still open? Are the phone and laptop on the same Wi-Fi? Is the address in the app exactly the one from step 6? On Windows, did you allow Python through the firewall? |
| It works in the laptop browser but not on the phone | Almost always the firewall (step 5) or a Wi-Fi network that blocks devices. Try the phone hotspot. |
| `python` is not recognised | Reinstall Python and tick "Add to PATH", or try `py` instead of `python` on Windows. |
| `pip install` fails | Check the version with `python --version`. Use 3.10 to 3.12. |
| The address changed | Wi-Fi addresses change. Repeat step 6 and update it in the app (sliders icon). |
| "The pose model didn't load" | Check that `models/pose_landmarker_full.task` exists on the laptop (step 4), then reopen the app. |

**Optional:** for language-model wording, put a Groq key in a file called `.env` as `API_KEY=...` and start the
server with the extra options in the README ("Optional: language-model wording"). Nothing above needs it.

## For developers

Building the app yourself (Flutter, Android SDK), test mode and how it works: see `mobile/README.md`.
