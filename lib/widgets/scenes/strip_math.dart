/// Where a looping strip stands after [travel]; [factor] is the layer's share
/// of the ground speed (far layers are slower).
double stripOffset(double travel, double factor, double strip) => (travel * factor) % strip;

/// Left edges of the copies of a [strip]-wide picture that cover [view].
Iterable<double> stripPlaces({required double offset, required double strip, required double view}) sync* {
  for (var x = -offset; x < view; x += strip) {
    yield x;
  }
}
