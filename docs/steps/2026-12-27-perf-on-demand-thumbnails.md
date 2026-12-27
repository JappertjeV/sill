**Window thumbnails are taken only while a device shows its window strip, and a device forgets those of closed windows (2026-12-27, branch `perf/on-demand-thumbnails` from main at d4d1c0bb, issue #7 of JappertjeV/sill).**

The battery wins' A4 (docs/steps/2026-12-23-battery-wins.md) stopped sending a thumbnail that had not changed, but the Mac still took
and encoded each one to find that out: every window every 6 s, the streamed one every 2 s, in full screen and under Settings too.

## What it does

- **The device says it** (kind 65's `thumbnails`, `DeviceTakes.generation` 2; docs/COMPATIBILITY.md): false once no strip of its has been
  in sight for 1 s (`ThumbnailPolicy.settle`), left out again at once as one is. In sight: a `WindowStrip` on screen, not tucked away by
  Hide Thumbnails While Typing, not behind the keyboard's stand-in or the phone's drawer (`stripOutOfSight`), not under Settings, Sill
  not in the background (Picture in Picture too).
- **The Mac rests** (`WindowCatalog.thumbnailsShown`): while every connected device says so, a pass takes no thumbnail, and one under way
  stops at the next window. The window list goes on as before. As a device shows its strip a pass runs at once.
- **What is due then** is judged by the stamps kept from before: after more than 6 s out of sight every window, after less only what
  would have been due anyway. So a strip that comes and goes never costs more than one that stays.
- **With two devices** and one strip in sight, thumbnails go to both, as before, so the other has the newest when it shows its own.
- **Lock, off console, a device that joins**: untouched. Each still has its own gate, and `thumbStamps` is still emptied.
- **The device's bytes** (`ThumbnailData`): a closed window's go with the Mac's next list. They stayed until the session ended.

An older device says nothing and gets thumbnails all the time; an older Mac (generation 1) is told nothing of the strip.

## Numbers

VERIFY

## Beside the Trackpad Only branch

Both change `DeviceTakes`. Joined, `takesThumbnails` is also false for a device that is only a trackpad (it shows no strip), `read` and
`next` carry both fields, and `hostSays` asks for `firstGeneration`, not `generation`: a host of generation 1 still reads kind 65.
