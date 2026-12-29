# `keyframe-interval`

**Checks:** when the Mac's encoder makes a keyframe nobody asked for (`KeyframeInterval`): the long interval while every device has its picture whole, 4 s of frames while one waits for a keyframe, records the stream, does not ask for one every time (Sill before 0.6.1) or has had none a few seconds into its stream, and for 40 s after any device asked; the device's own recovery (`KeyframeRecovery`) against it, with a picture that fails again after each keyframe and with asks that bring none; that the 4 s count from the last keyframe or from when the need began, whichever is later, so a dropped frame never brings a keyframe at once onto a full queue; requested keyframes and the encoder's own starting the count again; the default that takes the interval back; and an hour of random needs against a plain model

**Compiles:** `Sources/SillHost/KeyframeInterval.swift`, `iOSClient/KeyframeRecovery.swift` (`module.py`, `-package-name sill`)
