# LinkLite

Copyright (c) 2026 Ali Razavi. All rights reserved. Owned and controlled solely by Ali Razavi. Terms: see LICENSE.

**A tiny menu bar remote for the Insta360 Link 2 Pro on the Mac.** It appears when the camera turns on and disappears when it turns off. No preview window, no account, no internet use. About 700 lines of Objective-C.

<p>
  <img src="preview/card_dark.png" width="264" alt="The LinkLite card in dark mode: resolution, hertz, a round camera pad with zoom, and Compensation with the Softness and Light sliders">
  <img src="preview/card_light.png" width="264" alt="The same card in light mode">
</p>

## Why I built it

Call apps kept dropping my camera to a lower resolution, showing an empty picture, or picking the wrong camera. Fixing it meant opening Insta360's full Link Controller every time, and I only needed a handful of its buttons. LinkLite is those buttons and nothing else.

## What it does

- **Shows up by itself.** When a camera starts, the icon appears in the menu bar and the card opens. When the camera stops, both go away.
- **Resolution and hertz:** 4K, 1080p or 720p at 60, 50, 30, 25 or 24 Hz (4K stops at 30), also in the middle of a call.
- **Camera remote:** left, right, up, down, center and zoom. Hold a button to keep moving.
- **Compensation:** a switch with two sliders, Softness and Light, for when the picture or the room light needs help. The sliders snap to the middle. They change the camera's own settings (sharpness, contrast, brightness, saturation), so nothing is processed on the Mac.
- **Reset:** back to 1080p at 60 Hz, Compensation off, sliders in the middle.
- **Restart camera:** for an empty picture, or when a call picked another camera.
- **Quit** is on the card. Right-click the icon for *Open at login* and *Show only when camera is on*.

## How light it is

Measured on my 2019 Intel MacBook Pro right after opening: 0% processor and under 8 MB of memory while idle. There are no timers and no polling: macOS tells LinkLite when a camera starts or stops. After the card has been opened once, expect roughly 15 to 18 MB.

## Install

Needs macOS 11 or later and Apple's free Command Line Tools (`xcode-select --install`).

Download the code, open Terminal in its folder and run:

```bash
bash "Install LinkLite.command"
```

It builds the app on your Mac, puts it in the Applications folder inside your home folder and opens it.

macOS asks for camera access the first time you change the resolution. LinkLite needs it only for that and never records or shows video.

## Good to know

- Tested only with the Insta360 Link 2 Pro, on macOS 15. The Softness and Light values are tuned to my camera and room.
- Compensation has no visible effect when a call uses Insta360's *virtual* camera. Pick the Link 2 Pro itself.
- Restart camera reconnects the camera when the call is on another one. The call app still decides whether to switch back.
- Firmware updates, tracking and HDR still need Insta360's own app.

## How it works

`uvc_core.h` finds the camera's controls in its USB description. `camera.h` sends standard USB camera commands without taking the camera away from the call app. `main.m` is the card and the menu bar icon.

Two open-source projects showed that this works on a Mac: [uvc-util](https://github.com/jtfrey/uvc-util) and [insta360link-controller](https://github.com/jfwoods/insta360link-controller). LinkLite's code is its own.

## How it was made

I decided what the app should do, tested every version in real calls and threw out what I didn't like. AI assistants did the rest: Claude planned it and wrote the code, and ChatGPT's Codex challenged the first redesign.

Version history, including what I took out again: [the changelog below](#changelog).

*LinkLite is an independent project and is not affiliated with or endorsed by Insta360.*

## Changelog
Every version of LinkLite, what I noticed, and what changed. Everything here happened on 28 Dec 2026. The code came to GitHub in one piece at v1.10, so the versions before that have no commits of their own.

Versions marked *not installed* were built, but the next one replaced them before I ran them.

---

### v1.11 · Pictures
#### Added
- The installer also draws the card, light and dark, into `preview/`, so the README can show it without a camera or a desktop in the shot. Nothing changes in the app itself.

### v1.10 · New defaults
#### Changed
- **Reset goes to my defaults:** 1080p at 60 Hz, Compensation off, sliders in the middle.
- **"Enhance" is now "Compensation", and it starts off.**
  Noticed: it changes nothing when a call uses Insta360's virtual camera, so "enhance" promised too much.

### v1.9 · Restart camera
#### Added
- **Restart camera button.**
  Noticed: a call sometimes opened with an empty picture or on the Mac's own camera. Changing a setting in Insta360's app brought it back at once.
  Change: if the camera is in use, the button switches its format away and back. If the call is on another camera, it reconnects the Link.
- **The card also opens when a call uses another camera**, and says so.

### v1.8 · Footer (*not installed*)
#### Changed
- **Quit moved to a slim footer.**
  Noticed: next to Resolution it looked awkward.

### v1.7 · The icon follows the camera
#### Added
- The menu bar icon is there only while the camera is on.
- Quit button on the card.
- Opening LinkLite again from Applications brings the icon and card back.

### v1.6 · Opens with the camera (*not installed*)
#### Added
- The card opens when the camera turns on and closes when it turns off. macOS sends the signal, so nothing polls.

### v1.5 · Took v1.4 back out
#### Removed
- Everything v1.4 added.
#### Fixed
- White balance goes back to automatic once, in case v1.4 had left it locked.

### v1.4 · Three extras that did not work out
#### Added, removed again in v1.5
- **Keep in calls:** put my resolution back whenever a call app changed it.
- **Lock colour:** froze the white balance.
- **Center went to a saved view.**
  Noticed: everything slowed down, and the colour lock turned me purple. The app used about 7% of the processor right after opening.
  Learned: add one thing at a time.

### v1.3 · Snap to the middle (*not installed*)
#### Added
- The sliders snap to the middle, with a small trackpad tap.
#### Fixed
- Other USB devices no longer wake LinkLite.
- It no longer blames another app when the camera has only forgotten its settings.
- The resolution buttons pause while the camera switches.
- If camera access is off, the card says where to turn it on.

### v1.2 · Clearer names
#### Added
- Reset button for both sliders.
#### Changed
- "Beautify" became "Softness", because that is what it does, inside a section called "Enhance".
- The switch now covers both sliders, for a true before and after.

### v1.1 · A nicer card
#### Added
- A slider for the strength of the look, and a Light slider for changing room light.
- New card: round camera pad, zoom pill, light and dark mode.
#### Changed
- The card is built on the first click. Idle memory right after opening is about 7 MB.

### v1.0 · First version
- Menu bar card with resolution, hertz, camera remote and one switch for my preferred look. No Dock icon and no preview.
- Before it, a small test in a live call showed that the resolution can change while the video keeps running.
