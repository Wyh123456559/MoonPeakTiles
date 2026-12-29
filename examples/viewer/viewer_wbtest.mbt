///|
test "a narrow plot preserves opposite transients and the final partial pixel" {
  let b = @pt.PeakBuilder::new(8000, 1)
  let pcm = Array::make(129, 0.0)
  pcm[0] = 0.5
  pcm[128] = -1.0
  b.push(pcm[:])
  let index = b.finish()
  let energy = @pt.EnergyBuilder::new(8000, 1)
  energy.push(pcm[:])
  for
    view in [
      Recording(index, energy.finish()),
      Bbc(@pt.Waveform::from_index(index, 16)),
    ] {
    assert_eq(draw(view, 0, 3, 0, 1), "M0.5 51V198")
    assert_true((Some(draw(view, 3, 3, 0, 1)) catch { _ => None }) is None)
  }
}

///|
/// 8-bit mono at 1000 Hz with the sizes that a pipe leaves open.
fn recording(samples : Bytes) -> Bytes {
  b"RIFF\xff\xff\xff\xffWAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\xe8\x03\x00\x00\xe8\x03\x00\x00\x01\x00\x08\x00data\xff\xff\xff\xff" +
  samples
}

///|
test "one pass over a recording finds full-scale runs, pauses and levels" {
  // 1.024 s of tone, 0.512 s of silence, 1.024 s of tone with a clipped run.
  let samples = Bytes::makei(2560, i => {
    if i >= 2000 && i < 2004 {
      b'\x00'
    } else if i >= 1024 && i < 1536 {
      b'\x80'
    } else if i % 2 == 0 {
      b'\xc0'
    } else {
      b'\x40'
    }
  })
  let file = recording(samples)
  let task : Import = {
    reader: @pt.WavReader::new(file.length().to_int64()),
    meters: None,
  }
  assert_true((Some(task.finish()) catch { _ => None }) is None)
  while task.reader.wants() is Some((at, n)) {
    task.feed(file[at.to_int():at.to_int() + n].to_owned())
  }
  let (view, facts) = task.finish()
  inspect(
    facts.stringify(),
    content=(
      #|{"rate":1000,"channels":1,"step":64,"bins":40,"frames":2560,"clips":[[1,2000,2004]],"pauses":[[1030,1530]]}
    ),
  )
  inspect(
    levels(view, 0, 1).stringify(),
    content=(
      #|{"start":0,"end":70,"channels":[{"mean":0,"peak":0.5,"rms":0.5,"peak_dbfs":-6.020599913279624,"rms_dbfs":-6.020599913279624,"crest":1}]}
    ),
  )
  assert_eq(export_bbc(view).length, 40)
}

///|
test "a BBC file lists the pixels at its limits and has no levels" {
  let (view, facts) = open_bbc(
    @pt.Waveform::parse_json(
      (
        #|{"version":2,"channels":2,"sample_rate":8000,"samples_per_pixel":100,"bits":8,"length":2,"data":[-128,5,0,1,-3,4,-9,127]}
      ),
    ),
  )
  inspect(
    facts.stringify(),
    content=(
      #|{"rate":8000,"channels":2,"step":100,"bins":2,"frames":null,"clips":[[1,0,100],[2,100,200]],"pauses":null}
    ),
  )
  assert_eq(levels(view, 0, 2), Json::null())
}

///|
test "errors reach the page without source locations" {
  let text = try {
    ignore(@pt.Waveform::parse_json("{}"))
    ""
  } catch {
    e => message(e)
  }
  inspect(text, content="BBC missing field version")
}
