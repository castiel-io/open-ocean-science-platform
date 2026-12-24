///|
#export_name("observedModes")
pub fn observed_modes(
  id : String, meta : Array[Double], rows : Array[Array[Double]],
  top : Double, bottom : Double, count : Int, wavelength : Double,
) -> String {
  @hydro.lab_observed_modes(id, meta, rows, top, bottom, count, wavelength)
}

///|
#export_name("observedFlow")
pub fn observed_flow(
  first_id : String, first_meta : Array[Double], first : Array[Array[Double]],
  second_id : String, second_meta : Array[Double], second : Array[Array[Double]],
  targets : Array[Double], reference : Double,
) -> String {
  @hydro.lab_observed_flow(
    first_id, first_meta, first, second_id, second_meta, second, targets, reference,
  )
}
