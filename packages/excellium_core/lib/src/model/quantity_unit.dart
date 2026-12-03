import 'dart:math' as math;

/// What a Quantity column measures. Its values can be entered in any unit of
/// that dimension that converts to the one of the column.
enum QuantityDimension {
  /// Pieces, bags, lots: units that do not convert into one another.
  count,
  mass,
  volume,
  length,
  area,
  temperature,
  speed,
  energy,
  power,
  pressure,
  data;

  /// In the order offered to the user.
  List<QuantityUnit> get units => [
    for (final unit in QuantityUnit.values)
      if (unit.dimension == this) unit,
  ];
}

/// The unit of a Quantity column, in which its values are stored and shown.
///
/// Symbols follow French usage (`o` for octet, `nd` for nœud, `ch` for the
/// metric horsepower).
enum QuantityUnit {
  piece.counted('pce', otherSymbols: ['pc', 'pcs', 'pces', 'pièce', 'pièces']),
  bag.counted('sac', otherSymbols: ['sacs']),
  lot.counted('lot', otherSymbols: ['lots']),

  millimeter(QuantityDimension.length, 'mm', 0.001),
  centimeter(QuantityDimension.length, 'cm', 0.01),
  decimeter(QuantityDimension.length, 'dm', 0.1),
  meter(QuantityDimension.length, 'm', 1),
  decameter(QuantityDimension.length, 'dam', 10),
  hectometer(QuantityDimension.length, 'hm', 100),
  kilometer(QuantityDimension.length, 'km', 1000),
  inch(QuantityDimension.length, 'in', 0.0254, otherSymbols: ['po', '"']),
  foot(QuantityDimension.length, 'ft', 0.3048, otherSymbols: ['pi', "'"]),
  yard(QuantityDimension.length, 'yd', 0.9144),
  mile(QuantityDimension.length, 'mi', 1609.344),

  squareMillimeter(QuantityDimension.area, 'mm²', 1e-6),
  squareCentimeter(QuantityDimension.area, 'cm²', 1e-4),
  squareDecimeter(QuantityDimension.area, 'dm²', 0.01),
  squareMeter(QuantityDimension.area, 'm²', 1),
  are(QuantityDimension.area, 'a', 100),
  hectare(QuantityDimension.area, 'ha', 1e4),
  squareKilometer(QuantityDimension.area, 'km²', 1e6),
  squareFoot(QuantityDimension.area, 'ft²', 0.09290304),
  acre(QuantityDimension.area, 'ac', 4046.8564224),

  milliliter(QuantityDimension.volume, 'mL', 0.001),
  centiliter(QuantityDimension.volume, 'cL', 0.01),
  deciliter(QuantityDimension.volume, 'dL', 0.1),
  liter(QuantityDimension.volume, 'L', 1),
  hectoliter(QuantityDimension.volume, 'hL', 100),
  cubicCentimeter(QuantityDimension.volume, 'cm³', 0.001, otherSymbols: ['cc']),
  cubicDecimeter(QuantityDimension.volume, 'dm³', 1),
  cubicMeter(QuantityDimension.volume, 'm³', 1000),
  usGallon(QuantityDimension.volume, 'gal', 3.785411784),

  milligram(QuantityDimension.mass, 'mg', 0.001),
  centigram(QuantityDimension.mass, 'cg', 0.01),
  decigram(QuantityDimension.mass, 'dg', 0.1),
  gram(QuantityDimension.mass, 'g', 1),
  decagram(QuantityDimension.mass, 'dag', 10),
  hectogram(QuantityDimension.mass, 'hg', 100),
  kilogram(QuantityDimension.mass, 'kg', 1000),
  quintal(QuantityDimension.mass, 'q', 1e5),
  tonne(QuantityDimension.mass, 't', 1e6),
  ounce(QuantityDimension.mass, 'oz', 28.349523125),
  pound(QuantityDimension.mass, 'lb', 453.59237, otherSymbols: ['lbs']),

  celsius(
    QuantityDimension.temperature,
    '°C',
    1,
    offsetToReference: 273.15,
    otherSymbols: ['C', 'ºC'],
  ),
  fahrenheit(
    QuantityDimension.temperature,
    '°F',
    5 / 9,
    offsetToReference: 459.67 * 5 / 9,
    otherSymbols: ['F', 'ºF'],
  ),
  kelvin(QuantityDimension.temperature, 'K', 1, otherSymbols: ['°K']),

  meterPerSecond(QuantityDimension.speed, 'm/s', 1),
  kilometerPerHour(
    QuantityDimension.speed,
    'km/h',
    1 / 3.6,
    otherSymbols: ['kmh', 'kph'],
  ),
  milePerHour(QuantityDimension.speed, 'mph', 0.44704, otherSymbols: ['mi/h']),
  knot(QuantityDimension.speed, 'nd', 1852 / 3600, otherSymbols: ['kn', 'kt']),

  joule(QuantityDimension.energy, 'J', 1),
  kilojoule(QuantityDimension.energy, 'kJ', 1e3),
  megajoule(QuantityDimension.energy, 'MJ', 1e6),
  wattHour(QuantityDimension.energy, 'Wh', 3600),
  kilowattHour(QuantityDimension.energy, 'kWh', 3.6e6),
  megawattHour(QuantityDimension.energy, 'MWh', 3.6e9),
  calorie(QuantityDimension.energy, 'cal', 4.184),
  kilocalorie(QuantityDimension.energy, 'kcal', 4184),

  watt(QuantityDimension.power, 'W', 1),
  kilowatt(QuantityDimension.power, 'kW', 1e3),
  megawatt(QuantityDimension.power, 'MW', 1e6),
  metricHorsepower(QuantityDimension.power, 'ch', 735.49875),

