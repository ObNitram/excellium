// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'database.dart';

// ignore_for_file: type=lint
class $SheetRecordsTable extends SheetRecords
    with TableInfo<$SheetRecordsTable, SheetRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SheetRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [id, name, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'sheets';
  @override
  VerificationContext validateIntegrity(
    Insertable<SheetRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  SheetRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return SheetRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
    );
  }

  @override
  $SheetRecordsTable createAlias(String alias) {
    return $SheetRecordsTable(attachedDatabase, alias);
  }
}

class SheetRecord extends DataClass implements Insertable<SheetRecord> {
  final String id;
  final String name;
  final int position;
  const SheetRecord({
    required this.id,
    required this.name,
    required this.position,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['name'] = Variable<String>(name);
    map['position'] = Variable<int>(position);
    return map;
  }

  SheetRecordsCompanion toCompanion(bool nullToAbsent) {
    return SheetRecordsCompanion(
      id: Value(id),
      name: Value(name),
      position: Value(position),
    );
  }

  factory SheetRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return SheetRecord(
      id: serializer.fromJson<String>(json['id']),
      name: serializer.fromJson<String>(json['name']),
      position: serializer.fromJson<int>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'name': serializer.toJson<String>(name),
      'position': serializer.toJson<int>(position),
    };
  }

