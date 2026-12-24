///|
fn optional_atlas(input : Array[String]?) -> @salinity.Atlas? raise {
  match input {
    None | Some([]) => None
    Some([dir]) => Some(@localatlas.read_atlas(dir))
    _ => raise @pipeline.Invalid("Expected one atlas directory.")
  }
}
