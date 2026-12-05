import '../../../printing/domain/entities/receipt_preferences.dart';

class LaundrySettings {
  final String businessName;
  final String phone;
  final String address;
  final String paperSize;
  final String? defaultPrinter;
  final String? defaultPrinterName;
  final ReceiptPreferences receiptPreferences;
  final ReceiptPreferences itemReceiptPreferences;
  const LaundrySettings({
    required this.businessName,
    required this.phone,
    required this.address,
    required this.paperSize,
    this.defaultPrinter,
    this.defaultPrinterName,
    this.receiptPreferences = ReceiptPreferences.defaults,
    this.itemReceiptPreferences = ReceiptPreferences.defaults,
  });
  LaundrySettings copyWith({
    String? businessName,
    String? phone,
    String? address,
    String? paperSize,
    String? defaultPrinter,
    String? defaultPrinterName,
    ReceiptPreferences? receiptPreferences,
    ReceiptPreferences? itemReceiptPreferences,
  }) =>
      LaundrySettings(
        businessName: businessName ?? this.businessName,
        phone: phone ?? this.phone,
        address: address ?? this.address,
        paperSize: paperSize ?? this.paperSize,
        defaultPrinter: defaultPrinter ?? this.defaultPrinter,
        defaultPrinterName: defaultPrinterName ?? this.defaultPrinterName,
        receiptPreferences: receiptPreferences ?? this.receiptPreferences,
        itemReceiptPreferences:
            itemReceiptPreferences ?? this.itemReceiptPreferences,
      );

  ReceiptPreferences preferencesFor(ReceiptCopy copy) => switch (copy) {
        ReceiptCopy.customer => receiptPreferences,
        ReceiptCopy.itemTag => itemReceiptPreferences,
      };
}
