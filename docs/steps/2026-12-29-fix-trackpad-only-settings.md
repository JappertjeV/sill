**Settings over Trackpad Only is the trackpad's own (2026-12-29, branch `fix/trackpad-only-settings` from main at b11070d).** Jasper,
of Settings in Trackpad Only on the iPhone Duo: "It looks so weird and bad." Shown a picture of the proposal beside what there was,
Jasper chose it. The shape and its rules: docs/settings-pane-plan.md, "In Trackpad Only".

**What was wrong.** The page began with Quality, Resolution and Frame Rate for a picture that is not there, and with figures of a
stream this device does not get. The trackpad's own settings were four cards with four notes at the end of a menu. Rows that do
nothing there stood dimmed or live among them. Settings appeared at once instead of coming up. Double-Tap Drag Speed's slider ran
the other way from Trackpad Speed's above it.

**What it does now.** The first screen has the trackpad's card, Show Picture, Favorites and the menus; what needs a picture is gone
until the picture is back. Settings comes up and goes down as over the stream. Both speeds are slower on the left.

**Two faults the photos showed beside it.** On the cover and on an iPhone the key row lay over the trackpad's end and its hint: the
screen took metrics that fold the keys into two rows, in the place of one; it takes a phone's now. In Laptop Widget Layout on the
cover the names were cut to "Dict…"; the cells are taller and the names smaller there.

**Decisions.**
- Mac Tracking Speed and Double-Tap Drag Speed act in Trackpad Only alone, so they show there alone. A favorite of one, or of a
  setting that needs the picture, is kept and shows where it acts.
- Each first screen, the stream's and Trackpad Only's, opens at its own top after a change from one to the other: a place kept in the
  one is none in the other (`SettingsPlaceKeeper.first`).
- Three-Finger Gestures, Pinch, Reverse Scrolling and Laptop Widget Layout stay on Touch and Trackpad: they act on the pad too.
- The new words are translated in all eight languages, for a speaker to review (`needs_review`). Still English: Trackpad Only's
  screen, the widget editor, the widgets' states and the Bluetooth trial, as before this branch.

**Verified** on this Mac: the checks of Settings, the trackpad, the tours, the widgets, the languages and the harness, and repo-rules;
new mutants in settings-look, settings-menus, settings-favorites and settings-tour, all caught; photos on the Duo's simulator in
every pose, at a large text size and in German (Scripts/harness-photos/trackpad-settings-duo.cases, trackpad-only-duo.cases). The
fork has no CI, so the full suite has not run.

**Not tried on a device**: Settings coming up over the pad, both sliders under a finger, VoiceOver, and the haptics.
