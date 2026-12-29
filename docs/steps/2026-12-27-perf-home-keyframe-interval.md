**The encoder's own keyframes come every 30 s, and every 4 s only while a device needs them (2026-12-27, branch `perf/home-keyframe-interval` from main at d4d1c0b).**

Issue JappertjeV/sill#4. The encoder made a keyframe every 4 s of frames whatever the devices had: 1 to 2 MB at Retina
size, a 50 to 100 ms spike in every device's frame age (2026-09-22-trackpad-stutter.md, cause 2). A device that joins, loses
a frame or has its picture interrupted asks for its own, so nearly all of the others were for nobody.

The rule (`KeyframeInterval`, pure): the session's `MaxKeyFrameInterval` is `long`. The old 4 s of frames (`close`) holds
while any device that takes the picture
- waits for a keyframe (a frame was dropped for it): what a lost request and a slow device beside a calm one lean on;
- records: a movie is sought at its keyframes, and one that lost a frame goes on at the next;
- does not ask every time (no hello, or an app before 0.6.1: 0.5 and 0.5.1 were live on the App Store before kind 44, and
  0.6.0 and TestFlight's first 0.6.1 builds, whose hello has no `offConsoleView`, take their picture off unasked while another
  user is on the Mac's screen);
- has had none 3 s or more into the stream: Even Motion times the decoder after a keyframe, not at a stream's first ones;
and for 40 s after any device asked for one: a picture that fails again after each keyframe asks ever less often, every 32 s in
the end, and the host does not see it wait. For the Mac, not the connection: a device that moves to another path is a new client
with its old wait. An ask that never arrives begins nothing (the connection is reliable: it is one that breaks).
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

Measured (2026-12-28, the pacing harness: the real StreamServer, a stand-in encoder with 1.5 MB keyframes and 40 kB frames at
60 fps, a shaped loopback of 4 ms; 117 s each, the load under 5). "Spikes": seconds whose worst frame age was over 40 ms.

| run | keyframes | Mbit/s | worst frame age of a second, p95 | spikes |
|---|---|---|---|---|
| 300 Mbit/s, before (4 s) | 30 | 22.3 | 43 ms | 30 |
| 15 s | 8 | 20.1 | 43 ms | 8 |
| **30 s** | **4** | **19.7** | **6 ms** | **4** |
| 60 s | 2 | 19.5 | 6 ms | 2 |
| an hour | 1 | 19.4 | 6 ms | 1 |
| 30 s, Sill 0.5.1 on the device | 30 | 22.3 | 43 ms | 30 |
| 150 Mbit/s, before | 30 | 22.3 | 83 ms | 32 |
| 150 Mbit/s, 30 s | 4 | 19.7 | 40 ms | 5 |
| 300 beside a 15 Mbit/s device, before and after | 29, 29 | 22.2, 22.2 | 44, 44 ms | 30, 29 |

30 s for that: seven of eight spikes gone, and the p95 back to that of a stream with none. 60 s would save one a minute more
and double the wait of whatever still leans on them unseen. A spike that is left is as high as before (43 and 83 ms).

The real host with the software encoder (75 s, a noise pattern, 12 to 15 fps, so 4 s of frames are 16 to 20 s): 5 keyframes before,
2 now, 5 with a device that records. There a keyframe is no larger than a frame, so it says when they come, not what they cost.

Reviewed by GPT-6.3 Astra (high). Changed for it: the 40 s after an ask, 0.6.0, the stream's start by time instead of by count, the
labels and notes it found too wide. Not changed: a keyframe's return can come after a frame or two of the next count went in,
which puts the next one that much later in 240, never sooner.

Then checked again by the same reviewer, which found the move to another path and TestFlight's first 0.6.1 builds.

Where it stands (2026-12-28; heavy work on sill was paused then). The last code commit, 7946fdc8, holds those two fixes and has
not been built as a whole. On it: `keyframe-interval` with its mutants, 54 other pure checks, and `device-files` alone. On the
commits before it: the release build, Scripts/recording-check (all ten cases, a keyframe every 4 s in the movie), the
measurements above, `device-gate` and `home-pacing` with their mutants, and the other pure checks. `device-files` failed once
beside three others at a time ("the panel's late answer"), and passed twice alone.
Still to run on it: the release build, Scripts/encoder-check/run.sh encoder (1 of 114 failed before 8ed162f3, the count
after a session's first keyframe; the fix has not been run), `device-gate` and `home-pacing` with their mutants, the stream.
Not verified, for the real devices: the hardware encoder's own cadence at 30 s and its keyframes' size, the spikes on Wi-Fi, Even
Motion's timing, and that no freeze comes back with the longer interval.
