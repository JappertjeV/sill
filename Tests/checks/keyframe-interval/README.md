# `keyframe-interval`

**Checks:** when the Mac's encoder makes a keyframe nobody asked for (`KeyframeInterval`): the long interval while every device has its picture whole, 4 s of frames while one waits for a keyframe, records the stream, cannot ask for one (Sill before 0.6) or has had only its first; that the 4 s count from the last keyframe or from when the need began, whichever is later, so a dropped frame never brings a keyframe at once onto a full queue; requested keyframes and the encoder's own starting the count again; the default that takes the interval back; and an hour of random needs against a plain model

**Compiles:** `Sources/SillHost/KeyframeInterval.swift` (`module.py`, `-package-name sill`)
