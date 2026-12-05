import 'package:equatable/equatable.dart';

enum ReceiptCopy { customer, itemTag }

extension ReceiptCopyLabel on ReceiptCopy {
  String get printLabel => switch (this) {
        ReceiptCopy.customer => 'Bon Pelanggan',
        ReceiptCopy.itemTag => 'Penanda Barang',
      };
}

enum ReceiptField {
  outlet,
  qr,
  customerName,
  invoice,
  enteredAt,
  estimatedFinish,
  services,
  total,
  paymentStatus,
  outletPhone,
  customerPhone,
  printedAt,
  serviceStatus,
  notes,
  paidAmount,
  remainingPayment,
  paymentMethod,
  footer,
}

/// Receipt content is independent of transaction/payment calculations.
class ReceiptPreferences extends Equatable {
  const ReceiptPreferences._(this.fields);

  factory ReceiptPreferences({required Iterable<ReceiptField> fields}) =>
      ReceiptPreferences._(Set.unmodifiable(fields));

  static const defaults = ReceiptPreferences._({
    ReceiptField.outlet,
    ReceiptField.qr,
    ReceiptField.customerName,
    ReceiptField.invoice,
    ReceiptField.enteredAt,
    ReceiptField.estimatedFinish,
    ReceiptField.services,
    ReceiptField.total,
    ReceiptField.paymentStatus,
  });
  static final all = ReceiptPreferences(fields: ReceiptField.values);

  final Set<ReceiptField> fields;

  bool includes(ReceiptField field) => fields.contains(field);

  bool get hasPrintableContent => fields.any((field) => !const {
        ReceiptField.outletPhone,
        ReceiptField.customerPhone,
        ReceiptField.serviceStatus,
        ReceiptField.notes,
      }.contains(field));

  ReceiptPreferences withField(ReceiptField field, bool enabled) {
    final selected = {...fields};
    if (enabled) {
      selected.add(field);
    } else {
      selected.remove(field);
    }
    return ReceiptPreferences(fields: selected);
  }

  Map<String, dynamic> toJson() => {
        'version': 1,
        'fields': {
          for (final field in ReceiptField.values) field.name: includes(field),
        },
      };

  factory ReceiptPreferences.fromJson(Object? json) {
    if (json is! Map || json['fields'] is! Map) return defaults;
    final values = json['fields'] as Map;
    final selected = {...defaults.fields};
    for (final field in ReceiptField.values) {
      final value = values[field.name];
      if (value == true) selected.add(field);
      if (value == false) selected.remove(field);
    }
    final preferences = ReceiptPreferences(fields: selected);
    return preferences.hasPrintableContent ? preferences : defaults;
  }

  @override
  List<Object?> get props => [fields];
}
