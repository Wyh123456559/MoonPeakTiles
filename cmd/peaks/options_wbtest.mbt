///|
fn parse(argv : Array[String]) -> (String, Args) raise {
  match @argparse.parse_outcome(command_line(), argv~) {
    Parsed({ subcommand: Some((name, sub)), .. }) =>
      (name, { values: sub.values, })
    Failed(e) => raise e
    _ => fail("expected a command")
  }
}

///|
fn message(run : () -> Unit raise) -> String {
  try {
    run()
    ""
  } catch {
    e => e.to_string()
  }
}

///|
test "positions keep their order and trailing recordings are collected" {
  let (name, args) = parse(["resume", "cp", "2", "out", "a", "b", "c"])
  assert_eq(name, "resume")
  assert_eq(args.text("checkpoint"), "cp")
  assert_eq(args.int("completed"), 2)
  assert_eq(args.text("output"), "out")
  assert_eq(args.list("inputs"), ["a", "b", "c"])
  let (_, batch) = parse(["batch", "in", "out", "0", "64", "128", "eof"])
  assert_eq(batch.spans(1000L), [
    { start: 0L, end: 64L, },
    { start: 128L, end: 1000L, },
  ])
}

///|
test "incomplete, excess and misspelled commands are rejected" {
  for
    argv in [
      ["window", "in", "0", "eof", "4"],
      ["verify", "in", "extra"],
      ["stream", "out"],
      ["splice", "in", "out", "0"],
      ["strem", "out", "in"],
    ] {
    assert_true(message(() => ignore(parse(argv))).contains("Usage: peaks"))
  }
  assert_true(
    message(() => ignore(parse(["strem", "out", "in"]))).contains("'stream'"),
  )
}

///|
test "bad numbers name their argument" {
  let (_, args) = parse(["window", "in", "1x", "EOF", "2147483648", "out"])
  for
    (run, text) in [
      (
        () => ignore(args.int64("start")),
        "start: expected an integer, got \"1x\"",
      ),
      (() => ignore(args.end(64L)), "end: expected a frame number or eof"),
      (() => ignore(args.int("width")), "width: 2147483648 is out of range"),
      (() => ignore(args.double("start")), "start: expected a number"),
    ] {
    assert_true(message(run).contains(text))
  }
  let (_, odd) = parse(["splice", "in", "out", "0", "64", "128"])
  assert_true(message(() => ignore(odd.spans(256L))).contains("got 3 values"))
  let (_, bad) = parse(["batch", "in", "out", "0", "64", "x", "eof"])
  assert_true(message(() => ignore(bad.spans(256L))).contains("range 2"))
}
