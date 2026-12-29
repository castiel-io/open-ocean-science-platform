///|
fn run() -> Unit raise {
  let args = @argparse.Command(
    "phcheck",
    about="Screen pH uncertainty metadata in one B-Argo 3.1 file (CDF-1/2).",
    positionals=[@argparse.PositionArg("file", about="Local B profile")],
  ).parse()
  guard args.values.get("file") is Some([path]) else {
    fail("Expected one local B profile.")
  }
  let report = @argo.check_ph_error(@localfile.read_file(path))
  println(Json(report).stringify())
}

///|
fn main {
  run() catch {
    Failure(s) => @localfile.diagnostic(s)
    _ => @localfile.diagnostic("Invalid input or arguments. See --help.")
  }
}