  pascal(QuantityDimension.pressure, 'Pa', 1),
  hectopascal(QuantityDimension.pressure, 'hPa', 100),
  kilopascal(QuantityDimension.pressure, 'kPa', 1e3),
  megapascal(QuantityDimension.pressure, 'MPa', 1e6),
  millibar(QuantityDimension.pressure, 'mbar', 100),
  bar(QuantityDimension.pressure, 'bar', 1e5),
  atmosphere(QuantityDimension.pressure, 'atm', 101325),
  poundPerSquareInch(QuantityDimension.pressure, 'psi', 6894.757293168),

  byte(QuantityDimension.data, 'o', 1, otherSymbols: ['B']),
  kilobyte(QuantityDimension.data, 'ko', 1e3, otherSymbols: ['kB']),
  megabyte(QuantityDimension.data, 'Mo', 1e6, otherSymbols: ['MB']),
  gigabyte(QuantityDimension.data, 'Go', 1e9, otherSymbols: ['GB']),
  terabyte(QuantityDimension.data, 'To', 1e12, otherSymbols: ['TB']),
  kibibyte(QuantityDimension.data, 'Kio', 1024, otherSymbols: ['KiB']),
  mebibyte(QuantityDimension.data, 'Mio', 1048576, otherSymbols: ['MiB']),
  gibibyte(QuantityDimension.data, 'Gio', 1073741824, otherSymbols: ['GiB']),
  tebibyte(QuantityDimension.data, 'Tio', 1099511627776, otherSymbols: ['TiB']);

  const QuantityUnit(
    this.dimension,
    this.symbol,
    double this.factorToReference, {
    this.offsetToReference = 0,
    this.otherSymbols = const [],
  });

  /// A unit of [QuantityDimension.count], which converts to no other.
  const QuantityUnit.counted(this.symbol, {this.otherSymbols = const []})
    : dimension = QuantityDimension.count,
      factorToReference = null,
      offsetToReference = 0;

  final QuantityDimension dimension;
  final String symbol;

  /// A value in this unit, times this factor, plus [offsetToReference], is the
  /// same value in the reference unit of its dimension: gram, liter, meter,
  /// square meter, kelvin, meter per second, joule, watt, pascal, octet.
  /// `null` for a unit that converts to no other.
  final double? factorToReference;

  /// Only temperatures have one: 0 °C is 273.15 K.
  final double offsetToReference;

  /// Also accepted in an entry, besides [symbol]: English symbols, and those
  /// without a degree sign or a superscript.
  final List<String> otherSymbols;

  /// Whether a value in this unit has a value in [target]: kilometers do in
  /// meters, kilograms do not, and neither do bags in pieces.
  bool convertsTo(QuantityUnit target) =>
      target == this ||
      (target.dimension == dimension &&
          factorToReference != null &&
          target.factorToReference != null);

  /// Rounded to 12 significant digits, which removes the noise of binary
  /// floating point: 1.1 km is 1100 m, not 1100.0000000000002. Only for a
  /// [target] this unit [convertsTo].
  ///
  /// The digits are counted from the largest term of the conversion, not from
  /// the result: subtracting the offset of a temperature leaves a noise as
  /// large as the offset allows, and 0 °F converted to °C and back must give
  /// 0 °F, not -4e-11 °F.
  double convert(double value, QuantityUnit target) {
    if (target == this) return value;
    final factor = factorToReference;
    final targetFactor = target.factorToReference;
    if (target.dimension != dimension ||
        factor == null ||
        targetFactor == null) {
      throw ArgumentError.value(
        target,
        'target',
        '$this does not convert to it',
      );
    }
    final inReference = value * factor + offsetToReference;
    final converted = (inReference - target.offsetToReference) / targetFactor;
    if (converted == 0 || !converted.isFinite) return converted;
    final largestTerm =
        [
          value * factor,
          offsetToReference,
          target.offsetToReference,
        ].map((term) => term.abs()).reduce(math.max) /
        targetFactor;
    final decimals = 11 - (math.log(largestTerm) / math.ln10).floor();
    // toStringAsFixed takes 0 to 20 decimals.
    if (decimals < 0 || decimals > 20) {
      return double.parse(converted.toStringAsPrecision(12));
    }
    final rounded = double.parse(converted.toStringAsFixed(decimals));
    // Not -0.0, whose sign could show.
    return rounded == 0 ? 0 : rounded;
  }
}

/// The unit written [symbol] (or one of its other symbols), looked for among
/// the units of [within] first. `m2` and `m^2` stand for `m²`. Case is ignored,
/// except for a leading M: `mW` would be a milliwatt, not a megawatt. `null`
/// if no unit has that symbol.
QuantityUnit? quantityUnitWithSymbol(
  String symbol, {
  QuantityDimension? within,
}) {
  final wanted = _comparableSymbol(symbol);
  if (wanted.isEmpty) return null;
  final candidates = [
    ...?within?.units,
    for (final unit in QuantityUnit.values)
      if (unit.dimension != within) unit,
  ];
  for (final unit in candidates) {
    for (final candidate in [unit.symbol, ...unit.otherSymbols]) {
      if (_comparableSymbol(candidate) == wanted) return unit;
    }
  }
  return null;
}

String _comparableSymbol(String symbol) {
  final normalized = symbol
      .replaceAll(RegExp(r'[\s\u00a0\u202f]'), '')
      .replaceAll('º', '°')
      .replaceAllMapped(
        RegExp(r'([a-zA-Z])\^?([23])$'),
        (match) => '${match[1]}${match[2] == '2' ? '²' : '³'}',
      );
  if (normalized.startsWith('M')) {
    return 'M${normalized.substring(1).toLowerCase()}';
  }
  return normalized.toLowerCase();
}
