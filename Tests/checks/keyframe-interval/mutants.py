"""Mutants of Sources/SillHost/KeyframeInterval.swift: each changes it in one place and must make the check fail."""
import os
import sys

sys.dont_write_bytecode = True
HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.dirname(HERE))
import module

F = "Sources/SillHost/KeyframeInterval.swift"
NEED = "waits || records || !asks || askedAgo.map { $0 < KeyframeInterval.afterAsk } == true || !settled"

MUTANTS = [
    ("KI1 close 8 s for 4", F, "package static let close = 4", "package static let close = 8"),
    ("KI2 the long interval the close one", F, "package static let long = 30", "package static let long = 4"),
    ("KI3 the session's interval in seconds", F, "fps * seconds(stored: stored)", "seconds(stored: stored)"),
    ("KI4 a stored value under 4 s taken", F, "(close...3_600).contains(n)", "(1...3_600).contains(n)"),
    ("KI5 a device that waits not counted", F, NEED, NEED.replace("waits || ", "")),
    ("KI6 a recording not counted", F, NEED, NEED.replace("records || ", "")),
    ("KI7 a device that cannot ask not counted", F, NEED, NEED.replace("!asks || ", "")),
    ("KI8 a stream's start not counted", F, NEED, NEED.replace(" || !settled", "")),
    ("KI9 the count kept while nobody needs one", F, "guard close, !keyframe else { frames = 0; return false }", "guard !keyframe else { frames = 0; return false }\n        guard close else { frames += 1; return false }"),
    ("KI10 a requested keyframe does not start it again", F, "guard close, !keyframe else { frames = 0; return false }", "guard close else { frames = 0; return false }"),
    ("KI11 a frame late", F, "guard frames >= fps * Self.close", "guard frames > fps * Self.close"),
    ("KI12 the encoder's own keyframe does not start it again", F, "mutating func keyframeCame() { frames = 0 }", "mutating func keyframeCame() {}"),
    ("KI13 a keyframe made does not start it again", F, "        frames = 0\n        return true", "        return true"),
    ("KI14 an ask not counted", F, NEED, NEED.replace("askedAgo.map { $0 < KeyframeInterval.afterAsk } == true || ", "")),
    ("KI15 an ask counted for good", F, "$0 < KeyframeInterval.afterAsk", "$0 >= 0"),
    ("KI16 an ask counted for less than the longest wait for the next", F, "afterAsk: TimeInterval = 40", "afterAsk: TimeInterval = 10"),
    ("KI17 any second keyframe settles a device", F, "if now - first >= Self.after { settled = true }", "settled = true"),
    ("KI18 the start counted from the last keyframe", F, "if now - first >= Self.after { settled = true }", "if now - first >= Self.after { settled = true }; firstAt = now"),
]

if __name__ == "__main__":
    sys.exit(0 if module.mutate("keyframe-interval", MUTANTS, sys.argv[1]) else 1)
