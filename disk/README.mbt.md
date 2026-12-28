# Disk guide

`Wyh123456559/peaktiles/disk` decodes WAV and RF64 files and reads indexes page
by page. It runs on Wasm and native. Functions are asynchronous, so call them
from `async fn main`. The examples below are tests that write into a temporary
directory.

## Index recordings and query them

```mbt check
///|
/// A mono 16-bit WAV file at 8000 Hz. Real programs use existing recordings.
async fn write_tone(path : String, frames : Int32, level : Int32) -> Unit {
  let b = Buffer()
  b.write_bytesview(b"RIFF")
  b.write_int_le(36 + frames * 2)
  b.write_bytesview(b"WAVEfmt ")
  for word in [16, 0x10001, 8000, 16000, 0x100002] {
    b.write_int_le(word)
  }
  b.write_bytesview(b"data")
  b.write_int_le(frames * 2)
  for _ in 0..<frames {
    b.write_byte(level.to_byte())
    b.write_byte((level >> 8).to_byte())
  }
  @fs.write_binary(path, b.to_bytes())
}

///|
async test "join two takes and find the quiet one" {
  let dir = @fs.tmpdir(prefix="guide")
  defer @fs.remove(dir, recursive=true)
  write_tone(dir + "/loud.wav", 6400, 16384)
  write_tone(dir + "/quiet.wav", 6400, 16)
  let index = dir + "/session.mpt2"
  let takes = [dir + "/loud.wav", dir + "/quiet.wav"]
  assert_eq(@disk.build_wav(takes, index), 12800L)

  let reader = @disk.Reader::cached(index, 32)
  defer reader.close()
  let columns = reader.query(0L, reader.frames, 2)
  assert_eq(columns[0].peaks[0].high, 0.5)
  assert_eq(columns[1].start, 6400L)
  assert_eq(reader.quiet(0.01, 4000L), [{ start: 6400L, end: 12800L, }])

  // Milliseconds are widened to whole bins of 64 frames.
  let view = reader.query_ms(500L, 1000L, 1)[0]
  assert_eq((view.start, view.end), (3968L, 8000L))
}
```

## Explain a failure

`AudioError` tells which recording is at fault and where. `describe` turns any
error into text for users. A failed call leaves no output file.

```mbt check
///|
async test "report a damaged recording" {
  let dir = @fs.tmpdir(prefix="guide")
  defer @fs.remove(dir, recursive=true)
  write_tone(dir + "/good.wav", 640, 1000)
  @fs.write_binary(dir + "/bad.wav", b"RIFF")
  let takes = [dir + "/good.wav", dir + "/bad.wav"]
  let index = dir + "/session.mpt2"
  let result = Ok(@disk.build_wav(takes, index)) catch { e => Err(e) }
  guard result is Err(error) &&
    error is @disk.InvalidInput(segment=2, offset=Some(0L), ..) else {
    fail("expected an error in the second recording")
  }
  assert_true(@disk.describe(error).has_suffix("too short for a WAV header"))
  assert_false(@fs.exists(index))
}
```