  SheetRecord copyWith({String? id, String? name, int? position}) =>
      SheetRecord(
        id: id ?? this.id,
        name: name ?? this.name,
        position: position ?? this.position,
      );
  SheetRecord copyWithCompanion(SheetRecordsCompanion data) {
    return SheetRecord(
      id: data.id.present ? data.id.value : this.id,
      name: data.name.present ? data.name.value : this.name,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('SheetRecord(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, name, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is SheetRecord &&
          other.id == this.id &&
          other.name == this.name &&
          other.position == this.position);
}

class SheetRecordsCompanion extends UpdateCompanion<SheetRecord> {
  final Value<String> id;
  final Value<String> name;
  final Value<int> position;
  final Value<int> rowid;
  const SheetRecordsCompanion({
    this.id = const Value.absent(),
    this.name = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SheetRecordsCompanion.insert({
    required String id,
    required String name,
    required int position,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       name = Value(name),
       position = Value(position);
  static Insertable<SheetRecord> custom({
    Expression<String>? id,
    Expression<String>? name,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (name != null) 'name': name,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SheetRecordsCompanion copyWith({
    Value<String>? id,
    Value<String>? name,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return SheetRecordsCompanion(
      id: id ?? this.id,
      name: name ?? this.name,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SheetRecordsCompanion(')
          ..write('id: $id, ')
          ..write('name: $name, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ColumnRecordsTable extends ColumnRecords
    with TableInfo<$ColumnRecordsTable, ColumnRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ColumnRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sheetIdMeta = const VerificationMeta(
    'sheetId',
  );
  @override
  late final GeneratedColumn<String> sheetId = GeneratedColumn<String>(
    'sheet_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES sheets (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<String> type = GeneratedColumn<String>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _widthMeta = const VerificationMeta('width');
  @override
  late final GeneratedColumn<double> width = GeneratedColumn<double>(
    'width',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _referenceMeta = const VerificationMeta(
    'reference',
  );
  @override
  late final GeneratedColumn<String> reference = GeneratedColumn<String>(
    'reference',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _styleMeta = const VerificationMeta('style');
  @override
  late final GeneratedColumn<String> style = GeneratedColumn<String>(
    'style',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _optionsMeta = const VerificationMeta(
    'options',
  );
  @override
  late final GeneratedColumn<String> options = GeneratedColumn<String>(
    'options',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pillColorsMeta = const VerificationMeta(
    'pillColors',
  );
  @override
  late final GeneratedColumn<String> pillColors = GeneratedColumn<String>(
    'pill_colors',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _formulaMeta = const VerificationMeta(
    'formula',
  );
  @override
  late final GeneratedColumn<String> formula = GeneratedColumn<String>(
    'formula',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _groupCalcMeta = const VerificationMeta(
    'groupCalc',
  );
  @override
  late final GeneratedColumn<String> groupCalc = GeneratedColumn<String>(
    'group_calc',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _calcCellsMeta = const VerificationMeta(
    'calcCells',
  );
  @override
  late final GeneratedColumn<String> calcCells = GeneratedColumn<String>(
    'calc_cells',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _quantityUnitMeta = const VerificationMeta(
    'quantityUnit',
  );
  @override
  late final GeneratedColumn<String> quantityUnit = GeneratedColumn<String>(
    'quantity_unit',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _constraintsMeta = const VerificationMeta(
    'constraints',
  );
  @override
  late final GeneratedColumn<String> constraints = GeneratedColumn<String>(
    'constraints',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sheetId,
    name,
    type,
    position,
    width,
    reference,
    style,
    options,
    pillColors,
    formula,
    groupCalc,
    calcCells,
    quantityUnit,
    constraints,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'columns';
  @override
  VerificationContext validateIntegrity(
    Insertable<ColumnRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('sheet_id')) {
      context.handle(
        _sheetIdMeta,
        sheetId.isAcceptableOrUnknown(data['sheet_id']!, _sheetIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sheetIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('width')) {
      context.handle(
        _widthMeta,
        width.isAcceptableOrUnknown(data['width']!, _widthMeta),
      );
    } else if (isInserting) {
      context.missing(_widthMeta);
    }
    if (data.containsKey('reference')) {
      context.handle(
        _referenceMeta,
        reference.isAcceptableOrUnknown(data['reference']!, _referenceMeta),
      );
    }
    if (data.containsKey('style')) {
      context.handle(
        _styleMeta,
        style.isAcceptableOrUnknown(data['style']!, _styleMeta),
      );
    }
    if (data.containsKey('options')) {
      context.handle(
        _optionsMeta,
        options.isAcceptableOrUnknown(data['options']!, _optionsMeta),
      );
    }
    if (data.containsKey('pill_colors')) {
      context.handle(
        _pillColorsMeta,
        pillColors.isAcceptableOrUnknown(data['pill_colors']!, _pillColorsMeta),
      );
    }
    if (data.containsKey('formula')) {
      context.handle(
        _formulaMeta,
        formula.isAcceptableOrUnknown(data['formula']!, _formulaMeta),
      );
    }
    if (data.containsKey('group_calc')) {
      context.handle(
        _groupCalcMeta,
        groupCalc.isAcceptableOrUnknown(data['group_calc']!, _groupCalcMeta),
      );
    }
    if (data.containsKey('calc_cells')) {
      context.handle(
        _calcCellsMeta,
        calcCells.isAcceptableOrUnknown(data['calc_cells']!, _calcCellsMeta),
      );
    }
    if (data.containsKey('quantity_unit')) {
      context.handle(
        _quantityUnitMeta,
        quantityUnit.isAcceptableOrUnknown(
          data['quantity_unit']!,
          _quantityUnitMeta,
        ),
      );
    }
    if (data.containsKey('constraints')) {
      context.handle(
        _constraintsMeta,
        constraints.isAcceptableOrUnknown(
          data['constraints']!,
          _constraintsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ColumnRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ColumnRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sheetId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sheet_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}type'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      width: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}width'],
      )!,
      reference: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reference'],
      ),
      style: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}style'],
      ),
      options: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}options'],
      ),
      pillColors: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}pill_colors'],
      ),
      formula: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}formula'],
      ),
      groupCalc: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}group_calc'],
      ),
      calcCells: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}calc_cells'],
      ),
      quantityUnit: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}quantity_unit'],
      ),
      constraints: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}constraints'],
      ),
    );
  }

  @override
  $ColumnRecordsTable createAlias(String alias) {
    return $ColumnRecordsTable(attachedDatabase, alias);
  }
}

class ColumnRecord extends DataClass implements Insertable<ColumnRecord> {
  final String id;
  final String sheetId;
  final String name;
  final String type;
  final int position;
  final double width;

  /// In JSON; `null` unless it is a Reference column.
  final String? reference;

  /// In JSON; `null` without a style.
  final String? style;

  /// Defined categories (identifier and name of each), in JSON; `null` without
  /// any.
  final String? options;

  /// In JSON (category identifier or row id → 32-bit ARGB); `null` without
  /// any.
  final String? pillColors;

  /// `null` without a formula, or if it is not a Formula column.
  final String? formula;

  /// Content of the column's cell on group rows.
  final String? groupCalc;

  /// In JSON (line number → content).
  final String? calcCells;

  /// Name of the unit (`kilometer`); `null` until a unit is chosen. A column
  /// that is no longer a Quantity column keeps it.
  final String? quantityUnit;

  /// In JSON; `null` without any constraint.
  final String? constraints;
  const ColumnRecord({
    required this.id,
    required this.sheetId,
    required this.name,
    required this.type,
    required this.position,
    required this.width,
    this.reference,
    this.style,
    this.options,
    this.pillColors,
    this.formula,
    this.groupCalc,
    this.calcCells,
    this.quantityUnit,
    this.constraints,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['sheet_id'] = Variable<String>(sheetId);
    map['name'] = Variable<String>(name);
    map['type'] = Variable<String>(type);
    map['position'] = Variable<int>(position);
    map['width'] = Variable<double>(width);
    if (!nullToAbsent || reference != null) {
      map['reference'] = Variable<String>(reference);
    }
    if (!nullToAbsent || style != null) {
      map['style'] = Variable<String>(style);
    }
    if (!nullToAbsent || options != null) {
      map['options'] = Variable<String>(options);
    }
    if (!nullToAbsent || pillColors != null) {
      map['pill_colors'] = Variable<String>(pillColors);
    }
    if (!nullToAbsent || formula != null) {
      map['formula'] = Variable<String>(formula);
    }
    if (!nullToAbsent || groupCalc != null) {
      map['group_calc'] = Variable<String>(groupCalc);
    }
    if (!nullToAbsent || calcCells != null) {
      map['calc_cells'] = Variable<String>(calcCells);
    }
    if (!nullToAbsent || quantityUnit != null) {
      map['quantity_unit'] = Variable<String>(quantityUnit);
    }
    if (!nullToAbsent || constraints != null) {
      map['constraints'] = Variable<String>(constraints);
    }
    return map;
  }

  ColumnRecordsCompanion toCompanion(bool nullToAbsent) {
    return ColumnRecordsCompanion(
      id: Value(id),
      sheetId: Value(sheetId),
      name: Value(name),
      type: Value(type),
      position: Value(position),
      width: Value(width),
      reference: reference == null && nullToAbsent
          ? const Value.absent()
          : Value(reference),
      style: style == null && nullToAbsent
          ? const Value.absent()
          : Value(style),
      options: options == null && nullToAbsent
          ? const Value.absent()
          : Value(options),
      pillColors: pillColors == null && nullToAbsent
          ? const Value.absent()
          : Value(pillColors),
      formula: formula == null && nullToAbsent
          ? const Value.absent()
          : Value(formula),
      groupCalc: groupCalc == null && nullToAbsent
          ? const Value.absent()
          : Value(groupCalc),
      calcCells: calcCells == null && nullToAbsent
          ? const Value.absent()
          : Value(calcCells),
      quantityUnit: quantityUnit == null && nullToAbsent
          ? const Value.absent()
          : Value(quantityUnit),
      constraints: constraints == null && nullToAbsent
          ? const Value.absent()
          : Value(constraints),
    );
  }

  factory ColumnRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ColumnRecord(
      id: serializer.fromJson<String>(json['id']),
      sheetId: serializer.fromJson<String>(json['sheetId']),
      name: serializer.fromJson<String>(json['name']),
      type: serializer.fromJson<String>(json['type']),
      position: serializer.fromJson<int>(json['position']),
      width: serializer.fromJson<double>(json['width']),
      reference: serializer.fromJson<String?>(json['reference']),
      style: serializer.fromJson<String?>(json['style']),
      options: serializer.fromJson<String?>(json['options']),
      pillColors: serializer.fromJson<String?>(json['pillColors']),
      formula: serializer.fromJson<String?>(json['formula']),
      groupCalc: serializer.fromJson<String?>(json['groupCalc']),
      calcCells: serializer.fromJson<String?>(json['calcCells']),
      quantityUnit: serializer.fromJson<String?>(json['quantityUnit']),
      constraints: serializer.fromJson<String?>(json['constraints']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sheetId': serializer.toJson<String>(sheetId),
      'name': serializer.toJson<String>(name),
      'type': serializer.toJson<String>(type),
      'position': serializer.toJson<int>(position),
      'width': serializer.toJson<double>(width),
      'reference': serializer.toJson<String?>(reference),
      'style': serializer.toJson<String?>(style),
      'options': serializer.toJson<String?>(options),
      'pillColors': serializer.toJson<String?>(pillColors),
      'formula': serializer.toJson<String?>(formula),
      'groupCalc': serializer.toJson<String?>(groupCalc),
      'calcCells': serializer.toJson<String?>(calcCells),
      'quantityUnit': serializer.toJson<String?>(quantityUnit),
      'constraints': serializer.toJson<String?>(constraints),
    };
  }

  ColumnRecord copyWith({
    String? id,
    String? sheetId,
    String? name,
    String? type,
    int? position,
    double? width,
    Value<String?> reference = const Value.absent(),
    Value<String?> style = const Value.absent(),
    Value<String?> options = const Value.absent(),
    Value<String?> pillColors = const Value.absent(),
    Value<String?> formula = const Value.absent(),
    Value<String?> groupCalc = const Value.absent(),
    Value<String?> calcCells = const Value.absent(),
    Value<String?> quantityUnit = const Value.absent(),
    Value<String?> constraints = const Value.absent(),
  }) => ColumnRecord(
    id: id ?? this.id,
    sheetId: sheetId ?? this.sheetId,
    name: name ?? this.name,
    type: type ?? this.type,
    position: position ?? this.position,
    width: width ?? this.width,
    reference: reference.present ? reference.value : this.reference,
    style: style.present ? style.value : this.style,
    options: options.present ? options.value : this.options,
    pillColors: pillColors.present ? pillColors.value : this.pillColors,
    formula: formula.present ? formula.value : this.formula,
    groupCalc: groupCalc.present ? groupCalc.value : this.groupCalc,
    calcCells: calcCells.present ? calcCells.value : this.calcCells,
    quantityUnit: quantityUnit.present ? quantityUnit.value : this.quantityUnit,
    constraints: constraints.present ? constraints.value : this.constraints,
  );
  ColumnRecord copyWithCompanion(ColumnRecordsCompanion data) {
    return ColumnRecord(
      id: data.id.present ? data.id.value : this.id,
      sheetId: data.sheetId.present ? data.sheetId.value : this.sheetId,
      name: data.name.present ? data.name.value : this.name,
      type: data.type.present ? data.type.value : this.type,
      position: data.position.present ? data.position.value : this.position,
      width: data.width.present ? data.width.value : this.width,
      reference: data.reference.present ? data.reference.value : this.reference,
      style: data.style.present ? data.style.value : this.style,
      options: data.options.present ? data.options.value : this.options,
      pillColors: data.pillColors.present
          ? data.pillColors.value
          : this.pillColors,
      formula: data.formula.present ? data.formula.value : this.formula,
      groupCalc: data.groupCalc.present ? data.groupCalc.value : this.groupCalc,
      calcCells: data.calcCells.present ? data.calcCells.value : this.calcCells,
      quantityUnit: data.quantityUnit.present
          ? data.quantityUnit.value
          : this.quantityUnit,
      constraints: data.constraints.present
          ? data.constraints.value
          : this.constraints,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ColumnRecord(')
          ..write('id: $id, ')
          ..write('sheetId: $sheetId, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('position: $position, ')
          ..write('width: $width, ')
          ..write('reference: $reference, ')
          ..write('style: $style, ')
          ..write('options: $options, ')
          ..write('pillColors: $pillColors, ')
          ..write('formula: $formula, ')
          ..write('groupCalc: $groupCalc, ')
          ..write('calcCells: $calcCells, ')
          ..write('quantityUnit: $quantityUnit, ')
          ..write('constraints: $constraints')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    sheetId,
    name,
    type,
    position,
    width,
    reference,
    style,
    options,
    pillColors,
    formula,
    groupCalc,
    calcCells,
    quantityUnit,
    constraints,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ColumnRecord &&
          other.id == this.id &&
          other.sheetId == this.sheetId &&
          other.name == this.name &&
          other.type == this.type &&
          other.position == this.position &&
          other.width == this.width &&
          other.reference == this.reference &&
          other.style == this.style &&
          other.options == this.options &&
          other.pillColors == this.pillColors &&
          other.formula == this.formula &&
          other.groupCalc == this.groupCalc &&
          other.calcCells == this.calcCells &&
          other.quantityUnit == this.quantityUnit &&
          other.constraints == this.constraints);
}

class ColumnRecordsCompanion extends UpdateCompanion<ColumnRecord> {
  final Value<String> id;
  final Value<String> sheetId;
  final Value<String> name;
  final Value<String> type;
  final Value<int> position;
  final Value<double> width;
  final Value<String?> reference;
  final Value<String?> style;
  final Value<String?> options;
  final Value<String?> pillColors;
  final Value<String?> formula;
  final Value<String?> groupCalc;
  final Value<String?> calcCells;
  final Value<String?> quantityUnit;
  final Value<String?> constraints;
  final Value<int> rowid;
  const ColumnRecordsCompanion({
    this.id = const Value.absent(),
    this.sheetId = const Value.absent(),
    this.name = const Value.absent(),
    this.type = const Value.absent(),
    this.position = const Value.absent(),
    this.width = const Value.absent(),
    this.reference = const Value.absent(),
    this.style = const Value.absent(),
    this.options = const Value.absent(),
    this.pillColors = const Value.absent(),
    this.formula = const Value.absent(),
    this.groupCalc = const Value.absent(),
    this.calcCells = const Value.absent(),
    this.quantityUnit = const Value.absent(),
    this.constraints = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ColumnRecordsCompanion.insert({
    required String id,
    required String sheetId,
    required String name,
    required String type,
    required int position,
    required double width,
    this.reference = const Value.absent(),
    this.style = const Value.absent(),
    this.options = const Value.absent(),
    this.pillColors = const Value.absent(),
    this.formula = const Value.absent(),
    this.groupCalc = const Value.absent(),
    this.calcCells = const Value.absent(),
    this.quantityUnit = const Value.absent(),
    this.constraints = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sheetId = Value(sheetId),
       name = Value(name),
       type = Value(type),
       position = Value(position),
       width = Value(width);
  static Insertable<ColumnRecord> custom({
    Expression<String>? id,
    Expression<String>? sheetId,
    Expression<String>? name,
    Expression<String>? type,
    Expression<int>? position,
    Expression<double>? width,
    Expression<String>? reference,
    Expression<String>? style,
    Expression<String>? options,
    Expression<String>? pillColors,
    Expression<String>? formula,
    Expression<String>? groupCalc,
    Expression<String>? calcCells,
    Expression<String>? quantityUnit,
    Expression<String>? constraints,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sheetId != null) 'sheet_id': sheetId,
      if (name != null) 'name': name,
      if (type != null) 'type': type,
      if (position != null) 'position': position,
      if (width != null) 'width': width,
      if (reference != null) 'reference': reference,
      if (style != null) 'style': style,
      if (options != null) 'options': options,
      if (pillColors != null) 'pill_colors': pillColors,
      if (formula != null) 'formula': formula,
      if (groupCalc != null) 'group_calc': groupCalc,
      if (calcCells != null) 'calc_cells': calcCells,
      if (quantityUnit != null) 'quantity_unit': quantityUnit,
      if (constraints != null) 'constraints': constraints,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ColumnRecordsCompanion copyWith({
    Value<String>? id,
    Value<String>? sheetId,
    Value<String>? name,
    Value<String>? type,
    Value<int>? position,
    Value<double>? width,
    Value<String?>? reference,
    Value<String?>? style,
    Value<String?>? options,
    Value<String?>? pillColors,
    Value<String?>? formula,
    Value<String?>? groupCalc,
    Value<String?>? calcCells,
    Value<String?>? quantityUnit,
    Value<String?>? constraints,
    Value<int>? rowid,
  }) {
    return ColumnRecordsCompanion(
      id: id ?? this.id,
      sheetId: sheetId ?? this.sheetId,
      name: name ?? this.name,
      type: type ?? this.type,
      position: position ?? this.position,
      width: width ?? this.width,
      reference: reference ?? this.reference,
      style: style ?? this.style,
      options: options ?? this.options,
      pillColors: pillColors ?? this.pillColors,
      formula: formula ?? this.formula,
      groupCalc: groupCalc ?? this.groupCalc,
      calcCells: calcCells ?? this.calcCells,
      quantityUnit: quantityUnit ?? this.quantityUnit,
      constraints: constraints ?? this.constraints,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sheetId.present) {
      map['sheet_id'] = Variable<String>(sheetId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (type.present) {
      map['type'] = Variable<String>(type.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (width.present) {
      map['width'] = Variable<double>(width.value);
    }
    if (reference.present) {
      map['reference'] = Variable<String>(reference.value);
    }
    if (style.present) {
      map['style'] = Variable<String>(style.value);
    }
    if (options.present) {
      map['options'] = Variable<String>(options.value);
    }
    if (pillColors.present) {
      map['pill_colors'] = Variable<String>(pillColors.value);
    }
    if (formula.present) {
      map['formula'] = Variable<String>(formula.value);
    }
    if (groupCalc.present) {
      map['group_calc'] = Variable<String>(groupCalc.value);
    }
    if (calcCells.present) {
      map['calc_cells'] = Variable<String>(calcCells.value);
    }
    if (quantityUnit.present) {
      map['quantity_unit'] = Variable<String>(quantityUnit.value);
    }
    if (constraints.present) {
      map['constraints'] = Variable<String>(constraints.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ColumnRecordsCompanion(')
          ..write('id: $id, ')
          ..write('sheetId: $sheetId, ')
          ..write('name: $name, ')
          ..write('type: $type, ')
          ..write('position: $position, ')
          ..write('width: $width, ')
          ..write('reference: $reference, ')
          ..write('style: $style, ')
          ..write('options: $options, ')
          ..write('pillColors: $pillColors, ')
          ..write('formula: $formula, ')
          ..write('groupCalc: $groupCalc, ')
          ..write('calcCells: $calcCells, ')
          ..write('quantityUnit: $quantityUnit, ')
          ..write('constraints: $constraints, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ViewRecordsTable extends ViewRecords
    with TableInfo<$ViewRecordsTable, ViewRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ViewRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sheetIdMeta = const VerificationMeta(
    'sheetId',
  );
  @override
  late final GeneratedColumn<String> sheetId = GeneratedColumn<String>(
    'sheet_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES sheets (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _specMeta = const VerificationMeta('spec');
  @override
  late final GeneratedColumn<String> spec = GeneratedColumn<String>(
    'spec',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _isDefaultMeta = const VerificationMeta(
    'isDefault',
  );
  @override
  late final GeneratedColumn<bool> isDefault = GeneratedColumn<bool>(
    'is_default',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("is_default" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    sheetId,
    name,
    position,
    spec,
    isDefault,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'views';
  @override
  VerificationContext validateIntegrity(
    Insertable<ViewRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('sheet_id')) {
      context.handle(
        _sheetIdMeta,
        sheetId.isAcceptableOrUnknown(data['sheet_id']!, _sheetIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sheetIdMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    } else if (isInserting) {
      context.missing(_nameMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    if (data.containsKey('spec')) {
      context.handle(
        _specMeta,
        spec.isAcceptableOrUnknown(data['spec']!, _specMeta),
      );
    } else if (isInserting) {
      context.missing(_specMeta);
    }
    if (data.containsKey('is_default')) {
      context.handle(
        _isDefaultMeta,
        isDefault.isAcceptableOrUnknown(data['is_default']!, _isDefaultMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ViewRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ViewRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      sheetId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sheet_id'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
      spec: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}spec'],
      )!,
      isDefault: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}is_default'],
      )!,
    );
  }

  @override
  $ViewRecordsTable createAlias(String alias) {
    return $ViewRecordsTable(attachedDatabase, alias);
  }
}

class ViewRecord extends DataClass implements Insertable<ViewRecord> {
  final String id;
  final String sheetId;
  final String name;
  final int position;

  /// In JSON.
  final String spec;

  /// At most one view of a sheet is its default view.
  final bool isDefault;
  const ViewRecord({
    required this.id,
    required this.sheetId,
    required this.name,
    required this.position,
    required this.spec,
    required this.isDefault,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['sheet_id'] = Variable<String>(sheetId);
    map['name'] = Variable<String>(name);
    map['position'] = Variable<int>(position);
    map['spec'] = Variable<String>(spec);
    map['is_default'] = Variable<bool>(isDefault);
    return map;
  }

  ViewRecordsCompanion toCompanion(bool nullToAbsent) {
    return ViewRecordsCompanion(
      id: Value(id),
      sheetId: Value(sheetId),
      name: Value(name),
      position: Value(position),
      spec: Value(spec),
      isDefault: Value(isDefault),
    );
  }

  factory ViewRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ViewRecord(
      id: serializer.fromJson<String>(json['id']),
      sheetId: serializer.fromJson<String>(json['sheetId']),
      name: serializer.fromJson<String>(json['name']),
      position: serializer.fromJson<int>(json['position']),
      spec: serializer.fromJson<String>(json['spec']),
      isDefault: serializer.fromJson<bool>(json['isDefault']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'sheetId': serializer.toJson<String>(sheetId),
      'name': serializer.toJson<String>(name),
      'position': serializer.toJson<int>(position),
      'spec': serializer.toJson<String>(spec),
      'isDefault': serializer.toJson<bool>(isDefault),
    };
  }

  ViewRecord copyWith({
    String? id,
    String? sheetId,
    String? name,
    int? position,
    String? spec,
    bool? isDefault,
  }) => ViewRecord(
    id: id ?? this.id,
    sheetId: sheetId ?? this.sheetId,
    name: name ?? this.name,
    position: position ?? this.position,
    spec: spec ?? this.spec,
    isDefault: isDefault ?? this.isDefault,
  );
  ViewRecord copyWithCompanion(ViewRecordsCompanion data) {
    return ViewRecord(
      id: data.id.present ? data.id.value : this.id,
      sheetId: data.sheetId.present ? data.sheetId.value : this.sheetId,
      name: data.name.present ? data.name.value : this.name,
      position: data.position.present ? data.position.value : this.position,
      spec: data.spec.present ? data.spec.value : this.spec,
      isDefault: data.isDefault.present ? data.isDefault.value : this.isDefault,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ViewRecord(')
          ..write('id: $id, ')
          ..write('sheetId: $sheetId, ')
          ..write('name: $name, ')
          ..write('position: $position, ')
          ..write('spec: $spec, ')
          ..write('isDefault: $isDefault')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, sheetId, name, position, spec, isDefault);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ViewRecord &&
          other.id == this.id &&
          other.sheetId == this.sheetId &&
          other.name == this.name &&
          other.position == this.position &&
          other.spec == this.spec &&
          other.isDefault == this.isDefault);
}

class ViewRecordsCompanion extends UpdateCompanion<ViewRecord> {
  final Value<String> id;
  final Value<String> sheetId;
  final Value<String> name;
  final Value<int> position;
  final Value<String> spec;
  final Value<bool> isDefault;
  final Value<int> rowid;
  const ViewRecordsCompanion({
    this.id = const Value.absent(),
    this.sheetId = const Value.absent(),
    this.name = const Value.absent(),
    this.position = const Value.absent(),
    this.spec = const Value.absent(),
    this.isDefault = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ViewRecordsCompanion.insert({
    required String id,
    required String sheetId,
    required String name,
    required int position,
    required String spec,
    this.isDefault = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       sheetId = Value(sheetId),
       name = Value(name),
       position = Value(position),
       spec = Value(spec);
  static Insertable<ViewRecord> custom({
    Expression<String>? id,
    Expression<String>? sheetId,
    Expression<String>? name,
    Expression<int>? position,
    Expression<String>? spec,
    Expression<bool>? isDefault,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (sheetId != null) 'sheet_id': sheetId,
      if (name != null) 'name': name,
      if (position != null) 'position': position,
      if (spec != null) 'spec': spec,
      if (isDefault != null) 'is_default': isDefault,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ViewRecordsCompanion copyWith({
    Value<String>? id,
    Value<String>? sheetId,
    Value<String>? name,
    Value<int>? position,
    Value<String>? spec,
    Value<bool>? isDefault,
    Value<int>? rowid,
  }) {
    return ViewRecordsCompanion(
      id: id ?? this.id,
      sheetId: sheetId ?? this.sheetId,
      name: name ?? this.name,
      position: position ?? this.position,
      spec: spec ?? this.spec,
      isDefault: isDefault ?? this.isDefault,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (sheetId.present) {
      map['sheet_id'] = Variable<String>(sheetId.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (spec.present) {
      map['spec'] = Variable<String>(spec.value);
    }
    if (isDefault.present) {
      map['is_default'] = Variable<bool>(isDefault.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ViewRecordsCompanion(')
          ..write('id: $id, ')
          ..write('sheetId: $sheetId, ')
          ..write('name: $name, ')
          ..write('position: $position, ')
          ..write('spec: $spec, ')
          ..write('isDefault: $isDefault, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AssistantConversationRecordsTable extends AssistantConversationRecords
    with
        TableInfo<
          $AssistantConversationRecordsTable,
          AssistantConversationRecord
        > {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AssistantConversationRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastMessageAtMeta = const VerificationMeta(
    'lastMessageAt',
  );
  @override
  late final GeneratedColumn<int> lastMessageAt = GeneratedColumn<int>(
    'last_message_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelIdMeta = const VerificationMeta(
    'modelId',
  );
  @override
  late final GeneratedColumn<String> modelId = GeneratedColumn<String>(
    'model_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _transcriptMeta = const VerificationMeta(
    'transcript',
  );
  @override
  late final GeneratedColumn<String> transcript = GeneratedColumn<String>(
    'transcript',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelMemoryMeta = const VerificationMeta(
    'modelMemory',
  );
  @override
  late final GeneratedColumn<String> modelMemory = GeneratedColumn<String>(
    'model_memory',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    title,
    lastMessageAt,
    modelId,
    transcript,
    modelMemory,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'assistant_conversations';
  @override
  VerificationContext validateIntegrity(
    Insertable<AssistantConversationRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('last_message_at')) {
      context.handle(
        _lastMessageAtMeta,
        lastMessageAt.isAcceptableOrUnknown(
          data['last_message_at']!,
          _lastMessageAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastMessageAtMeta);
    }
    if (data.containsKey('model_id')) {
      context.handle(
        _modelIdMeta,
        modelId.isAcceptableOrUnknown(data['model_id']!, _modelIdMeta),
      );
    } else if (isInserting) {
      context.missing(_modelIdMeta);
    }
    if (data.containsKey('transcript')) {
      context.handle(
        _transcriptMeta,
        transcript.isAcceptableOrUnknown(data['transcript']!, _transcriptMeta),
      );
    } else if (isInserting) {
      context.missing(_transcriptMeta);
    }
    if (data.containsKey('model_memory')) {
      context.handle(
        _modelMemoryMeta,
        modelMemory.isAcceptableOrUnknown(
          data['model_memory']!,
          _modelMemoryMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_modelMemoryMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AssistantConversationRecord map(
    Map<String, dynamic> data, {
    String? tablePrefix,
  }) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AssistantConversationRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      lastMessageAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_message_at'],
      )!,
      modelId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_id'],
      )!,
      transcript: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}transcript'],
      )!,
      modelMemory: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_memory'],
      )!,
    );
  }

  @override
  $AssistantConversationRecordsTable createAlias(String alias) {
    return $AssistantConversationRecordsTable(attachedDatabase, alias);
  }
}

class AssistantConversationRecord extends DataClass
    implements Insertable<AssistantConversationRecord> {
  final String id;
  final String title;

  /// In milliseconds since the Unix epoch.
  final int lastMessageAt;
  final String modelId;

  /// Written and read back by the interface.
  final String transcript;

  /// Written and read back by the engine of the assistant.
  final String modelMemory;
  const AssistantConversationRecord({
    required this.id,
    required this.title,
    required this.lastMessageAt,
    required this.modelId,
    required this.transcript,
    required this.modelMemory,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['title'] = Variable<String>(title);
    map['last_message_at'] = Variable<int>(lastMessageAt);
    map['model_id'] = Variable<String>(modelId);
    map['transcript'] = Variable<String>(transcript);
    map['model_memory'] = Variable<String>(modelMemory);
    return map;
  }

  AssistantConversationRecordsCompanion toCompanion(bool nullToAbsent) {
    return AssistantConversationRecordsCompanion(
      id: Value(id),
      title: Value(title),
      lastMessageAt: Value(lastMessageAt),
      modelId: Value(modelId),
      transcript: Value(transcript),
      modelMemory: Value(modelMemory),
    );
  }

  factory AssistantConversationRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AssistantConversationRecord(
      id: serializer.fromJson<String>(json['id']),
      title: serializer.fromJson<String>(json['title']),
      lastMessageAt: serializer.fromJson<int>(json['lastMessageAt']),
      modelId: serializer.fromJson<String>(json['modelId']),
      transcript: serializer.fromJson<String>(json['transcript']),
      modelMemory: serializer.fromJson<String>(json['modelMemory']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'title': serializer.toJson<String>(title),
      'lastMessageAt': serializer.toJson<int>(lastMessageAt),
      'modelId': serializer.toJson<String>(modelId),
      'transcript': serializer.toJson<String>(transcript),
      'modelMemory': serializer.toJson<String>(modelMemory),
    };
  }

  AssistantConversationRecord copyWith({
    String? id,
    String? title,
    int? lastMessageAt,
    String? modelId,
    String? transcript,
    String? modelMemory,
  }) => AssistantConversationRecord(
    id: id ?? this.id,
    title: title ?? this.title,
    lastMessageAt: lastMessageAt ?? this.lastMessageAt,
    modelId: modelId ?? this.modelId,
    transcript: transcript ?? this.transcript,
    modelMemory: modelMemory ?? this.modelMemory,
  );
  AssistantConversationRecord copyWithCompanion(
    AssistantConversationRecordsCompanion data,
  ) {
    return AssistantConversationRecord(
      id: data.id.present ? data.id.value : this.id,
      title: data.title.present ? data.title.value : this.title,
      lastMessageAt: data.lastMessageAt.present
          ? data.lastMessageAt.value
          : this.lastMessageAt,
      modelId: data.modelId.present ? data.modelId.value : this.modelId,
      transcript: data.transcript.present
          ? data.transcript.value
          : this.transcript,
      modelMemory: data.modelMemory.present
          ? data.modelMemory.value
          : this.modelMemory,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AssistantConversationRecord(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('lastMessageAt: $lastMessageAt, ')
          ..write('modelId: $modelId, ')
          ..write('transcript: $transcript, ')
          ..write('modelMemory: $modelMemory')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, title, lastMessageAt, modelId, transcript, modelMemory);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AssistantConversationRecord &&
          other.id == this.id &&
          other.title == this.title &&
          other.lastMessageAt == this.lastMessageAt &&
          other.modelId == this.modelId &&
          other.transcript == this.transcript &&
          other.modelMemory == this.modelMemory);
}

class AssistantConversationRecordsCompanion
    extends UpdateCompanion<AssistantConversationRecord> {
  final Value<String> id;
  final Value<String> title;
  final Value<int> lastMessageAt;
  final Value<String> modelId;
  final Value<String> transcript;
  final Value<String> modelMemory;
  final Value<int> rowid;
  const AssistantConversationRecordsCompanion({
    this.id = const Value.absent(),
    this.title = const Value.absent(),
    this.lastMessageAt = const Value.absent(),
    this.modelId = const Value.absent(),
    this.transcript = const Value.absent(),
    this.modelMemory = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AssistantConversationRecordsCompanion.insert({
    required String id,
    required String title,
    required int lastMessageAt,
    required String modelId,
    required String transcript,
    required String modelMemory,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       title = Value(title),
       lastMessageAt = Value(lastMessageAt),
       modelId = Value(modelId),
       transcript = Value(transcript),
       modelMemory = Value(modelMemory);
  static Insertable<AssistantConversationRecord> custom({
    Expression<String>? id,
    Expression<String>? title,
    Expression<int>? lastMessageAt,
    Expression<String>? modelId,
    Expression<String>? transcript,
    Expression<String>? modelMemory,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (title != null) 'title': title,
      if (lastMessageAt != null) 'last_message_at': lastMessageAt,
      if (modelId != null) 'model_id': modelId,
      if (transcript != null) 'transcript': transcript,
      if (modelMemory != null) 'model_memory': modelMemory,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AssistantConversationRecordsCompanion copyWith({
    Value<String>? id,
    Value<String>? title,
    Value<int>? lastMessageAt,
    Value<String>? modelId,
    Value<String>? transcript,
    Value<String>? modelMemory,
    Value<int>? rowid,
  }) {
    return AssistantConversationRecordsCompanion(
      id: id ?? this.id,
      title: title ?? this.title,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      modelId: modelId ?? this.modelId,
      transcript: transcript ?? this.transcript,
      modelMemory: modelMemory ?? this.modelMemory,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (lastMessageAt.present) {
      map['last_message_at'] = Variable<int>(lastMessageAt.value);
    }
    if (modelId.present) {
      map['model_id'] = Variable<String>(modelId.value);
    }
    if (transcript.present) {
      map['transcript'] = Variable<String>(transcript.value);
    }
    if (modelMemory.present) {
      map['model_memory'] = Variable<String>(modelMemory.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AssistantConversationRecordsCompanion(')
          ..write('id: $id, ')
          ..write('title: $title, ')
          ..write('lastMessageAt: $lastMessageAt, ')
          ..write('modelId: $modelId, ')
          ..write('transcript: $transcript, ')
          ..write('modelMemory: $modelMemory, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AssistantChoiceRecordsTable extends AssistantChoiceRecords
    with TableInfo<$AssistantChoiceRecordsTable, AssistantChoiceRecord> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AssistantChoiceRecordsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _modelIdMeta = const VerificationMeta(
    'modelId',
  );
  @override
  late final GeneratedColumn<String> modelId = GeneratedColumn<String>(
    'model_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _effortMeta = const VerificationMeta('effort');
  @override
  late final GeneratedColumn<String> effort = GeneratedColumn<String>(
    'effort',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, modelId, effort];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'assistant_choice';
  @override
  VerificationContext validateIntegrity(
    Insertable<AssistantChoiceRecord> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('model_id')) {
      context.handle(
        _modelIdMeta,
        modelId.isAcceptableOrUnknown(data['model_id']!, _modelIdMeta),
      );
    } else if (isInserting) {
      context.missing(_modelIdMeta);
    }
    if (data.containsKey('effort')) {
      context.handle(
        _effortMeta,
        effort.isAcceptableOrUnknown(data['effort']!, _effortMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AssistantChoiceRecord map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AssistantChoiceRecord(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      modelId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model_id'],
      )!,
      effort: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}effort'],
      ),
    );
  }

  @override
  $AssistantChoiceRecordsTable createAlias(String alias) {
    return $AssistantChoiceRecordsTable(attachedDatabase, alias);
  }
}

class AssistantChoiceRecord extends DataClass
    implements Insertable<AssistantChoiceRecord> {
  /// Always 0: there is one choice.
  final int id;
  final String modelId;

  /// Written and read back by the interface.
  final String? effort;
  const AssistantChoiceRecord({
    required this.id,
    required this.modelId,
    this.effort,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['model_id'] = Variable<String>(modelId);
    if (!nullToAbsent || effort != null) {
      map['effort'] = Variable<String>(effort);
    }
    return map;
  }

  AssistantChoiceRecordsCompanion toCompanion(bool nullToAbsent) {
    return AssistantChoiceRecordsCompanion(
      id: Value(id),
      modelId: Value(modelId),
      effort: effort == null && nullToAbsent
          ? const Value.absent()
          : Value(effort),
    );
  }

  factory AssistantChoiceRecord.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AssistantChoiceRecord(
      id: serializer.fromJson<int>(json['id']),
      modelId: serializer.fromJson<String>(json['modelId']),
      effort: serializer.fromJson<String?>(json['effort']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'modelId': serializer.toJson<String>(modelId),
      'effort': serializer.toJson<String?>(effort),
    };
  }

  AssistantChoiceRecord copyWith({
    int? id,
    String? modelId,
    Value<String?> effort = const Value.absent(),
  }) => AssistantChoiceRecord(
    id: id ?? this.id,
    modelId: modelId ?? this.modelId,
    effort: effort.present ? effort.value : this.effort,
  );
  AssistantChoiceRecord copyWithCompanion(
    AssistantChoiceRecordsCompanion data,
  ) {
    return AssistantChoiceRecord(
      id: data.id.present ? data.id.value : this.id,
      modelId: data.modelId.present ? data.modelId.value : this.modelId,
      effort: data.effort.present ? data.effort.value : this.effort,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AssistantChoiceRecord(')
          ..write('id: $id, ')
          ..write('modelId: $modelId, ')
          ..write('effort: $effort')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, modelId, effort);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AssistantChoiceRecord &&
          other.id == this.id &&
          other.modelId == this.modelId &&
          other.effort == this.effort);
}

class AssistantChoiceRecordsCompanion
    extends UpdateCompanion<AssistantChoiceRecord> {
  final Value<int> id;
  final Value<String> modelId;
  final Value<String?> effort;
  const AssistantChoiceRecordsCompanion({
    this.id = const Value.absent(),
    this.modelId = const Value.absent(),
    this.effort = const Value.absent(),
  });
  AssistantChoiceRecordsCompanion.insert({
    this.id = const Value.absent(),
    required String modelId,
    this.effort = const Value.absent(),
  }) : modelId = Value(modelId);
  static Insertable<AssistantChoiceRecord> custom({
    Expression<int>? id,
    Expression<String>? modelId,
    Expression<String>? effort,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (modelId != null) 'model_id': modelId,
      if (effort != null) 'effort': effort,
    });
  }

  AssistantChoiceRecordsCompanion copyWith({
    Value<int>? id,
    Value<String>? modelId,
    Value<String?>? effort,
  }) {
    return AssistantChoiceRecordsCompanion(
      id: id ?? this.id,
      modelId: modelId ?? this.modelId,
      effort: effort ?? this.effort,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (modelId.present) {
      map['model_id'] = Variable<String>(modelId.value);
    }
    if (effort.present) {
      map['effort'] = Variable<String>(effort.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AssistantChoiceRecordsCompanion(')
          ..write('id: $id, ')
          ..write('modelId: $modelId, ')
          ..write('effort: $effort')
          ..write(')'))
        .toString();
  }
}

abstract class _$ExcelliumDatabase extends GeneratedDatabase {
  _$ExcelliumDatabase(QueryExecutor e) : super(e);
  $ExcelliumDatabaseManager get managers => $ExcelliumDatabaseManager(this);
  late final $SheetRecordsTable sheetRecords = $SheetRecordsTable(this);
  late final $ColumnRecordsTable columnRecords = $ColumnRecordsTable(this);
  late final $ViewRecordsTable viewRecords = $ViewRecordsTable(this);
  late final $AssistantConversationRecordsTable assistantConversationRecords =
      $AssistantConversationRecordsTable(this);
  late final $AssistantChoiceRecordsTable assistantChoiceRecords =
      $AssistantChoiceRecordsTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    sheetRecords,
    columnRecords,
    viewRecords,
    assistantConversationRecords,
    assistantChoiceRecords,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'sheets',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('columns', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'sheets',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('views', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$SheetRecordsTableCreateCompanionBuilder =
    SheetRecordsCompanion Function({
      required String id,
      required String name,
      required int position,
      Value<int> rowid,
    });
typedef $$SheetRecordsTableUpdateCompanionBuilder =
    SheetRecordsCompanion Function({
      Value<String> id,
      Value<String> name,
      Value<int> position,
      Value<int> rowid,
    });

final class $$SheetRecordsTableReferences
    extends
        BaseReferences<_$ExcelliumDatabase, $SheetRecordsTable, SheetRecord> {
  $$SheetRecordsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static MultiTypedResultKey<$ColumnRecordsTable, List<ColumnRecord>>
  _columnRecordsRefsTable(_$ExcelliumDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.columnRecords,
        aliasName: 'sheets__id__columns__sheet_id',
      );

  $$ColumnRecordsTableProcessedTableManager get columnRecordsRefs {
    final manager = $$ColumnRecordsTableTableManager(
      $_db,
      $_db.columnRecords,
    ).filter((f) => f.sheetId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_columnRecordsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ViewRecordsTable, List<ViewRecord>>
  _viewRecordsRefsTable(_$ExcelliumDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.viewRecords,
        aliasName: 'sheets__id__views__sheet_id',
      );

  $$ViewRecordsTableProcessedTableManager get viewRecordsRefs {
    final manager = $$ViewRecordsTableTableManager(
      $_db,
      $_db.viewRecords,
    ).filter((f) => f.sheetId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_viewRecordsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$SheetRecordsTableFilterComposer
    extends Composer<_$ExcelliumDatabase, $SheetRecordsTable> {
  $$SheetRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  Expression<bool> columnRecordsRefs(
    Expression<bool> Function($$ColumnRecordsTableFilterComposer f) f,
  ) {
    final $$ColumnRecordsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.columnRecords,
      getReferencedColumn: (t) => t.sheetId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ColumnRecordsTableFilterComposer(
            $db: $db,
            $table: $db.columnRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> viewRecordsRefs(
    Expression<bool> Function($$ViewRecordsTableFilterComposer f) f,
  ) {
    final $$ViewRecordsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.viewRecords,
      getReferencedColumn: (t) => t.sheetId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ViewRecordsTableFilterComposer(
            $db: $db,
            $table: $db.viewRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SheetRecordsTableOrderingComposer
    extends Composer<_$ExcelliumDatabase, $SheetRecordsTable> {
  $$SheetRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SheetRecordsTableAnnotationComposer
    extends Composer<_$ExcelliumDatabase, $SheetRecordsTable> {
  $$SheetRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  Expression<T> columnRecordsRefs<T extends Object>(
    Expression<T> Function($$ColumnRecordsTableAnnotationComposer a) f,
  ) {
    final $$ColumnRecordsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.columnRecords,
      getReferencedColumn: (t) => t.sheetId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ColumnRecordsTableAnnotationComposer(
            $db: $db,
            $table: $db.columnRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> viewRecordsRefs<T extends Object>(
    Expression<T> Function($$ViewRecordsTableAnnotationComposer a) f,
  ) {
    final $$ViewRecordsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.viewRecords,
      getReferencedColumn: (t) => t.sheetId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ViewRecordsTableAnnotationComposer(
            $db: $db,
            $table: $db.viewRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$SheetRecordsTableTableManager
    extends
        RootTableManager<
          _$ExcelliumDatabase,
          $SheetRecordsTable,
          SheetRecord,
          $$SheetRecordsTableFilterComposer,
          $$SheetRecordsTableOrderingComposer,
          $$SheetRecordsTableAnnotationComposer,
          $$SheetRecordsTableCreateCompanionBuilder,
          $$SheetRecordsTableUpdateCompanionBuilder,
          (SheetRecord, $$SheetRecordsTableReferences),
          SheetRecord,
          PrefetchHooks Function({bool columnRecordsRefs, bool viewRecordsRefs})
        > {
  $$SheetRecordsTableTableManager(
    _$ExcelliumDatabase db,
    $SheetRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SheetRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SheetRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SheetRecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => SheetRecordsCompanion(
                id: id,
                name: name,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String name,
                required int position,
                Value<int> rowid = const Value.absent(),
              }) => SheetRecordsCompanion.insert(
                id: id,
                name: name,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SheetRecordsTable, SheetRecord>(table),
                  $$SheetRecordsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({columnRecordsRefs = false, viewRecordsRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (columnRecordsRefs) db.columnRecords,
                    if (viewRecordsRefs) db.viewRecords,
                  ],
                  addJoins: null,
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (columnRecordsRefs)
                        await $_getPrefetchedDataByColumns<
                          SheetRecord,
                          $SheetRecordsTable,
                          ColumnRecord,
                          $ColumnRecordsTable
                        >(
                          currentTable: table,
                          referencedTable: $$SheetRecordsTableReferences
                              ._columnRecordsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SheetRecordsTableReferences(
                                db,
                                table,
                                p0,
                              ).columnRecordsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'sheet_id',
                          typedResults: items,
                        ),
                      if (viewRecordsRefs)
                        await $_getPrefetchedDataByColumns<
                          SheetRecord,
                          $SheetRecordsTable,
                          ViewRecord,
                          $ViewRecordsTable
                        >(
                          currentTable: table,
                          referencedTable: $$SheetRecordsTableReferences
                              ._viewRecordsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$SheetRecordsTableReferences(
                                db,
                                table,
                                p0,
                              ).viewRecordsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'sheet_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$SheetRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$ExcelliumDatabase,
      $SheetRecordsTable,
      SheetRecord,
      $$SheetRecordsTableFilterComposer,
      $$SheetRecordsTableOrderingComposer,
      $$SheetRecordsTableAnnotationComposer,
      $$SheetRecordsTableCreateCompanionBuilder,
      $$SheetRecordsTableUpdateCompanionBuilder,
      (SheetRecord, $$SheetRecordsTableReferences),
      SheetRecord,
      PrefetchHooks Function({bool columnRecordsRefs, bool viewRecordsRefs})
    >;
typedef $$ColumnRecordsTableCreateCompanionBuilder =
    ColumnRecordsCompanion Function({
      required String id,
      required String sheetId,
      required String name,
      required String type,
      required int position,
      required double width,
      Value<String?> reference,
      Value<String?> style,
      Value<String?> options,
      Value<String?> pillColors,
      Value<String?> formula,
      Value<String?> groupCalc,
      Value<String?> calcCells,
      Value<String?> quantityUnit,
      Value<String?> constraints,
      Value<int> rowid,
    });
typedef $$ColumnRecordsTableUpdateCompanionBuilder =
    ColumnRecordsCompanion Function({
      Value<String> id,
      Value<String> sheetId,
      Value<String> name,
      Value<String> type,
      Value<int> position,
      Value<double> width,
      Value<String?> reference,
      Value<String?> style,
      Value<String?> options,
      Value<String?> pillColors,
      Value<String?> formula,
      Value<String?> groupCalc,
      Value<String?> calcCells,
      Value<String?> quantityUnit,
      Value<String?> constraints,
      Value<int> rowid,
    });

final class $$ColumnRecordsTableReferences
    extends
        BaseReferences<_$ExcelliumDatabase, $ColumnRecordsTable, ColumnRecord> {
  $$ColumnRecordsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $SheetRecordsTable _sheetIdTable(_$ExcelliumDatabase db) =>
      db.sheetRecords.createAlias('columns__sheet_id__sheets__id');

  $$SheetRecordsTableProcessedTableManager get sheetId {
    final $_column = $_itemColumn<String>('sheet_id')!;

    final manager = $$SheetRecordsTableTableManager(
      $_db,
      $_db.sheetRecords,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sheetIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ColumnRecordsTableFilterComposer
    extends Composer<_$ExcelliumDatabase, $ColumnRecordsTable> {
  $$ColumnRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reference => $composableBuilder(
    column: $table.reference,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get style => $composableBuilder(
    column: $table.style,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get options => $composableBuilder(
    column: $table.options,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pillColors => $composableBuilder(
    column: $table.pillColors,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get formula => $composableBuilder(
    column: $table.formula,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get groupCalc => $composableBuilder(
    column: $table.groupCalc,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get calcCells => $composableBuilder(
    column: $table.calcCells,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get quantityUnit => $composableBuilder(
    column: $table.quantityUnit,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get constraints => $composableBuilder(
    column: $table.constraints,
    builder: (column) => ColumnFilters(column),
  );

  $$SheetRecordsTableFilterComposer get sheetId {
    final $$SheetRecordsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sheetId,
      referencedTable: $db.sheetRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SheetRecordsTableFilterComposer(
            $db: $db,
            $table: $db.sheetRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ColumnRecordsTableOrderingComposer
    extends Composer<_$ExcelliumDatabase, $ColumnRecordsTable> {
  $$ColumnRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get width => $composableBuilder(
    column: $table.width,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reference => $composableBuilder(
    column: $table.reference,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get style => $composableBuilder(
    column: $table.style,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get options => $composableBuilder(
    column: $table.options,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pillColors => $composableBuilder(
    column: $table.pillColors,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get formula => $composableBuilder(
    column: $table.formula,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get groupCalc => $composableBuilder(
    column: $table.groupCalc,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get calcCells => $composableBuilder(
    column: $table.calcCells,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get quantityUnit => $composableBuilder(
    column: $table.quantityUnit,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get constraints => $composableBuilder(
    column: $table.constraints,
    builder: (column) => ColumnOrderings(column),
  );

  $$SheetRecordsTableOrderingComposer get sheetId {
    final $$SheetRecordsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sheetId,
      referencedTable: $db.sheetRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SheetRecordsTableOrderingComposer(
            $db: $db,
            $table: $db.sheetRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ColumnRecordsTableAnnotationComposer
    extends Composer<_$ExcelliumDatabase, $ColumnRecordsTable> {
  $$ColumnRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<String> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<double> get width =>
      $composableBuilder(column: $table.width, builder: (column) => column);

  GeneratedColumn<String> get reference =>
      $composableBuilder(column: $table.reference, builder: (column) => column);

  GeneratedColumn<String> get style =>
      $composableBuilder(column: $table.style, builder: (column) => column);

  GeneratedColumn<String> get options =>
      $composableBuilder(column: $table.options, builder: (column) => column);

  GeneratedColumn<String> get pillColors => $composableBuilder(
    column: $table.pillColors,
    builder: (column) => column,
  );

  GeneratedColumn<String> get formula =>
      $composableBuilder(column: $table.formula, builder: (column) => column);

  GeneratedColumn<String> get groupCalc =>
      $composableBuilder(column: $table.groupCalc, builder: (column) => column);

  GeneratedColumn<String> get calcCells =>
      $composableBuilder(column: $table.calcCells, builder: (column) => column);

  GeneratedColumn<String> get quantityUnit => $composableBuilder(
    column: $table.quantityUnit,
    builder: (column) => column,
  );

  GeneratedColumn<String> get constraints => $composableBuilder(
    column: $table.constraints,
    builder: (column) => column,
  );

  $$SheetRecordsTableAnnotationComposer get sheetId {
    final $$SheetRecordsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sheetId,
      referencedTable: $db.sheetRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SheetRecordsTableAnnotationComposer(
            $db: $db,
            $table: $db.sheetRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ColumnRecordsTableTableManager
    extends
        RootTableManager<
          _$ExcelliumDatabase,
          $ColumnRecordsTable,
          ColumnRecord,
          $$ColumnRecordsTableFilterComposer,
          $$ColumnRecordsTableOrderingComposer,
          $$ColumnRecordsTableAnnotationComposer,
          $$ColumnRecordsTableCreateCompanionBuilder,
          $$ColumnRecordsTableUpdateCompanionBuilder,
          (ColumnRecord, $$ColumnRecordsTableReferences),
          ColumnRecord,
          PrefetchHooks Function({bool sheetId})
        > {
  $$ColumnRecordsTableTableManager(
    _$ExcelliumDatabase db,
    $ColumnRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ColumnRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ColumnRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ColumnRecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> sheetId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<String> type = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<double> width = const Value.absent(),
                Value<String?> reference = const Value.absent(),
                Value<String?> style = const Value.absent(),
                Value<String?> options = const Value.absent(),
                Value<String?> pillColors = const Value.absent(),
                Value<String?> formula = const Value.absent(),
                Value<String?> groupCalc = const Value.absent(),
                Value<String?> calcCells = const Value.absent(),
                Value<String?> quantityUnit = const Value.absent(),
                Value<String?> constraints = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ColumnRecordsCompanion(
                id: id,
                sheetId: sheetId,
                name: name,
                type: type,
                position: position,
                width: width,
                reference: reference,
                style: style,
                options: options,
                pillColors: pillColors,
                formula: formula,
                groupCalc: groupCalc,
                calcCells: calcCells,
                quantityUnit: quantityUnit,
                constraints: constraints,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String sheetId,
                required String name,
                required String type,
                required int position,
                required double width,
                Value<String?> reference = const Value.absent(),
                Value<String?> style = const Value.absent(),
                Value<String?> options = const Value.absent(),
                Value<String?> pillColors = const Value.absent(),
                Value<String?> formula = const Value.absent(),
                Value<String?> groupCalc = const Value.absent(),
                Value<String?> calcCells = const Value.absent(),
                Value<String?> quantityUnit = const Value.absent(),
                Value<String?> constraints = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ColumnRecordsCompanion.insert(
                id: id,
                sheetId: sheetId,
                name: name,
                type: type,
                position: position,
                width: width,
                reference: reference,
                style: style,
                options: options,
                pillColors: pillColors,
                formula: formula,
                groupCalc: groupCalc,
                calcCells: calcCells,
                quantityUnit: quantityUnit,
                constraints: constraints,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ColumnRecordsTable, ColumnRecord>(table),
                  $$ColumnRecordsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sheetId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (sheetId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.sheetId,
                        referencedTable: $$ColumnRecordsTableReferences
                            ._sheetIdTable(db),
                        referencedColumn: $$ColumnRecordsTableReferences
                            ._sheetIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ColumnRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$ExcelliumDatabase,
      $ColumnRecordsTable,
      ColumnRecord,
      $$ColumnRecordsTableFilterComposer,
      $$ColumnRecordsTableOrderingComposer,
      $$ColumnRecordsTableAnnotationComposer,
      $$ColumnRecordsTableCreateCompanionBuilder,
      $$ColumnRecordsTableUpdateCompanionBuilder,
      (ColumnRecord, $$ColumnRecordsTableReferences),
      ColumnRecord,
      PrefetchHooks Function({bool sheetId})
    >;
typedef $$ViewRecordsTableCreateCompanionBuilder =
    ViewRecordsCompanion Function({
      required String id,
      required String sheetId,
      required String name,
      required int position,
      required String spec,
      Value<bool> isDefault,
      Value<int> rowid,
    });
typedef $$ViewRecordsTableUpdateCompanionBuilder =
    ViewRecordsCompanion Function({
      Value<String> id,
      Value<String> sheetId,
      Value<String> name,
      Value<int> position,
      Value<String> spec,
      Value<bool> isDefault,
      Value<int> rowid,
    });

final class $$ViewRecordsTableReferences
    extends BaseReferences<_$ExcelliumDatabase, $ViewRecordsTable, ViewRecord> {
  $$ViewRecordsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $SheetRecordsTable _sheetIdTable(_$ExcelliumDatabase db) =>
      db.sheetRecords.createAlias('views__sheet_id__sheets__id');

  $$SheetRecordsTableProcessedTableManager get sheetId {
    final $_column = $_itemColumn<String>('sheet_id')!;

    final manager = $$SheetRecordsTableTableManager(
      $_db,
      $_db.sheetRecords,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_sheetIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ViewRecordsTableFilterComposer
    extends Composer<_$ExcelliumDatabase, $ViewRecordsTable> {
  $$ViewRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get spec => $composableBuilder(
    column: $table.spec,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get isDefault => $composableBuilder(
    column: $table.isDefault,
    builder: (column) => ColumnFilters(column),
  );

  $$SheetRecordsTableFilterComposer get sheetId {
    final $$SheetRecordsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sheetId,
      referencedTable: $db.sheetRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SheetRecordsTableFilterComposer(
            $db: $db,
            $table: $db.sheetRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ViewRecordsTableOrderingComposer
    extends Composer<_$ExcelliumDatabase, $ViewRecordsTable> {
  $$ViewRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get spec => $composableBuilder(
    column: $table.spec,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get isDefault => $composableBuilder(
    column: $table.isDefault,
    builder: (column) => ColumnOrderings(column),
  );

  $$SheetRecordsTableOrderingComposer get sheetId {
    final $$SheetRecordsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sheetId,
      referencedTable: $db.sheetRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SheetRecordsTableOrderingComposer(
            $db: $db,
            $table: $db.sheetRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ViewRecordsTableAnnotationComposer
    extends Composer<_$ExcelliumDatabase, $ViewRecordsTable> {
  $$ViewRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  GeneratedColumn<String> get spec =>
      $composableBuilder(column: $table.spec, builder: (column) => column);

  GeneratedColumn<bool> get isDefault =>
      $composableBuilder(column: $table.isDefault, builder: (column) => column);

  $$SheetRecordsTableAnnotationComposer get sheetId {
    final $$SheetRecordsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.sheetId,
      referencedTable: $db.sheetRecords,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$SheetRecordsTableAnnotationComposer(
            $db: $db,
            $table: $db.sheetRecords,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ViewRecordsTableTableManager
    extends
        RootTableManager<
          _$ExcelliumDatabase,
          $ViewRecordsTable,
          ViewRecord,
          $$ViewRecordsTableFilterComposer,
          $$ViewRecordsTableOrderingComposer,
          $$ViewRecordsTableAnnotationComposer,
          $$ViewRecordsTableCreateCompanionBuilder,
          $$ViewRecordsTableUpdateCompanionBuilder,
          (ViewRecord, $$ViewRecordsTableReferences),
          ViewRecord,
          PrefetchHooks Function({bool sheetId})
        > {
  $$ViewRecordsTableTableManager(
    _$ExcelliumDatabase db,
    $ViewRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ViewRecordsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ViewRecordsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ViewRecordsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> sheetId = const Value.absent(),
                Value<String> name = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<String> spec = const Value.absent(),
                Value<bool> isDefault = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ViewRecordsCompanion(
                id: id,
                sheetId: sheetId,
                name: name,
                position: position,
                spec: spec,
                isDefault: isDefault,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String sheetId,
                required String name,
                required int position,
                required String spec,
                Value<bool> isDefault = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ViewRecordsCompanion.insert(
                id: id,
                sheetId: sheetId,
                name: name,
                position: position,
                spec: spec,
                isDefault: isDefault,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ViewRecordsTable, ViewRecord>(table),
                  $$ViewRecordsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({sheetId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (sheetId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.sheetId,
                        referencedTable: $$ViewRecordsTableReferences
                            ._sheetIdTable(db),
                        referencedColumn: $$ViewRecordsTableReferences
                            ._sheetIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ViewRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$ExcelliumDatabase,
      $ViewRecordsTable,
      ViewRecord,
      $$ViewRecordsTableFilterComposer,
      $$ViewRecordsTableOrderingComposer,
      $$ViewRecordsTableAnnotationComposer,
      $$ViewRecordsTableCreateCompanionBuilder,
      $$ViewRecordsTableUpdateCompanionBuilder,
      (ViewRecord, $$ViewRecordsTableReferences),
      ViewRecord,
      PrefetchHooks Function({bool sheetId})
    >;
typedef $$AssistantConversationRecordsTableCreateCompanionBuilder =
    AssistantConversationRecordsCompanion Function({
      required String id,
      required String title,
      required int lastMessageAt,
      required String modelId,
      required String transcript,
      required String modelMemory,
      Value<int> rowid,
    });
typedef $$AssistantConversationRecordsTableUpdateCompanionBuilder =
    AssistantConversationRecordsCompanion Function({
      Value<String> id,
      Value<String> title,
      Value<int> lastMessageAt,
      Value<String> modelId,
      Value<String> transcript,
      Value<String> modelMemory,
      Value<int> rowid,
    });

class $$AssistantConversationRecordsTableFilterComposer
    extends Composer<_$ExcelliumDatabase, $AssistantConversationRecordsTable> {
  $$AssistantConversationRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelId => $composableBuilder(
    column: $table.modelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get transcript => $composableBuilder(
    column: $table.transcript,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelMemory => $composableBuilder(
    column: $table.modelMemory,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AssistantConversationRecordsTableOrderingComposer
    extends Composer<_$ExcelliumDatabase, $AssistantConversationRecordsTable> {
  $$AssistantConversationRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelId => $composableBuilder(
    column: $table.modelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get transcript => $composableBuilder(
    column: $table.transcript,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelMemory => $composableBuilder(
    column: $table.modelMemory,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AssistantConversationRecordsTableAnnotationComposer
    extends Composer<_$ExcelliumDatabase, $AssistantConversationRecordsTable> {
  $$AssistantConversationRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get modelId =>
      $composableBuilder(column: $table.modelId, builder: (column) => column);

  GeneratedColumn<String> get transcript => $composableBuilder(
    column: $table.transcript,
    builder: (column) => column,
  );

  GeneratedColumn<String> get modelMemory => $composableBuilder(
    column: $table.modelMemory,
    builder: (column) => column,
  );
}

class $$AssistantConversationRecordsTableTableManager
    extends
        RootTableManager<
          _$ExcelliumDatabase,
          $AssistantConversationRecordsTable,
          AssistantConversationRecord,
          $$AssistantConversationRecordsTableFilterComposer,
          $$AssistantConversationRecordsTableOrderingComposer,
          $$AssistantConversationRecordsTableAnnotationComposer,
          $$AssistantConversationRecordsTableCreateCompanionBuilder,
          $$AssistantConversationRecordsTableUpdateCompanionBuilder,
          (
            AssistantConversationRecord,
            BaseReferences<
              _$ExcelliumDatabase,
              $AssistantConversationRecordsTable,
              AssistantConversationRecord
            >,
          ),
          AssistantConversationRecord,
          PrefetchHooks Function()
        > {
  $$AssistantConversationRecordsTableTableManager(
    _$ExcelliumDatabase db,
    $AssistantConversationRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AssistantConversationRecordsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AssistantConversationRecordsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AssistantConversationRecordsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<int> lastMessageAt = const Value.absent(),
                Value<String> modelId = const Value.absent(),
                Value<String> transcript = const Value.absent(),
                Value<String> modelMemory = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AssistantConversationRecordsCompanion(
                id: id,
                title: title,
                lastMessageAt: lastMessageAt,
                modelId: modelId,
                transcript: transcript,
                modelMemory: modelMemory,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String title,
                required int lastMessageAt,
                required String modelId,
                required String transcript,
                required String modelMemory,
                Value<int> rowid = const Value.absent(),
              }) => AssistantConversationRecordsCompanion.insert(
                id: id,
                title: title,
                lastMessageAt: lastMessageAt,
                modelId: modelId,
                transcript: transcript,
                modelMemory: modelMemory,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AssistantConversationRecordsTable,
                    AssistantConversationRecord
                  >(table),
                  BaseReferences<
                    _$ExcelliumDatabase,
                    $AssistantConversationRecordsTable,
                    AssistantConversationRecord
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AssistantConversationRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$ExcelliumDatabase,
      $AssistantConversationRecordsTable,
      AssistantConversationRecord,
      $$AssistantConversationRecordsTableFilterComposer,
      $$AssistantConversationRecordsTableOrderingComposer,
      $$AssistantConversationRecordsTableAnnotationComposer,
      $$AssistantConversationRecordsTableCreateCompanionBuilder,
      $$AssistantConversationRecordsTableUpdateCompanionBuilder,
      (
        AssistantConversationRecord,
        BaseReferences<
          _$ExcelliumDatabase,
          $AssistantConversationRecordsTable,
          AssistantConversationRecord
        >,
      ),
      AssistantConversationRecord,
      PrefetchHooks Function()
    >;
typedef $$AssistantChoiceRecordsTableCreateCompanionBuilder =
    AssistantChoiceRecordsCompanion Function({
      Value<int> id,
      required String modelId,
      Value<String?> effort,
    });
typedef $$AssistantChoiceRecordsTableUpdateCompanionBuilder =
    AssistantChoiceRecordsCompanion Function({
      Value<int> id,
      Value<String> modelId,
      Value<String?> effort,
    });

class $$AssistantChoiceRecordsTableFilterComposer
    extends Composer<_$ExcelliumDatabase, $AssistantChoiceRecordsTable> {
  $$AssistantChoiceRecordsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get modelId => $composableBuilder(
    column: $table.modelId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get effort => $composableBuilder(
    column: $table.effort,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AssistantChoiceRecordsTableOrderingComposer
    extends Composer<_$ExcelliumDatabase, $AssistantChoiceRecordsTable> {
  $$AssistantChoiceRecordsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get modelId => $composableBuilder(
    column: $table.modelId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get effort => $composableBuilder(
    column: $table.effort,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AssistantChoiceRecordsTableAnnotationComposer
    extends Composer<_$ExcelliumDatabase, $AssistantChoiceRecordsTable> {
  $$AssistantChoiceRecordsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get modelId =>
      $composableBuilder(column: $table.modelId, builder: (column) => column);

  GeneratedColumn<String> get effort =>
      $composableBuilder(column: $table.effort, builder: (column) => column);
}

class $$AssistantChoiceRecordsTableTableManager
    extends
        RootTableManager<
          _$ExcelliumDatabase,
          $AssistantChoiceRecordsTable,
          AssistantChoiceRecord,
          $$AssistantChoiceRecordsTableFilterComposer,
          $$AssistantChoiceRecordsTableOrderingComposer,
          $$AssistantChoiceRecordsTableAnnotationComposer,
          $$AssistantChoiceRecordsTableCreateCompanionBuilder,
          $$AssistantChoiceRecordsTableUpdateCompanionBuilder,
          (
            AssistantChoiceRecord,
            BaseReferences<
              _$ExcelliumDatabase,
              $AssistantChoiceRecordsTable,
              AssistantChoiceRecord
            >,
          ),
          AssistantChoiceRecord,
          PrefetchHooks Function()
        > {
  $$AssistantChoiceRecordsTableTableManager(
    _$ExcelliumDatabase db,
    $AssistantChoiceRecordsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AssistantChoiceRecordsTableFilterComposer(
                $db: db,
                $table: table,
              ),
          createOrderingComposer: () =>
              $$AssistantChoiceRecordsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AssistantChoiceRecordsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> modelId = const Value.absent(),
                Value<String?> effort = const Value.absent(),
              }) => AssistantChoiceRecordsCompanion(
                id: id,
                modelId: modelId,
                effort: effort,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String modelId,
                Value<String?> effort = const Value.absent(),
              }) => AssistantChoiceRecordsCompanion.insert(
                id: id,
                modelId: modelId,
                effort: effort,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $AssistantChoiceRecordsTable,
                    AssistantChoiceRecord
                  >(table),
                  BaseReferences<
                    _$ExcelliumDatabase,
                    $AssistantChoiceRecordsTable,
                    AssistantChoiceRecord
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AssistantChoiceRecordsTableProcessedTableManager =
    ProcessedTableManager<
      _$ExcelliumDatabase,
      $AssistantChoiceRecordsTable,
      AssistantChoiceRecord,
      $$AssistantChoiceRecordsTableFilterComposer,
      $$AssistantChoiceRecordsTableOrderingComposer,
      $$AssistantChoiceRecordsTableAnnotationComposer,
      $$AssistantChoiceRecordsTableCreateCompanionBuilder,
      $$AssistantChoiceRecordsTableUpdateCompanionBuilder,
      (
        AssistantChoiceRecord,
        BaseReferences<
          _$ExcelliumDatabase,
          $AssistantChoiceRecordsTable,
          AssistantChoiceRecord
        >,
      ),
      AssistantChoiceRecord,
      PrefetchHooks Function()
    >;

class $ExcelliumDatabaseManager {
  final _$ExcelliumDatabase _db;
  $ExcelliumDatabaseManager(this._db);
  $$SheetRecordsTableTableManager get sheetRecords =>
      $$SheetRecordsTableTableManager(_db, _db.sheetRecords);
  $$ColumnRecordsTableTableManager get columnRecords =>
      $$ColumnRecordsTableTableManager(_db, _db.columnRecords);
  $$ViewRecordsTableTableManager get viewRecords =>
      $$ViewRecordsTableTableManager(_db, _db.viewRecords);
  $$AssistantConversationRecordsTableTableManager
  get assistantConversationRecords =>
      $$AssistantConversationRecordsTableTableManager(
        _db,
        _db.assistantConversationRecords,
      );
  $$AssistantChoiceRecordsTableTableManager get assistantChoiceRecords =>
      $$AssistantChoiceRecordsTableTableManager(
        _db,
        _db.assistantChoiceRecords,
      );
}
