# `thumbnail-demand`

**Checks:** the Mac takes window thumbnails only while a connected device shows its window strip (one that says nothing of it, an older one, counts as showing it; one of several is enough); when a device's strip is in sight (on screen, not under Settings, Sill not in the background); a simulated minute of 42 windows at the poll's 2 s, shown, hidden, and shown again after a short and a long while (every window at the first pass after 30 s out of sight; after 1.2 s between two polls the streamed one alone once more); the bytes a device keeps of its thumbnails through 1,000 windows opened and closed, and the same picture known again; and, read as text, the lines that join these to the catalog, the server and the client

**Compiles:** `Sources/StreamProtocol/ThumbnailPolicy.swift`, `Sources/StreamProtocol/DeviceTakes.swift`, `Sources/SillHost/CatalogLook.swift`
