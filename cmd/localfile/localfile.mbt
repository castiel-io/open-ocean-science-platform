///|
/// Read a nonempty regular file with a byte cap. Empty output indicates
/// an invalid size, an unsupported file or a read error.
extern "js" fn read_bounded(path : String, limit : Int32) -> Bytes =
  #| (path, limit) => {
  #|   const empty = new Uint8Array();
  #|   let fd, fs;
  #|   try {
  #|     fs = process.getBuiltinModule("fs");
  #|     fd = fs.openSync(path, fs.constants.O_RDONLY | fs.constants.O_NONBLOCK);
  #|     const stat = fs.fstatSync(fd);
  #|     if (!stat.isFile() || !stat.size || stat.size > limit) return empty;
  #|     const data = new Uint8Array(stat.size);
  #|     let pos = 0;
  #|     while (pos < data.length) {
  #|       const n = fs.readSync(fd, data, pos, data.length - pos, null);
  #|       if (!n) return empty;
  #|       pos += n;
  #|     }
  #|     return fs.fstatSync(fd).size === data.length ? data : empty;
  #|   } catch {
  #|     return empty;
  #|   } finally {
  #|     if (fd !== undefined) fs.closeSync(fd);
  #|   }
  #| }

///|
/// Read at most limit bytes. The default cap is 16 MiB.
pub fn read_file(path : String, limit~ : Int32 = 16777216) -> Bytes {
  read_bounded(path, limit)
}

///|
pub extern "js" fn diagnostic(message : String) -> Unit =
  #| message => { process.stderr.write(message + "\n"); process.exitCode = 2; }
