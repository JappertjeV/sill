**The picture is decoded once with Picture Smoothing and Picture in Picture both on (2026-12-27, branch `perf/pip-no-double-decode` from main at d4d1c0b).**

With a level of Picture Smoothing chosen and Picture in Picture on, every frame went to two decoders: Sill's renderer, whose picture
is on screen, and iOS's video layer under it, which Picture in Picture takes as Sill leaves (docs/steps/2026-12-15-smoothing.md named the
second decode as the price). Now the renderer alone decodes, and iOS's layer is given some of the pictures it decoded.

- `PictureSmoothing.route`: `system` is `stream`, `decoded` or `nothing` instead of yes or no; every route has one decoder.
- `HEVCDisplayView.shareDecoded`: the renderer's newest picture onto the layer, uncompressed, ten times a second while frames come and
  once more after the last (`PictureSmoothing.Sharing`). The layer is covered: its picture only has to be current as Sill leaves.
- Picture in Picture starts: the layer decodes for itself from the next keyframe, asked for at once. Until it comes the renderer goes
  on decoding for the layer, thirty pictures a second, and draws none (`bridges`), so the picture does not stand still for a round trip, or for seconds
  with a Mac that knows no ask (kind 44).
- Offered in the middle of a stream (the switch turned on): a picture at once, and no keyframe asked for any more.
- HDR turned on: the layer decodes from the first HDR keyframe, though the route is told by main a moment later.

Decisions:
- Not keyframes alone for the covered layer, the other way that was weighed: its picture would be as old as the last keyframe, up to 4 s,
  and longer if the Mac ever sends them less often; Picture in Picture would open on an old picture.
- Ten a second and not every frame: nobody sees them, and a tenth of a second is not seen as Picture in Picture opens.
- Looked for on the network queue by a timer, not handed over by the decoder's thread: a locked Mac's `blank`, a pause and a new format
  run on that queue, so no picture from before them can follow them onto the layer.
- The renderer's decoder may give any format (BGRA today): the layer takes what it gives.
- A last frame slow to decode is waited for, two seconds at most (`Sharing.looked`).
- An interrupted covered layer needs no keyframe now: it is flushed and given the renderer's picture again (`checkLayer`).

Verified on this Mac (`Tests/checks/picture-feed`, new: the picture's own view and renderer built for Mac Catalyst, real decoders, 240
frames fed as fast as a 120 fps stream; the machine was busy, so they took 2.4 to 2.7 s):

| Picture Smoothing on, Picture in Picture offered | given to iOS's layer to decode | given to Sill's renderer | decoded pictures shared |
|---|---|---|---|
| before | 240 | 240 | 0 |
| after | 0 | 240 | 24 |
| after, Picture in Picture started, the 59 frames before the keyframe | 0 | 59 | 17 |
| after, the 60 frames from it on | 60 | 0 | 0 |

The same with a decoder that gives 420f. Apart from the check, a layer in a small window on the Mac took decoded pictures (BGRA and 420f), a
flush, the stream's frames from a keyframe and decoded pictures again, kept its last picture over each flush and never failed.

Reviewed three times before the pull request by a second model (GPT-6.3 Astra), which found eight things, then six in how they were mended,
then three. All are mended; the last three were not looked at again. The ones worth knowing for later work here:
- The session's clean-up ran on main beside the timer, and an old picture could follow it: `clear` runs on the network queue now.
- HDR: the curve is known on the network queue before main tells the route, so the layer's feed follows the curve (`systemFeed`), and a late
  route for an SDR picture starts nothing over an HDR one.
- A keyframe that no decoder took was said to be "the picture is back", which ended the asks for another (older than this branch); and an
  ask heard after the keyframe it was for had come would have stayed open for good.
- The bridge is no layer that is kept: the renderer's layer goes as Picture in Picture starts (or Automatic is chosen), and it draws nothing.
- A keyframe the decoder takes and only then finds bad (not only one refused at once) asks for another: a still window sends none unasked.
- A bridge's end cleared its renderer to black, GPU work in the background: `clear(black: false)`.
Each has a check in `picture-feed` but the reading of the last picture together with whether one is still being decoded.

Not counted: with Automatic and Even Motion `DecodeTimer` decodes the first 24 frames after some keyframes beside iOS's layer, as before.

Not verified, and only a device can say: that iOS takes the picture into Picture in Picture as before when Sill leaves (AVKit with
decoded pictures on the layer); whether iOS leaves the renderer its decoder until the keyframe, once Sill is in the background (if not,
the picture stands still for that round trip); the pause, the lock and the return on a real screen; and what it saves in battery and heat.
`-SillFrameTest pip` on a device compares the two ways and none; in a session `-SillFrameLog 1` prints "fed: …" each second.

**Joined with 0.8.0 and the 4:2:0 decode (2026-12-29).** On top of pull request #13 the renderer's decoder gives the stream's own
range (420v) instead of BGRA. `picture-feed` read its luma as full range and failed five checks; its probe now goes by the
picture's format, and its second build forces 420f. Nothing in the app changed for it.
