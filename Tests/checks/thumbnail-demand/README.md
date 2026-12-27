# `thumbnail-demand`

**Checks:** the Mac takes window thumbnails only while a connected device shows its window strip (one that says nothing of it, an older one, counts as showing it; one of several is enough); when a device's strip is in sight (on screen, not under Settings, Sill not in the background); a simulated minute of 42 windows at the poll's 2 s, shown, hidden, and shown again after a short and a long while (every window due at the first pass after 6 s out of sight, none sooner than it would have been after 2 s); the bytes a device keeps of its thumbnails through 1,000 windows opened and closed, and the same picture known again

**Compiles:** `Sources/StreamProtocol/ThumbnailPolicy.swift`, `Sources/StreamProtocol/DeviceTakes.swift`, `Sources/SillHost/CatalogLook.swift`
