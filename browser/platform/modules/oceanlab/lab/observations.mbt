///|
#export_name("observedModes")
pub fn observed_modes(
  id : String, meta : FixedArray[Double], rows : FixedArray[FixedArray[Double]],
  top : Double, bottom : Double, count : Int, wavelength : Double,
) -> String {
  let meta = Array::from_fixed_array(meta)
  let rows = read_rows(rows)
  @hydro.lab_observed_modes(id, meta, rows, top, bottom, count, wavelength)
}

///|
#export_name("observedFlow")
pub fn observed_flow(
  first_id : String, first_meta : FixedArray[Double], first : FixedArray[FixedArray[Double]],
  second_id : String, second_meta : FixedArray[Double], second : FixedArray[FixedArray[Double]],
  targets : FixedArray[Double], reference : Double,
) -> String {
  let first_meta = Array::from_fixed_array(first_meta)
  let first = read_rows(first)
  let second_meta = Array::from_fixed_array(second_meta)
  let second = read_rows(second)
  let targets = Array::from_fixed_array(targets)
  @hydro.lab_observed_flow(
    first_id, first_meta, first, second_id, second_meta, second, targets, reference,
  )
}
