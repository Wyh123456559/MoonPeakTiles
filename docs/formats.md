# Formats and limits

All integers are little endian. Extrema are IEEE 754 binary64 values.

## WAV input

RIFF and RF64 files share one reader. It checks the complete chunk directory
before it decodes the first frame.

| Property | Accepted |
|---|---|
| Samples | Integer PCM up to 32 bits in whole bytes, IEEE float 32-bit |
| Headers | Plain and extensible. Valid bits may be fewer than the container |
| Channels and rate | 1–8 channels, 1 to 2147483647 Hz, same for all segments |
| Chunks | One `fmt ` before one nonempty `data`, other chunks in any position |
| RIFF size | Must equal the file length, or be left open as described below |
| RF64 | Leading `ds64` with the exact file size and up to 4096 table entries, all of them used |

- Samples of one byte are unsigned, longer ones signed. Depths such as 12 or 20
  bits fill the high bits of their bytes. Integers are divided so that full
  scale is -1.
- The pad byte after an odd final `data` chunk may be missing in RIFF, as in
  files from Python's `wave` module.
- FFmpeg counts that pad byte in the RF64 data length. It is ignored when the
  declared sample count shows that it is not audio.
- A nonzero RF64 sample count must match the data. Zero means unspecified.
- Metadata and speaker masks are skipped and not copied to the index.
- FFmpeg cannot fill in the sizes of a file that it writes to a pipe. It leaves
  RIFF and `data` at 0xFFFFFFFF, or all `ds64` fields at zero. The audio then
  extends to the end of the file and must end with a complete frame.
- Any other wrong size is an error. Programs that write one can often be repaired
  with `ffmpeg -i broken.wav -c copy fixed.wav`.

Compressed audio, 64-bit float, several `data` chunks, BW64 and Wave64 are not
supported.

## Pyramid

Each leaf bin covers 64 frames and stores the minimum and maximum of every
channel. Each higher level combines pairs of bins and carries an odd last one. A
query covers every column with the largest aligned bins, so the result equals a
scan of all samples.

## MPT2, the paged index

| Offset | Type | Field |
|---|---|---|
| 0 | 4 bytes | `MPT2` |
| 4 | Int32 | Sample rate |
| 8 | Int32 | Channels |
| 12 | Int64 | Frames, up to 2^40 |
| 20 | Int32 | Checksum |

Levels follow from leaves to root. A page holds up to 256 bins, in bin-major and
channel-minor order with the minimum first, and ends with a checksum. Short
pages have no padding. Checksums are Adler-32 of the Int64 file offset followed
by the header or page, so exchanged pages are detected. They protect against
accidental damage only.

## MPT1, the in-memory index

`MPT1`, then Int32 rate, channels and frames, then the leaves in the same order
as above, then Adler-32 of everything before it. Higher levels are rebuilt when
the file is opened. The limit is 2,000,000 channel bins, a file of 32,000,020
bytes.

## Source records

A `.sources` file has 68 bytes: `MPS1`, the SHA-256 digest of the recordings and
the SHA-256 digest of the index. The first digest covers, for each recording in
order, its Int64 length and all of its bytes including metadata.

## BBC audiowaveform

Both versions of the
[BBC format](https://github.com/bbc/audiowaveform/blob/master/doc/DataFormat.md)
are read as `.dat` and `.json`, with signed 8 or 16-bit pairs, 1–8 channels and
up to two million channel pixels.

| Output | Version |
|---|---|
| Mono `.dat` | 1 |
| Multichannel `.dat` | 2 |
| `.json` | 2 |

This matches the files that audiowaveform writes. Version 1 is always mono, and
its JSON form has no `channels` field. Unknown and duplicate JSON fields are
errors. Numbers must be exact integers, so `1.00` and `10e-1` are accepted and
`1.0000000000000001` is not. The format does not store the exact number of
frames. Peaks outside ±1 cannot be exported.
