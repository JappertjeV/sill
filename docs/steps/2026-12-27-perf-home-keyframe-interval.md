**The encoder's own keyframes come every 30 s, and every 4 s only while a device needs them (2026-12-27, branch `perf/home-keyframe-interval` from main at d4d1c0b).**

Issue JappertjeV/sill#4. The encoder made a keyframe every 4 s of frames whatever the devices had: 1 to 2 MB at Retina
size, a 50 to 100 ms spike in every device's frame age (2026-09-22-trackpad-stutter.md, cause 2). A device that joins, loses
a frame or has its picture interrupted asks for its own, so nearly all of the others were for nobody.

The rule (`KeyframeInterval`, pure): the session's `MaxKeyFrameInterval` is `long`. The old 4 s of frames (`close`) holds
while any device that takes the picture
- waits for a keyframe (a frame was dropped for it): what a lost request and a slow device beside a calm one lean on;
- records: a movie is sought at its keyframes, and one that lost a frame goes on at the next;
- asked for one in the last 40 s: a picture that fails again after each keyframe asks ever less often, every 32 s in the end,
  and the host does not see it wait;
- does not ask every time (no hello, or an app before 0.6.1: 0.5 and 0.5.1 were live on the App Store before kind 44, and
  0.6.0 takes its picture off unasked while another user is on the Mac's screen);
- has had none 3 s or more into the stream: Even Motion times the decoder after a keyframe, not at a stream's first ones.
The 4 s count from the last keyframe or the need's beginning, whichever is later: a need begins with a dropped frame, and a
keyframe at once would go onto the queue that had no room. Every request on demand is as it was, `calmSpacing` and
`remoteKeyframeSpacingBesideHome` stay 4 s, and the wire is unchanged.

`Sill.keyframeSeconds` (defaults, 4 to 3600) sets `long` on one Mac, to compare: 4 is as before.

What now waits up to 30 s where it waited up to 4: Even Motion's new timing of the decoder after a change of heat or when it
is switched on in a running stream (until then it goes by its last timing, or its default lead); and the picture a device keeps
for its connect page after a connection that broke off, its last stored keyframe, may be that much older.

Beside a device that is always behind, the one that keeps up gets as many keyframes as before: nothing is gained there.

An earlier 30 s was taken back while the freeze of 2026-09-22 was looked for. That freeze was later put down to a wedged
hardware encoder; the interval was not shown to be its cause, nor shown not to be.
