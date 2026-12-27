**Window thumbnails are taken only while a device shows its window strip, and a device forgets those of closed windows (2026-12-27, branch `perf/on-demand-thumbnails` from main at d4d1c0bb, issue #7 of JappertjeV/sill).**

The battery wins' A4 (docs/steps/2026-12-23-battery-wins.md) stopped sending a thumbnail that had not changed, but the Mac still took
and encoded each one to find that out: every window every 6 s, the streamed one every 2 s, in full screen and under Settings too.

## What it does

- **The device says it** (kind 65's `thumbnails`, `DeviceTakes.generation` 2; docs/COMPATIBILITY.md): false once no strip of its has been
  in sight for 1 s (`ThumbnailPolicy.settle`), left out again at once as one is. In sight: a `WindowStrip` on screen, not tucked away by
  Hide Thumbnails While Typing, not behind the keyboard's stand-in or the phone's drawer (`stripOutOfSight`), not under Settings, its
  window of Sill's not in the background (with Picture in Picture too, or another window of Sill's in front on an iPad).
- **The Mac rests** (`WindowCatalog.thumbnailsShown`): while every connected device says so, a pass takes no thumbnail, and one under way
  stops at the next window. The window list goes on as before. As a device shows its strip a pass runs at once.
- **What that pass takes** is judged as at every pass, by the stamps kept from before (`CatalogLook.takesThumbnail`): a window whose last
  thumbnail is 6 s old or more, the streamed one if it moved since (30 s if not), never one in the Dock or on no screen. A strip that
  comes and goes costs at most one capture of the streamed window more each time.
- **With two devices** and one strip in sight, thumbnails go to both, as before, so the other has the newest when it shows its own.
- **Lock, off console, a device that joins**: untouched. Each still has its own gate, and `thumbStamps` is still emptied.
- **The device's bytes** (`ThumbnailData`): a closed window's go with the Mac's next list. They stayed until the session ended. A
  capture that ends after its window closed is not sent.

An older device says nothing and gets thumbnails all the time; an older Mac (generation 1) is told nothing of the strip.

## Numbers

Simulated by the code's own rules (`Tests/checks/thumbnail-demand`): 42 windows, the streamed one moving, one minute.

| | before | now |
|---|---|---|
| captures and JPEGs a minute, strip shown | 440 | 440 |
| the same, strip out of sight | 440 | 0 |
| thumbnails a device keeps after 1,000 windows, ten open at a time (5 kB each) | 1,000 (5,000 kB) | 10 (50 kB) |

Not measured on real windows: no process here had Screen Recording. `thumb.taken` in the log's second lines counts the captures,
beside `thumb.sent` and `thumb.same`; before this branch the two of those together were about the captures.

## Verified, and not

- `swift build -c release`, the iOS app (simulator, Debug), every pure check, `Scripts/quiet-check/run.sh` (two devices and an older
  one on loopback: the Mac says when it takes none and when again), and the mutants of `thumbnail-demand` and of `DeviceTakes`.
- GPT-6.3 Astra's review: an iPad window in the background, a capture that ends after its window closed, and the wiring no check saw.
- Not tried: a real device (that each layout says it as its strip goes and comes), real captures, any battery or CPU figure.

## Beside the Trackpad Only branch

Both change `DeviceTakes`. Joined, `takesThumbnails` is also false for a device that is only a trackpad (it shows no strip), `read` and
`next` carry both fields, and `hostSays` asks for `firstGeneration`, not `generation`: a host of generation 1 still reads kind 65.
