import 'package:excellium_core/excellium_core.dart';

extension QuantityDimensionUi on QuantityDimension {
  String get label => switch (this) {
    QuantityDimension.count => 'Comptage',
    QuantityDimension.length => 'Longueur',
    QuantityDimension.area => 'Surface',
    QuantityDimension.volume => 'Volume',
    QuantityDimension.mass => 'Masse',
    QuantityDimension.temperature => 'Température',
    QuantityDimension.speed => 'Vitesse',
    QuantityDimension.energy => 'Énergie',
    QuantityDimension.power => 'Puissance',
    QuantityDimension.pressure => 'Pression',
    QuantityDimension.data => 'Données',
  };

  /// Completes "une autre unité …", with the elision French requires.
  String get unitOfPhrase => switch (this) {
    QuantityDimension.count => 'de comptage',
    QuantityDimension.length => 'de longueur',
    QuantityDimension.area => 'de surface',
    QuantityDimension.volume => 'de volume',
    QuantityDimension.mass => 'de masse',
    QuantityDimension.temperature => 'de température',
    QuantityDimension.speed => 'de vitesse',
    QuantityDimension.energy => 'd\'énergie',
    QuantityDimension.power => 'de puissance',
    QuantityDimension.pressure => 'de pression',
    QuantityDimension.data => 'de données',
  };
}

extension QuantityUnitUi on QuantityUnit {
  /// For the examples of a message: the first other unit of its dimension.
  QuantityUnit get anotherOfItsDimension =>
      dimension.units.firstWhere((other) => other != this);

  /// Offered by the unit picker without unfolding its other units.
  bool get isCommon => switch (this) {
    QuantityUnit.milligram ||
    QuantityUnit.gram ||
    QuantityUnit.kilogram ||
    QuantityUnit.tonne ||
    QuantityUnit.centiliter ||
    QuantityUnit.liter ||
    QuantityUnit.cubicMeter ||
    QuantityUnit.millimeter ||
    QuantityUnit.centimeter ||
    QuantityUnit.decimeter ||
    QuantityUnit.meter ||
    QuantityUnit.kilometer ||
    QuantityUnit.squareCentimeter ||
    QuantityUnit.squareMeter ||
    QuantityUnit.hectare ||
    QuantityUnit.kilometerPerHour ||
    QuantityUnit.meterPerSecond ||
    QuantityUnit.joule ||
    QuantityUnit.kilojoule ||
    QuantityUnit.kilowattHour ||
    QuantityUnit.kilocalorie ||
    QuantityUnit.watt ||
    QuantityUnit.kilowatt ||
    QuantityUnit.metricHorsepower ||
    QuantityUnit.pascal ||
    QuantityUnit.hectopascal ||
    QuantityUnit.bar ||
    QuantityUnit.kilobyte ||
    QuantityUnit.megabyte ||
    QuantityUnit.gigabyte ||
    QuantityUnit.terabyte => true,
    // Few enough to be all shown.
    _ =>
      dimension == QuantityDimension.count ||
          dimension == QuantityDimension.temperature,
  };

  /// Singular and lowercase, as French writes unit names.
  String get fullName => switch (this) {
    QuantityUnit.piece => 'pièce',
    QuantityUnit.bag => 'sac',
    QuantityUnit.lot => 'lot',
    QuantityUnit.millimeter => 'millimètre',
    QuantityUnit.centimeter => 'centimètre',
    QuantityUnit.decimeter => 'décimètre',
    QuantityUnit.meter => 'mètre',
    QuantityUnit.decameter => 'décamètre',
    QuantityUnit.hectometer => 'hectomètre',
    QuantityUnit.kilometer => 'kilomètre',
    QuantityUnit.inch => 'pouce',
    QuantityUnit.foot => 'pied',
    QuantityUnit.yard => 'yard',
    QuantityUnit.mile => 'mile',
    QuantityUnit.squareMillimeter => 'millimètre carré',
    QuantityUnit.squareCentimeter => 'centimètre carré',
    QuantityUnit.squareDecimeter => 'décimètre carré',
    QuantityUnit.squareMeter => 'mètre carré',
    QuantityUnit.are => 'are',
    QuantityUnit.hectare => 'hectare',
    QuantityUnit.squareKilometer => 'kilomètre carré',
    QuantityUnit.squareFoot => 'pied carré',
    QuantityUnit.acre => 'acre',
    QuantityUnit.milliliter => 'millilitre',
    QuantityUnit.centiliter => 'centilitre',
    QuantityUnit.deciliter => 'décilitre',
    QuantityUnit.liter => 'litre',
    QuantityUnit.hectoliter => 'hectolitre',
    QuantityUnit.cubicCentimeter => 'centimètre cube',
    QuantityUnit.cubicDecimeter => 'décimètre cube',
    QuantityUnit.cubicMeter => 'mètre cube',
    QuantityUnit.usGallon => 'gallon américain',
    QuantityUnit.milligram => 'milligramme',
    QuantityUnit.centigram => 'centigramme',
    QuantityUnit.decigram => 'décigramme',
    QuantityUnit.gram => 'gramme',
    QuantityUnit.decagram => 'décagramme',
    QuantityUnit.hectogram => 'hectogramme',
    QuantityUnit.kilogram => 'kilogramme',
    QuantityUnit.quintal => 'quintal',
    QuantityUnit.tonne => 'tonne',
    QuantityUnit.ounce => 'once',
    QuantityUnit.pound => 'livre',
    QuantityUnit.celsius => 'degré Celsius',
    QuantityUnit.fahrenheit => 'degré Fahrenheit',
    QuantityUnit.kelvin => 'kelvin',
    QuantityUnit.meterPerSecond => 'mètre par seconde',
    QuantityUnit.kilometerPerHour => 'kilomètre par heure',
    QuantityUnit.milePerHour => 'mile par heure',
    QuantityUnit.knot => 'nœud',
    QuantityUnit.joule => 'joule',
    QuantityUnit.kilojoule => 'kilojoule',
    QuantityUnit.megajoule => 'mégajoule',
    QuantityUnit.wattHour => 'wattheure',
    QuantityUnit.kilowattHour => 'kilowattheure',
    QuantityUnit.megawattHour => 'mégawattheure',
    QuantityUnit.calorie => 'calorie',
    QuantityUnit.kilocalorie => 'kilocalorie',
    QuantityUnit.watt => 'watt',
    QuantityUnit.kilowatt => 'kilowatt',
    QuantityUnit.megawatt => 'mégawatt',
    QuantityUnit.metricHorsepower => 'cheval-vapeur',
    QuantityUnit.pascal => 'pascal',
    QuantityUnit.hectopascal => 'hectopascal',
    QuantityUnit.kilopascal => 'kilopascal',
    QuantityUnit.megapascal => 'mégapascal',
    QuantityUnit.millibar => 'millibar',
    QuantityUnit.bar => 'bar',
    QuantityUnit.atmosphere => 'atmosphère',
    QuantityUnit.poundPerSquareInch => 'livre par pouce carré',
    QuantityUnit.byte => 'octet',
    QuantityUnit.kilobyte => 'kilooctet',
    QuantityUnit.megabyte => 'mégaoctet',
    QuantityUnit.gigabyte => 'gigaoctet',
    QuantityUnit.terabyte => 'téraoctet',
    QuantityUnit.kibibyte => 'kibioctet',
    QuantityUnit.mebibyte => 'mébioctet',
    QuantityUnit.gibibyte => 'gibioctet',
    QuantityUnit.tebibyte => 'tébioctet',
  };
}
