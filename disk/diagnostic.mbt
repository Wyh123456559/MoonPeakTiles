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
priv suberror BadFloat {
  InvalidSample(Int64, Int32, Int64)
}

///|
fn audio_error(e : Error, path : String, segment : Int32) -> AudioError {
  match e {
    InvalidSample(frame, channel, offset) =>
      NonFinite(path~, segment~, frame~, channel~, offset~)
    @wav.InvalidStream(_, pos, message) =>
      InvalidInput(path~, segment~, offset=Some(pos), reason=message)
    _ => InvalidInput(path~, segment~, offset=None, reason=e.to_string())
  }
}
