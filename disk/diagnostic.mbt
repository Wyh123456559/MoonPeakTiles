///|
/// Segments and channels are one-based. Frames and byte offsets start at
/// zero within the named file. Match AudioError::NonFinite to select a sample.
pub(all) suberror AudioError {
  NonFinite(
    path~ : String,
    segment~ : Int32,
    frame~ : Int64,
    channel~ : Int32,
    offset~ : Int64,
  )
  InvalidInput(
    path~ : String,
    segment~ : Int32,
    offset~ : Int64?,
    reason~ : String,
  )
}

///|
/// Describe the position and the cause in one line.
pub fn AudioError::message(self : AudioError) -> String {
  match self {
    NonFinite(path~, segment~, frame~, channel~, offset~) =>
      "segment \{segment} (\{path}), frame \{frame}, channel \{channel}, byte \{offset}: non-finite float PCM; supply finite samples"
    InvalidInput(path~, segment~, offset~, reason~) => {
      let location = match offset {
        Some(n) => ", byte \{n}"
        None => ""
      }
      "segment \{segment} (\{path})\{location}: \{reason}"
    }
  }
}

///|
pub impl Show for AudioError with fn output(self, logger) {
  logger.write_string(self.message())
}

///|
/// Text of any error from this module without internal source locations.
/// Example: `@disk.build_wav(paths, dest) catch { e => abort(@disk.describe(e)) }`.
pub fn describe(error : Error) -> String {
  match error {
    NonFinite(..) as e => e.message()
    InvalidInput(..) as e => e.message()
    Failure(text) =>
      match text.find(" FAILED: ") {
        Some(i) => text[i + 9:].to_owned()
        None => text
      }
    e => e.to_string()
  }
}

///|
fn audio_error(e : Error, path : String, segment : Int32) -> AudioError {
  match e {
    @pt.NonFinite(frame~, channel~, offset~) =>
      NonFinite(path~, segment~, frame~, channel~, offset~)
    @pt.Malformed(offset~, reason~) =>
      InvalidInput(path~, segment~, offset=Some(offset), reason~)
    _ => InvalidInput(path~, segment~, offset=None, reason=describe(e))
  }
}
