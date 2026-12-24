///|
async fn measure(path : String, pages : Int32) -> Array[@disk.Window] {
  let r = if pages == 0 {
    @disk.Reader::open(path)
  } else {
    @disk.Reader::cached(path, pages)
  }
  defer r.close()
  let spans : Array[@disk.Span] = []
  for i in 0..<1024 {
    let start = (i * 17 % 32).to_int64() * 64L
    spans.push({ start, end: start + 16384L, })
  }
  let start = @async.now()
  let results = []
  for s in spans {
    results.push(r.query(s.start, s.end, 1)[0])
  }
  let elapsed = @async.now() - start
  let (hits, reads, _) = r.cache_stats()
  println(
    "capacity=\{pages} queries=1024 elapsed_ms=\{elapsed} page_reads=\{reads} hits=\{hits}",
  )
  if pages == 0 {
    let t = @async.now()
    let batch = r.batch(spans[:])
    let ms = @async.now() - t
    let (_, after, _) = r.cache_stats()
    assert_eq(batch, results)
    println("batch_ms=\{ms} batch_reads=\{after-reads}")
  }
  results
}

///|
async fn main {
  guard @env.args()[1:] is [path, repetitions] else {
    fail("usage: bench WAV REPETITIONS")
  }
  let n = @string.parse_int(repetitions)
  guard n >= 1 && n <= 1000 else { fail("choose 1..1000 repetitions") }
  let dir = @fs.tmpdir(prefix="peakbench")
  defer @fs.remove(dir, recursive=true)
  let index = dir + "/bench.mpt2"
  let start = @async.now()
  let frames = @disk.build_wav(Array::make(n, path), index)
  let elapsed = @async.now() - start
  guard frames >= 18368L else { fail("benchmark needs at least 18368 frames") }
  let size = @fs.file_size(index)
  println("frames=\{frames} bytes=\{size} build_ms=\{elapsed}")
  let baseline = measure(index, 0)
  assert_eq(measure(index, 32), baseline)
}
