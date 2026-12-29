# Changelog

Every version of LinkLite, what I noticed, and what changed. Everything here happened on 28 Dec 2026. The code came to GitHub in one piece at v1.10, so the versions before that have no commits of their own.

---

## v1.0 to v1.11 · 28 Dec 2026
- Menu bar card with resolution, hertz, camera remote and one switch for my preferred look. No Dock icon and no preview.
- Before it, a small test in a live call showed that the resolution can change while the video keeps running.

### Added
- The installer also draws the card, light and dark, into `preview/`, so the README can show it without a camera or a desktop in the shot. Nothing changes in the app itself.
- **Restart camera button.**
  Noticed: a call sometimes opened with an empty picture or on the Mac's own camera. Changing a setting in Insta360's app brought it back at once.
  Change: if the camera is in use, the button switches its format away and back. If the call is on another camera, it reconnects the Link.
- **The card also opens when a call uses another camera**, and says so.
- The menu bar icon is there only while the camera is on.
- Quit button on the card.
- Opening LinkLite again from Applications brings the icon and card back.
- The card opens when the camera turns on and closes when it turns off. macOS sends the signal, so nothing polls.
- The sliders snap to the middle, with a small trackpad tap.
- Reset button for both sliders.
- A slider for the strength of the look, and a Light slider for changing room light.
- New card: round camera pad, zoom pill, light and dark mode.

### Changed
- **Reset goes to my defaults:** 1080p at 60 Hz, Compensation off, sliders in the middle.
- **"Enhance" is now "Compensation", and it starts off.**
  Noticed: it changes nothing when a call uses Insta360's virtual camera, so "enhance" promised too much.
- **Quit moved to a slim footer.**
  Noticed: next to Resolution it looked awkward.
- "Beautify" became "Softness", because that is what it does, inside a section called "Enhance".
- The switch now covers both sliders, for a true before and after.
- The card is built on the first click. Idle memory right after opening is about 7 MB.

### Removed
- Everything v1.4 added.

### Fixed
- White balance goes back to automatic once, in case v1.4 had left it locked.
- Other USB devices no longer wake LinkLite.
- It no longer blames another app when the camera has only forgotten its settings.
- The resolution buttons pause while the camera switches.
- If camera access is off, the card says where to turn it on.

### Added, removed again in v1.5
- **Keep in calls:** put my resolution back whenever a call app changed it.
- **Lock colour:** froze the white balance.
- **Center went to a saved view.**
  Noticed: everything slowed down, and the colour lock turned me purple. The app used about 7% of the processor right after opening.
  Learned: add one thing at a time.
