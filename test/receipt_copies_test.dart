import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:laundry_management_system/features/printing/data/services/printer_device_service.dart';
import 'package:laundry_management_system/features/printing/data/services/thermal_receipt_service.dart';
import 'package:laundry_management_system/features/printing/domain/entities/printer_device.dart';
import 'package:laundry_management_system/features/printing/domain/entities/receipt_preferences.dart';
import 'package:laundry_management_system/features/printing/presentation/providers/printing_providers.dart';
import 'package:laundry_management_system/features/settings/domain/entities/laundry_settings.dart';
import 'package:laundry_management_system/features/settings/presentation/providers/settings_providers.dart';
import 'package:laundry_management_system/features/transactions/data/models/transaction_model.dart';
import 'package:laundry_management_system/features/transactions/domain/entities/transaction_entity.dart';
import 'package:laundry_management_system/features/transactions/presentation/screens/transactions_screen.dart';

final _transaction = TransactionModel.fromJson({
  'id': 1,
  'invoice_number': 'INV-PRINT-1',
  'customer_id': 1,
  'customer': {'name': 'Rani', 'phone': '081234567890'},
  'total_price': 100000,
  'paid_amount': 30000,
  'payment_status': 'downPayment',
  'created_at': '2026-11-21T01:00:00Z',
  'laundry_status': 'received',
}).toEntity();

final _settings = LaundrySettings(
  businessName: 'Outlet fixture',
  phone: '',
  address: '',
  paperSize: '58 mm',
  defaultPrinter: 'AA:BB:CC:DD:EE:FF',
  receiptPreferences: ReceiptPreferences.all,
  itemReceiptPreferences: ReceiptPreferences(fields: {
    ReceiptField.qr,
    ReceiptField.customerName,
    ReceiptField.invoice,
  }),
);

class _Settings extends LaundrySettingsNotifier {
  _Settings(this.value);
  final LaundrySettings value;
  @override
  Future<LaundrySettings> build() async => value;
}

class _ReadyPrinter extends PrinterDeviceService {
  @override
  Future<void> ensureReady() async {}
}

class _Printer extends ThermalReceiptService {
  final copies = <ReceiptCopy>[];
  final contents = <ReceiptPreferences>[];
  Completer<bool>? pending;
  bool fail = false;
  @override
  Future<bool> print(
    TransactionEntity transaction, {
    required String macAddress,
    String businessName = 'CLEAN FRESH LAUNDRY',
    String businessPhone = '',
    String paperSize = '58 mm',
    ReceiptPreferences receiptPreferences = ReceiptPreferences.defaults,
    ReceiptCopy receiptCopy = ReceiptCopy.customer,
  }) async {
    copies.add(receiptCopy);
    contents.add(receiptPreferences);
    if (fail) throw const PrinterException('Simulasi printer gagal.');
    if (pending != null) return pending!.future;
    return true;
  }
}

Widget _app(_Printer printer, {LaundrySettings? settings}) => ProviderScope(
        overrides: [
          laundrySettingsProvider
              .overrideWith(() => _Settings(settings ?? _settings)),
          printerDeviceServiceProvider.overrideWithValue(_ReadyPrinter()),
          thermalReceiptServiceProvider.overrideWithValue(printer),
        ],
        child: MaterialApp(
            home: Scaffold(
                body: Center(
                    child: SizedBox(
                        width: 300,
                        child: TransactionReceiptButtons(
                            transaction: _transaction))))));

void main() {
  testWidgets('customer and item buttons send their own copy and saved content',
      (tester) async {
    final printer = _Printer();
    await tester.pumpWidget(_app(printer));
    await tester.pumpAndSettle();
    expect(find.text('Bon Pelanggan'), findsOneWidget);
    expect(find.text('Penanda Barang'), findsOneWidget);
    await tester.tap(find.text('Bon Pelanggan'));
    await tester.pumpAndSettle();
    expect(find.text('Kirim bon ke WhatsApp'), findsOneWidget);
    await tester.tap(find.text('Print bon'));
    await tester.pumpAndSettle();
    expect(printer.copies, [ReceiptCopy.customer]);
    expect(printer.contents.single, _settings.receiptPreferences);
    await tester.tap(find.text('Penanda Barang'));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Kirim bon ke WhatsApp'), findsNothing);
    expect(printer.copies, [ReceiptCopy.customer, ReceiptCopy.itemTag]);
    expect(printer.contents.last, _settings.itemReceiptPreferences);
    expect(find.text('Penanda Barang berhasil dikirim ke printer.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'a running item print disables both actions without duplicate printing',
      (tester) async {
    final printer = _Printer()..pending = Completer<bool>();
    await tester.pumpWidget(_app(printer));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Penanda Barang'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(printer.copies, [ReceiptCopy.itemTag]);
    expect(
        tester
            .widgetList<FilledButton>(find.byType(FilledButton))
            .every((button) => button.onPressed == null),
        isTrue);
    await tester.tap(find.text('Bon Pelanggan'));
    await tester.pump();
    expect(printer.copies, hasLength(1));
    printer.pending!.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('Penanda Barang'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('missing printer gives feedback and never sends an item print',
      (tester) async {
    final printer = _Printer();
    await tester.pumpWidget(_app(printer,
        settings: const LaundrySettings(
            businessName: 'Outlet',
            phone: '',
            address: '',
            paperSize: '58 mm')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Penanda Barang'));
    await tester.pumpAndSettle();
    expect(find.text('Pilih printer di Pengaturan terlebih dahulu.'),
        findsOneWidget);
    expect(printer.copies, isEmpty);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('printer failure releases actions so the user can retry',
      (tester) async {
    final printer = _Printer()..fail = true;
    await tester.pumpWidget(_app(printer));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Penanda Barang'));
    await tester.pumpAndSettle();
    expect(find.text('Simulasi printer gagal.'), findsOneWidget);
    printer.fail = false;
    await tester.tap(find.text('Penanda Barang'));
    await tester.pumpAndSettle();
    expect(printer.copies, hasLength(2));
    expect(find.text('Penanda Barang berhasil dikirim ke printer.'),
        findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'closing the page while printing does not use a disposed widget ref',
      (tester) async {
    final printer = _Printer()..pending = Completer<bool>();
    await tester.pumpWidget(_app(printer));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Penanda Barang'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(printer.copies, [ReceiptCopy.itemTag]);
    await tester.pumpWidget(const SizedBox.shrink());
    printer.pending!.complete(true);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
