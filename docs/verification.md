# Verification

Run these commands from the repository root with MoonBit 1.0.0-rc3. CI runs all
of them on Linux and those without FFmpeg, npm or sha256sum on Windows as well.
macOS has its own [workflow](../.github/workflows/macos.yml), which runs for
pull requests and on demand because GitHub often has no free machine for it. The scripts in `checks/` clean up their temporary files.

| Check | Independent reference | Needs |
|---|---|---|
| `moon test` | Values worked out by hand and direct scans of the samples | |
| `checks/cli.mbtx` | Results of related commands, native against Wasm | C compiler for native |
| `checks/convert.mbtx` | Exact decimal numbers and the 40 MB limit | |
| `checks/consumer.mbtx` | A separate module that uses the package archive | tar or unzip |
| `checks/encodings.mbtx` | Samples decoded by FFmpeg | FFmpeg |
| `checks/rf64.mbtx` | Samples decoded by FFmpeg, frame count from ffprobe | FFmpeg |
| `checks/interop.mbtx` | BBC waveform-data 4.5.2 | Node.js, npm |
| `checks/site.mbtx` | Command line output for the same recording | Node.js |
| `checks/piano.sha256` | Files written by an earlier revision | sha256sum |

## Command line

```sh
moon run --deny-warn checks/cli.mbtx -- native wasm
```

The script runs every command on the bundled recording, checks the results and
common mistakes, and requires identical files from both targets. Pass `wasm`
alone if there is no C compiler.

## WAV encodings

```sh
moon run --deny-warn checks/encodings.mbtx
```

FFmpeg creates 13671 frames in each of five encodings with 1, 2, 3 and 6
channels, as RIFF and RF64, each with complete sizes and with the open sizes of
a pipe. The check compares every 64-frame column of all 80 files with FFmpeg's
own decoding.

## One recording beyond 4 GiB

```sh
moon run --deny-warn checks/rf64.mbtx -- small
moon run --deny-warn checks/rf64.mbtx -- large
```

The large run needs 5 GiB of temporary space. FFmpeg repeats the bundled
recording 1,522 times into one mono PCM32 RF64 file with 4,295,692,800 bytes of
audio. The check indexes that file, verifies every page and compares the last 16
seconds, which cross the 4 GiB boundary, with a separate FFmpeg decoding. Only
this window is compared sample by sample. The small run uses one repetition. CI
selects the large run on push and the small run on pull requests.

## BBC waveform-data

```sh
npm install --prefix ../bbc --ignore-scripts --no-save waveform-data@4.5.2
moon run --deny-warn checks/interop.mbtx -- ../bbc/node_modules/waveform-data
```

The BBC library (LGPL-3.0, used for this test only) reads the `.dat` and `.json`
files, compares all pixels and exports each format again. The exports convert
back to the original bytes. This covers stereo and mono at 8 and 16 bits.

## Browser demo

```sh
moon run --deny-warn checks/site.mbtx -- _site
```

The script writes the published form of the waveform inspector to `_site`. It
then loads the module of that page in Node.js, passes the sample recording to it
in the requested ranges and compares the exported BBC data with the file from
the command line. Drawing and playback need a look in a browser. After a push to
`main`, [another workflow](../.github/workflows/pages.yml) publishes the page.

## Packaged library

```sh
moon package
moon run checks/consumer.mbtx -- _build/publish/Wyh123456559-peaktiles-0.2.0.zip wasm
```

The archive is extracted beside a new module that imports both public packages,
indexes the bundled recording and checks several results. Only use an archive
that you built yourself. This does not test the download from mooncakes.io.

## Files from earlier versions

The hashes in `checks/piano.sha256` belong to files written by revision
[`aa9f775`](https://github.com/Wyh123456559/MoonPeakTiles/commit/aa9f775). The
current writer must produce the same bytes. On Linux, in a fresh checkout:

```sh
moon run cmd/peaks --target native -- build examples/piano.wav native.mpt
moon run cmd/peaks --target native -- pack native.mpt piano.mpt2
sha256sum --check checks/piano.sha256
```

## Benchmark

```sh
moon build examples/bench --target native --release
_build/native/release/build/examples/bench/bench.exe examples/piano.wav 30
```

The last argument repeats the 16-second recording. The program reports the time
to build and check an index, then answers 1024 queries over 32 overlapping
ranges without a cache, with a cache of 32 pages and as one batch. It requires
equal results.

Version 0.1.0 gave these values in one run on Linux x86-64 under WSL (i9-14900HX,
MoonBit 1.0.0-rc2, native release). Memory was read with `/usr/bin/time -f %M`.

| Duration | Index bytes | Build ms | Peak process RSS KiB | Plain / cached / batch ms |
|---|---:|---:|---:|---:|
| 16 s | 706268 | 33 | 3828 | 378 / 1 / 1 |
| 480 s | 21178604 | 829 | 3348 | 416 / 2 / 2 |

Without a cache the queries read 7648 pages, otherwise 10. The queried region
fits the cache and operating system caching is not controlled, so these numbers
do not predict random access to a large index.
