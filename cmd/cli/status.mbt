///|
/// Set a failing command status after printing a diagnostic. On Node, let
/// buffered output drain naturally. Call only at the end of a command.
pub fn invalid(message : String) -> Unit {
  diagnostic(message)
  status(2)
}

///|
#cfg(target="js")
extern "js" fn diagnostic(message : String) -> Unit =
  #| message => { process.stderr.write(message + "\n"); }

///|
#cfg(not(target="js"))
fn diagnostic(message : String) -> Unit {
  println(message)
}

///|
#cfg(target="js")
extern "js" fn status(code : Int32) -> Unit =
  #| code => { process.exitCode = code; }

///|
#cfg(target="native")
extern "c" fn status(code : Int32) -> Unit = "exit"

///|
#cfg(target="wasm-gc")
fn status(code : Int32) -> Unit = "__moonbit_sys_unstable" "exit"

///|
#cfg(target="wasm")
fn status(code : Int32) -> Unit = "wasi_snapshot_preview1" "proc_exit"
