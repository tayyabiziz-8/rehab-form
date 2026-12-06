# Rehab Form mobile app (Flutter)

The phone version of `app/web`. Same screens, same Aurora Lab look, same server API. The phone measures, the server
decides what to say, and only body landmarks leave the phone.

## What it does

- Exercise picker in three tiers (checked, measured, counted), built from `GET /api/exercises`.
- Set-up step with the exercise's instruction, an animated demo, and a target field for measured exercises.
- Live camera with the skeleton, strobe trail, wrist light trails, live angle callouts, 3-2-1 countdown, rep tally,
  a big counter for counted exercises and the 30-second countdown with automatic stop for the sit-to-stand.
- Result: the server's text exactly as sent, the result plate, and tappable times that open that moment of the set's
  own video with the skeleton over it. The video stays on the phone and is deleted on the next set.
- Clinician view: findings, ruler, evidence, Stack and Sequence replay, the scrubbable chart with threshold, typical and
  target lines, strictness, and the Template / Language model wording switch.
- Front or back camera (a switch on the live screen; the choice is remembered).
- Hands-free recording from a distance: tap Record, walk back, and the app guides you into position by voice and large
  text, counts down "3, 2, 1, go" when you are in place and still, and stops when you walk back to the phone (the walk
  back is trimmed off). It can be switched off. Spoken cues are only positioning hints, the countdown, counts and
  "done", never the feedback.
- A framing guide (too close, too far, off-centre, side-on, head or hips out of view).
- An existing video instead of the camera ("Use a video file instead"): the same model reads it on the phone, only
  landmarks are sent, and tapping a time in the feedback plays that moment from the file.
- The skeleton you see is smoothed; the landmarks that are recorded and sent to the server are MediaPipe's raw output.
- A clear card with the address when the server can't be reached; it keeps retrying every 5 seconds.
- Night and Day themes.

## How it is built

- `lib/` is the Flutter app. `lib/pose/geometry.dart` is a one-to-one port of the web app's measurement code (side
  fixing, arm angle, trunk lean, rep counting), so the phone measures exactly like the website.
- `android/.../PoseCamera.kt` runs the camera (CameraX) and MediaPipe Pose Landmarker with the same
  `pose_landmarker_full.task` model and the same options as the web (GPU first, CPU if that fails). Frames given to
  MediaPipe are never mirrored; only the preview is.
- The model file is downloaded once from the app server (`/models/pose_landmarker_full.task`) and kept in app storage,
  so the repo does not carry it.

## Setup (Ubuntu)

Flutter 3.50, Java 17 and the Android SDK (platform 36). On this machine they live in `~/development/flutter`,
`~/development/jdk17` and `~/Android/Sdk`, with the paths added to `~/.bashrc`. Check with:

```bash
flutter doctor
```

## Run it on a phone

1. Start the server so the phone can reach it (same Wi-Fi):

   ```bash
   python app/server.py --host 0.0.0.0
   ```

2. On the phone, turn on Developer options and USB debugging, plug it in, then from `mobile/` (put in your computer's
   address so the app finds the server straight away):

   ```bash
   flutter run --release --dart-define=SERVER=http://192.168.1.30:8000
   ```

3. The address can be changed later from the settings icon (top right). The emulator default is `http://10.0.2.2:8000`.

Release builds shrink the code with R8. `android/app/proguard-rules.pro` keeps MediaPipe, protobuf and Flogger classes
unrenamed; without it the pose model fails to load on a phone ("Field platform_ ... not found", then "no caller found
on the stack"). Debug builds and the emulator do not show this.

To share an installable file instead: `flutter build apk --release --split-per-abi` and send
`build/app/outputs/flutter-apk/app-arm64-v8a-release.apk` (about 40 MB; signed with the debug key for now).

## Test mode and diagnostics

- `--dart-define=SYNTH=true` replaces the camera with a synthetic person who does the chosen exercise. Use it for
  screenshots and to test the screens in the emulator. It says so on screen; real results come from the camera only.
- `--dart-define=DIAG=true` shows frame rate, detection time and GPU/CPU on the live screen.

## Not done yet

- iOS: the Flutter side is shared, but the camera and MediaPipe bridge (`PoseCamera.kt`) still needs a Swift twin, and
  building for iPhone needs a Mac with Xcode.
- Release signing and an app icon.
- Tried on one phone so far (Infinix X6878, Android 16, GPU delegate).
