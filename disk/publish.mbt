///|
/// Create exclusively in the destination directory, then validate through
/// a new handle. Never remove a candidate we did not create.
async fn publish(
  dest : String,
  write : async (@fs.File) -> Unit,
  validate : async (String) -> Unit,
) -> Unit {
  guard !@fs.exists(dest) else { fail("destination exists: \{dest}") }
  let temp = dest + ".partial"
  let file = @fs.open(temp, mode=ReadWrite, create_mode=CreateNew)
  let mut moved = false
  defer (if !moved { @fs.remove(temp, allow_missing=true) })
  {
    defer file.close()
    write(file)
    file.sync()
  }
  validate(temp)
  @fs.rename(temp, dest, replace=false)
  moved = true
}

///|
async fn verify_paged(path : String) -> Unit {
  let reader = Reader::open(path)
  defer reader.close()
  reader.audit()
}

///|
/// Write a new MPT1 only after reopening the complete encoded index.
/// Example: `@disk.save(index, "take.mpt")`.
pub async fn save(index : @pt.PeakIndex, dest : String) -> Unit {
  let data = index.encode()
  publish(dest, file => file.write(data), path => {
    let actual = @fs.read_binary(path)
    guard actual == data else { fail("MPT1 readback mismatch") }
    ignore(@pt.PeakIndex::open(actual))
  })
}
