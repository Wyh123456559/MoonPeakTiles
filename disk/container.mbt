///|
/// The single audio chunk of a RIFF or RF64 file.
priv struct Track {
  format : Format
  start : Int64
  frames : Int64
}

///|
/// Sizes that RF64 stores outside the chunk headers.
priv struct Ds64 {
  data : Int64
  frames : Int64
  entries : Int32
  table : Map[Int32, Array[Int64]]
}

///|
/// Sentinel entries for non-data chunks are resolved in table order per ID.
async fn read_ds64(file : @fs.File, size : Int64) -> Ds64 {
  guard size >= 48L else { raise Malformed(size, "truncated RF64 header") }
  let h = file.at(0L).read_exactly(48)
  guard word(h, 4) == -1 && h[12:16] == b"ds64" && get64(h, 20) == size - 8L else {
    raise Malformed(
      4L, "expected an RF64 size sentinel and a leading ds64 with the exact file size",
    )
  }
  let entries = word(h, 44)
  guard entries >= 0 &&
    entries <= 4096 &&
    word(h, 16) == 28 + 12 * entries &&
    48L + 12L * entries.to_int64() <= size else {
    raise Malformed(16L, "invalid ds64 table length (maximum 4096 entries)")
  }
  let table : Map[Int32, Array[Int64]] = Map([])
  if entries > 0 {
    let bytes = file.at(48L).read_exactly(entries * 12)
    for j in 0..<entries {
      let i = (entries - 1 - j) * 12
      let key = word(bytes, i)
      let sizes = table.get(key).unwrap_or([])
      sizes.push(get64(bytes, i + 4))
      table[key] = sizes
    }
  }
  { data: get64(h, 28), frames: get64(h, 36), entries, table, }
}

///|
/// Validate the entire chunk directory before decoding the first frame.
async fn find_audio(file : @fs.File, size : Int64) -> Track {
  guard size >= 12L else { raise Malformed(0L, "too short for a WAV header") }
  let head = file.at(0L).read_exactly(12)
  let large = head[:4] == b"RF64"
  guard (large || head[:4] == b"RIFF") && head[8:] == b"WAVE" else {
    raise Malformed(0L, "expected a RIFF or RF64 WAVE file")
  }
  let ds64 = if large { Some(read_ds64(file, size)) } else { None }
  let declared = extent(head, 4) + 8L
  guard large || declared == size else {
    raise Malformed(
      4L,
      "RIFF header declares \{declared} bytes but the file has \{size}",
    )
  }
  let mut pos = match ds64 {
    Some(d) => 48L + 12L * d.entries.to_int64()
    None => 12L
  }
  let mut used = 0
  let mut format : Format? = None
  let mut data : (Int64, Int64)? = None
  let mut fact : Int64? = None
  while pos < size {
    guard size - pos >= 8L else {
      raise Malformed(pos, "truncated chunk header")
    }
    let chunk = file.at(pos).read_exactly(8)
    let id = chunk[:4]
    let start = pos + 8L
    let len = match ds64 {
      Some(d) if word(chunk, 4) == -1 =>
        if id == b"data" {
          d.data
        } else {
          guard d.table.get(word(chunk, 0)) is Some(sizes) &&
            sizes.pop() is Some(n) else {
            raise Malformed(pos, "missing ds64 size for this chunk")
          }
          used += 1
          n
        }
      _ => extent(chunk, 4)
    }
    guard len >= 0L && len <= size - start else {
      raise Malformed(pos, "chunk extends beyond the end of the file")
    }
    // Python's wave module omits the pad after an odd final RIFF data chunk.
    let unpadded = !large && id == b"data" && start + len == size
    let next = start + len + (if unpadded { 0L } else { len % 2L })
    guard next <= size else { raise Malformed(pos, "missing chunk pad byte") }
    if id == b"fmt " {
      guard format is None && len >= 16L else {
        raise Malformed(pos, "short or repeated fmt chunk")
      }
      format = Some(
        parse_format(file.at(start).read_exactly(len.min(40L).to_int()), start),
      )
    } else if id == b"data" {
      guard format is Some(_) && data is None else {
        raise Malformed(pos, "expected one data chunk after fmt")
      }
      guard ds64 is None || (ds64 is Some(d) && d.data == len) else {
        raise Malformed(pos, "data length differs from ds64")
      }
      data = Some((start, len))
    } else if large && id == b"fact" {
      guard fact is None && len >= 4L else {
        raise Malformed(pos, "invalid RF64 fact")
      }
      fact = Some(extent(file.at(start).read_exactly(4), 0))
    } else if large && id == b"ds64" {
      raise Malformed(pos, "duplicate ds64")
    }
    pos = next
  }
  guard format is Some(f) && data is Some((start, len)) else {
    raise Malformed(size, "missing fmt or data chunk")
  }
  let stride = f.stride.to_int64()
  // FFmpeg includes the pad byte of an odd data chunk in the ds64 length.
  // Its exact sample count identifies that byte, which is not audio.
  let len = if ds64 is Some(d) &&
    d.frames > 0L &&
    d.frames <= len / stride &&
    d.frames * stride + 1L == len &&
    len % 2L == 0L {
    len - 1L
  } else {
    len
  }
  guard len % stride == 0L else {
    raise Malformed(start, "data chunk ends inside a frame")
  }
  let frames = len / stride
  guard frames > 0L else { raise Malformed(start, "no audio frames") }
  if ds64 is Some(d) {
    guard used == d.entries else { raise Malformed(44L, "unused ds64 entries") }
    guard (d.frames == 0L || d.frames == frames) &&
      (fact is None || (fact is Some(n) && (n == 4294967295L || n == frames))) else {
      raise Malformed(
        36L,
        "declared sample count differs from \{frames} frames",
      )
    }
  }
  { format: f, start, frames, }
}

///|
/// Decode at most 64 KiB per block and hand complete frames to `accept`.
async fn decode_track(
  file : @fs.File,
  track : Track,
  accept : async (Pcm) -> Unit,
) -> Unit {
  let f = track.format
  let source = file.at(track.start)
  let mut done = 0L
  while done < track.frames {
    let n = (track.frames - done).min((65536 / f.stride).to_int64()).to_int()
    let data = source.read_exactly(n * f.stride)
    let samples = Array::makei(n * f.channels, i => decode(data, i * f.width, f))
    if f.float {
      for i, value in samples {
        guard value.is_finite() else {
          raise InvalidSample(
            done + (i / f.channels).to_int64(),
            i % f.channels + 1,
            track.start + done * f.stride.to_int64() + i.to_int64() * 4L,
          )
        }
      }
    }
    accept({ rate: f.rate, channels: f.channels, samples, })
    done += n.to_int64()
  }
}

///|
async fn scan_audio(
  path : String,
  remaining : Int64,
  accept : async (Pcm) -> Unit,
) -> Unit {
  let src = @fs.open(path, mode=ReadOnly)
  defer src.close()
  guard src.kind() == @fs.Regular else { fail("expected a regular WAV file") }
  let track = find_audio(src, src.size())
  guard track.frames <= remaining else {
    fail("recording exceeds the 2^40 frame limit")
  }
  decode_track(src, track, accept)
}
