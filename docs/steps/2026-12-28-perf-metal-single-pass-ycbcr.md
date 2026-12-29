**Picture Smoothing draws in one pass where that is enough, and decodes to 4:2:0 (2026-12-28, branch `perf/metal-single-pass-ycbcr` from main at d4d1c0b).** JappertjeV/sill#6.

Every level but Automatic drew each frame in two passes through an `.rgba16Float` texture of 27 to 46 MB, from BGRA that
VideoToolbox had converted the frame to. Both are gone where they bought nothing:

- **One pass** (`PictureSmoothing.passes`, `Plan.only`, `StreamShader.only`) for None, for a picture one for one on whole
  pixels at any level (every filter is a copy there), and for Low where the picture shrinks in neither direction. Low
  that shrinks keeps both passes: its filter widens so that fine detail averages, and one blend of 2 × 2 comes out up to
  70/255 different. Medium and High keep them at any other size. The blend reads its four pixels: the sampler blends in
  steps of 1/256 of a pixel.
- **4:2:0** (`makeSession`, `StreamShader.Colour`): the decoder's own two planes in the stream's own range, made RGB in
  the shader by the matrix VideoToolbox writes on each frame. The colour plane lies on the top left of its four pixels:
  that is how VideoToolbox makes BGRA on a Mac, though it writes "Left" on the frames, so the picture is the one it was.
  HDR is still the system's layer's (`route`, unchanged).
- The console says which it is when it changes: "smoothing: 2804×1700 into 2804×1700, lanczos, in one pass".

**The decoded buffers changed format**: what reads this renderer's `CVPixelBuffer`s now gets `420f` or `420v`, not BGRA
(`PictureLuma` reads both). `DecodeTimer` shares the session, so the decoding time Even Motion leads by is the shorter one.

**Measured** on a Mac's M3 (`Tests/checks/picture-smoothing/run.sh --bench`), other work running beside it, so compare the
columns and not the days; into 2804 × 1700, the median of 300 frames:

| | before | one pass, BGRA | now, 4:2:0 |
|---|---|---|---|
| None, from 3024 × 1898 | 1.73 ms, 43 MB between | 0.66 ms | 0.38 ms, 0 MB |
| High, one for one | 4.94 ms, 39 MB | 1.15 ms | 0.69 ms, 0 MB |
| Medium, one for one | 2.12 ms, 39 MB | 0.80 ms | 0.33 ms, 0 MB |
| Low, from 1920 × 1200 | 1.77 ms, 27 MB | 0.80 ms | 0.81 ms, 0 MB |
| Low, from 3024 × 1898 | 3.49 ms, 43 MB | two passes | 2.95 ms, 43 MB |
| High, from 3024 × 1898 | 7.73 ms, 43 MB | two passes | 8.11 ms, 43 MB |

Decoding a frame of 3024 × 1898: 3.82 ms and 23.0 MB to BGRA, 1.34 ms and 8.8 MB to 4:2:0.

**Verified:** `picture-smoothing` (120 model checks, 127 on the GPU, also under Metal's API validation; 57 mutants caught):
one pass against two is exact for a copy and within 1/255 for a blend; the planes against VideoToolbox's BGRA within
2/255, of buffers and of real HEVC streams, BT.709, BT.601 and none named, both ranges. The iOS app builds (Debug, simulator).

**Reviewed** by GPT-6.3 Astra. Taken: the streams above, and noise in the benchmark in place of plain textures. Not taken:
None may pick the other of two pixels where, zoomed, a sample falls within about 0.000005 of a pixel of their border:
neither is the right one.

**Not verified, needs a device:** the times, heat and battery on an iPhone, and that its decoder places colour as a Mac's does
(small coloured text, a level against Automatic).
