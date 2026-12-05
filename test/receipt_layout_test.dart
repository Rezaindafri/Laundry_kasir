import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:laundry_management_system/features/printing/domain/entities/receipt_preferences.dart';
import 'package:laundry_management_system/features/printing/data/services/thermal_receipt_header.dart';
import 'package:laundry_management_system/features/printing/data/services/thermal_receipt_service_native.dart';
import 'package:laundry_management_system/features/transactions/data/models/transaction_model.dart';
import 'package:laundry_management_system/features/transactions/presentation/screens/transactions_screen.dart';

final _transactionPayload = <String, dynamic>{
  'id': 1,
  'invoice_number': 'INV-20261022-0001',
  'customer_id': 1,
  'customer': {'name': 'Pelanggan Fixture', 'phone': '081234567890'},
  'total_price': 100000,
  'paid_amount': 30000,
  'payment_status': 'downPayment',
  'created_at': '2026-10-22T01:00:00Z',
  'estimated_finish_at': '2026-10-22T03:00:00Z',
  'laundry_status': 'received',
  'transaction_details': [
    {
      'id': 1,
      'service_id': 1,
      'service_name': 'Layanan fixture',
      'service_unit': 'kg',
      'qty': 5,
      'price': 20000,
      'subtotal': 100000,
      'estimated_finish_at': '2026-10-22T03:00:00Z',
      'laundry_status': 'received'
    },
  ],
};
final _transaction = TransactionModel.fromJson(_transactionPayload).toEntity();

List<int> _withoutRaster(List<int> bytes) {
  final result = <int>[];
  for (var index = 0; index < bytes.length;) {
    if (index + 7 < bytes.length &&
        bytes[index] == 0x1d &&
        bytes[index + 1] == 0x76 &&
        bytes[index + 2] == 0x30) {
      final rowBytes = bytes[index + 4] | bytes[index + 5] << 8;
      final height = bytes[index + 6] | bytes[index + 7] << 8;
      index += 8 + rowBytes * height;
    } else if (index + 4 < bytes.length &&
        bytes[index] == 0x1b &&
        bytes[index + 1] == 0x2a) {
      final columns = bytes[index + 3] | bytes[index + 4] << 8;
      final bytesPerColumn = bytes[index + 2] == 33 ? 3 : 1;
      index += 5 + columns * bytesPerColumn;
    } else if (index + 4 < bytes.length &&
        bytes[index] == 0x1d &&
        bytes[index + 1] == 0x28 &&
        bytes[index + 2] == 0x6b) {
      final commandLength = bytes[index + 3] | bytes[index + 4] << 8;
      index += 5 + commandLength;
    } else {
      result.add(bytes[index++]);
    }
  }
  return result;
}

bool _containsSequence(List<int> bytes, List<int> sequence) {
  for (var index = 0; index <= bytes.length - sequence.length; index++) {
    var matches = true;
    for (var offset = 0; offset < sequence.length; offset++) {
      if (bytes[index + offset] != sequence[offset]) {
        matches = false;
        break;
      }
    }
    if (matches) return true;
  }
  return false;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await initializeDateFormatting('id_ID');
    const fontPath = String.fromEnvironment('RECEIPT_PREVIEW_FONT');
    if (fontPath.isNotEmpty) {
      await (FontLoader('monospace')
            ..addFont(File(fontPath)
                .readAsBytes()
                .then((value) => ByteData.sublistView(value))))
          .load();
    }
  });

  test('thermal receipt uses ESC * image data instead of GS v 0 raster',
      () async {
    final bytes = await ThermalReceiptService().buildReceipt(_transaction);

    expect(_containsSequence(bytes, [0x1b, 0x2a, 33]), isTrue);
    expect(_containsSequence(bytes, [0x1d, 0x76, 0x30]), isFalse);
    expect(_containsSequence(bytes, [0x1d, 0x28, 0x6b]), isFalse);
  });

  for (final width in [384, 576]) {
    test(
        'invoice visibility changes header image on $width dot paper',
        () async {
      final profile = await CapabilityProfile.load();
      Generator generator() => Generator(
          width == 384 ? PaperSize.mm58 : PaperSize.mm80, profile);
      Future<List<int>> header(bool visible) => buildThermalReceiptHeader(
          generator: generator(),
          invoice: _transaction.invoice,
          customerName: _transaction.customerName,
          customerPhone: '',
          width: width,
          showInvoice: visible);
          final withCode = await header(true);
          final withoutCode = await header(false);
          expect(_containsSequence(withCode, [0x1b, 0x2a, 33]), isTrue);
          expect(_containsSequence(withoutCode, [0x1b, 0x2a, 33]), isTrue);
          expect(withCode, isNot(equals(withoutCode)));
    });

    test('long phone is sent as readable text on $width dot paper',
        () async {
      final profile = await CapabilityProfile.load();
        final withoutPhone = await buildThermalReceiptHeader(
          generator: Generator(
            width == 384 ? PaperSize.mm58 : PaperSize.mm80, profile),
          invoice: _transaction.invoice,
          customerName: 'Rani',
          customerPhone: '',
          width: width);
        final withPhone = await buildThermalReceiptHeader(
          generator: Generator(
              width == 384 ? PaperSize.mm58 : PaperSize.mm80, profile),
          invoice: _transaction.invoice,
          customerName: 'Rani',
          customerPhone: '+628123456789012',
          width: width);
          expect(withPhone.length, greaterThan(withoutPhone.length));
    });

        test('header uses original paper width for $width dot paper',
        () async {
      final profile = await CapabilityProfile.load();
      final bytes = await buildThermalReceiptHeader(
          generator: Generator(
              width == 384 ? PaperSize.mm58 : PaperSize.mm80, profile),
          invoice: _transaction.invoice,
          customerName: _transaction.customerName,
          customerPhone: _transaction.customerPhone,
          width: width);
      expect(_containsSequence(bytes, [0x1b, 0x2a, 33,
        width & 255, width >> 8]), isTrue);
      expect(_containsSequence(bytes, [0x1d, 0x76, 0x30]), isFalse);
      expect(_containsSequence(bytes, [0x1d, 0x28, 0x6b]), isFalse);
    });
  }

  for (final paper in ['58 mm', '80 mm']) {
    test(
        'default $paper receipt prints requested sections without optional details',
        () async {
      final bytes = await ThermalReceiptService().buildReceipt(_transaction,
          businessName: 'Usaha Fixture',
          businessPhone: '081111111111',
          paperSize: paper);
      final body = String.fromCharCodes(_withoutRaster(bytes));
      for (final content in [
        'Usaha Fixture',
        'Masuk:',
        'Est. akhir:',
        'Layanan fixture',
        'Total',
        'Rp100.000',
        'DP'
      ]) {
        expect(body, contains(content), reason: content);
      }
      for (final hidden in [
        'NO. TRANSAKSI',
        'Dicetak:',
        '081111111111',
        'Dibayar',
        'Sisa',
        'Rp30.000',
        'Rp70.000',
        'Metode',
        'Status:',
        'Terima kasih.'
      ]) {
        expect(body, isNot(contains(hidden)), reason: hidden);
      }
      expect(body.indexOf('Total'), lessThan(body.lastIndexOf('DP')));
      expect(body, isNot(contains(_transaction.invoice)));
    });

    test(
        'custom $paper receipt can omit QR and services but keep payment fields',
        () async {
      final selected = ReceiptPreferences(fields: {
        ReceiptField.outlet,
        ReceiptField.customerName,
        ReceiptField.invoice,
        ReceiptField.total,
        ReceiptField.paymentStatus,
        ReceiptField.remainingPayment,
      });
      final bytes = await ThermalReceiptService().buildReceipt(_transaction,
          paperSize: paper, receiptPreferences: selected);
      final body = String.fromCharCodes(bytes);
      expect(body, isNot(contains('\x1dv0')));
      expect(body, contains(_transaction.customerName));
      expect(body, contains(_transaction.invoice));
      expect(body, contains('Rp70.000'));
      expect(body, isNot(contains('Layanan fixture')));
      expect(body, isNot(contains('Masuk:')));
    });

    test(
        'readable $paper receipt keeps normal font, all totals and footer clearance',
        () async {
      final bytes = await ThermalReceiptService().buildReceipt(_transaction,
          businessName: 'Usaha Fixture',
          paperSize: paper,
          receiptPreferences: ReceiptPreferences.all);
      expect(bytes.take(2), [0x1b, 0x40]);
      expect(bytes.sublist(bytes.length - 6), [0x1b, 0x64, 3, 0x1d, 0x56, 0]);
      final body = String.fromCharCodes(_withoutRaster(bytes));
      expect(body, contains('\x1bM\x00'));
      expect(body, isNot(contains('\x1bM\x01')));
      expect(body, contains('\x1d!\x11')); // double-size business heading
      expect(body, isNot(contains(_transaction.invoice)));
      expect(body, contains('Rp100.000'));
      expect(body, contains('Rp30.000'));
      expect(body, contains('Rp70.000'));
      expect(body, contains('Layanan fixture'));
      expect(RegExp('\x1bd').allMatches(body), hasLength(1));
    });

    test(
        '$paper item tag uses its own selected content and keeps invoice identity',
        () async {
      final selected = ReceiptPreferences(fields: {
        ReceiptField.qr,
        ReceiptField.customerName,
        ReceiptField.invoice,
        ReceiptField.services,
      });
      final bytes = await ThermalReceiptService().buildReceipt(_transaction,
          paperSize: paper,
          receiptPreferences: selected,
          receiptCopy: ReceiptCopy.itemTag);
      final body = String.fromCharCodes(_withoutRaster(bytes));
      expect(bytes.take(2), [0x1b, 0x40]);
      expect(body, contains('PENANDA BARANG'));
      expect(body, isNot(contains(_transaction.invoice)));
      expect(body, contains('Layanan fixture'));
      expect(body, isNot(contains('Total')));
      expect(body, isNot(contains('DP')));
      expect(body, isNot(contains('Dibayar')));
      expect(bytes.sublist(bytes.length - 6), [0x1b, 0x64, 3, 0x1d, 0x56, 0]);
    });

    test('$paper receipt restores detail, notes, print time and payment method',
        () async {
      final transaction = TransactionModel.fromJson({
        ..._transactionPayload,
        'notes': 'Pisahkan pakaian putih.\nJangan gunakan pewangi.',
        'total_price': 125000,
        'payment_method': 'transfer',
        'transaction_details': [
          {
            'id': 1,
            'service_id': 1,
            'service_name': 'Cuci setrika lengkap',
            'service_unit': 'kg',
            'qty': 5,
            'price': 20000,
            'express_fee': 25000,
            'subtotal': 125000,
            'estimated_finish_at': '2026-10-22T03:00:00Z',
            'laundry_status': 'completed',
          },
        ],
      }).toEntity();
      final body = String.fromCharCodes(_withoutRaster(
          await ThermalReceiptService().buildReceipt(transaction,
              businessName: 'Usaha Fixture',
              businessPhone: '081111111111',
              paperSize: paper,
              receiptPreferences: ReceiptPreferences.all,
              printedAt: DateTime.parse('2026-10-22T04:30:00Z'))));
      for (final content in [
        '081111111111',
        'Masuk: 22/10/26 08:00 WIB',
        'Dicetak: 22/10/26 11:30 WIB',
        'Cuci setrika lengkap',
        '5 kg x Rp20.000',
        'Express termasuk: Rp25.000',
        'Rp125.000',
        'Rp30.000',
        'Rp95.000',
        'Est. 22/10/26 10:00 WIB',
        'Status: Selesai',
        'Catatan',
        'Pisahkan pakaian putih.\nJangan gunakan pewangi.',
        'Transfer',
        'Terima kasih.',
      ]) {
        expect(body, contains(content), reason: content);
      }
    });
  }

  testWidgets(
      'default receipt image follows the requested content and status under total',
      (tester) async {
    final key = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: RepaintBoundary(
                    key: key,
                    child: ReceiptImage(
                        transaction: _transaction,
                        businessName: 'Usaha Fixture',
                        businessPhone: '081111111111'))))));
    for (final label in [
      'Usaha Fixture',
      _transaction.customerName,
      _transaction.invoice,
      'Masuk',
      'Est. Akhir',
      'Layanan',
      'Layanan fixture',
      'Total',
      'DP'
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.byType(QrImageView), findsOneWidget);
    for (final hidden in [
      'NO. TRANSAKSI',
      'Dicetak',
      '081111111111',
      'Sudah dibayar',
      'Sisa tagihan',
      'Rp30.000',
      'Rp70.000',
      'Metode',
      'Status pembayaran'
    ]) {
      expect(find.text(hidden), findsNothing, reason: hidden);
    }
    expect(tester.getTopLeft(find.text('DP')).dy,
        greaterThan(tester.getTopLeft(find.text('Total')).dy));
    expect(tester.takeException(), isNull);
    const preview = String.fromEnvironment('RECEIPT_DEFAULT_PREVIEW_PATH');
    if (preview.isNotEmpty) {
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File(preview);
          await file.parent.create(recursive: true);
          await file.writeAsBytes(data!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }
  });

  testWidgets(
      'custom image receipt omits unselected fields and retains selected amounts',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: ReceiptImage(
                transaction: _transaction,
                businessName: 'Usaha Fixture',
                businessPhone: '',
                receiptPreferences: ReceiptPreferences(fields: {
                  ReceiptField.total,
                  ReceiptField.paymentStatus,
                  ReceiptField.remainingPayment,
                })))));
    expect(find.byType(QrImageView), findsNothing);
    expect(find.text(_transaction.customerName), findsNothing);
    expect(find.text(_transaction.invoice), findsNothing);
    expect(find.text('Layanan fixture'), findsNothing);
    expect(find.text('Rp100.000'), findsOneWidget);
    expect(find.text('DP'), findsOneWidget);
    expect(find.text('Rp70.000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'receipt image keeps long names, full amounts and notes on mobile',
      (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final transaction = TransactionModel.fromJson({
      ..._transactionPayload,
      'customer': {
        'name': 'Pelanggan Dengan Nama Panjang Sekali',
        'phone': '081234567890',
      },
      'notes': 'Pisahkan barang putih.\nTanpa pewangi tambahan.',
      'total_price': 1234567890,
      'paid_amount': 40000,
      'transaction_details': [
        {
          'id': 1,
          'service_id': 1,
          'service_name': 'Layanan khusus dengan nama yang panjang',
          'service_unit': 'pcs',
          'qty': 10,
          'price': 123456789,
          'subtotal': 1234567890,
          'timing_configured': true,
          'laundry_status': 'completed',
        },
      ],
    }).toEntity();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: ReceiptImage(
                    transaction: transaction,
                    businessName: 'Nama Usaha Dengan Nama Sangat Panjang',
                    receiptPreferences: ReceiptPreferences.all,
                    businessPhone: '081111111111')))));
    for (final text in [
      transaction.customerName,
      'Layanan khusus dengan nama yang panjang',
      '10 pcs x Rp123.456.789',
      'Rp40.000',
      'Rp1.234.527.890',
      transaction.notes!,
      'Tanpa estimasi',
      'Status: Selesai',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(find.text('Rp1.234.567.890'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'receipt image puts a smaller invoice under the prominent name beside QR',
      (tester) async {
    final previewKey = GlobalKey();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
      child: RepaintBoundary(
          key: previewKey,
          child: ReceiptImage(
              transaction: _transaction,
              businessName: 'Usaha Fixture',
              receiptPreferences: ReceiptPreferences.all,
              businessPhone: '081111111111')),
    ))));
    final qr = tester.getRect(find.byType(QrImageView));
    final customer = tester.getRect(find.text('Pelanggan Fixture'));
    final invoice = tester.getRect(find.text(_transaction.invoice));
    expect(qr.right, lessThan(customer.left));
    expect(invoice.top, greaterThanOrEqualTo(customer.bottom));
    expect(invoice.left, customer.left);
    expect(invoice.left, greaterThan(qr.right));
    expect(invoice.bottom, lessThanOrEqualTo(qr.bottom));
    expect(qr.width, greaterThanOrEqualTo(180));
    expect(tester.widget<Text>(find.text('Pelanggan Fixture')).style?.fontSize,
        greaterThanOrEqualTo(20));
    final codeStyle =
        tester.widget<Text>(find.text(_transaction.invoice)).style!;
    expect(
        codeStyle.fontSize,
        lessThan(tester
            .widget<Text>(find.text('Pelanggan Fixture'))
            .style!
            .fontSize!));
    expect(codeStyle.fontWeight, FontWeight.normal);
    expect(find.text('5 kg x Rp20.000'), findsOneWidget);
    expect(find.text('Dicetak'), findsOneWidget);
    expect(tester.widget<QrImageView>(find.byType(QrImageView)).semanticsLabel,
        'Kode transaksi ${_transaction.invoice}');
    // The service subtotal equals the transaction total in this fixture.
    expect(find.text('Rp100.000'), findsNWidgets(2));
    expect(find.text('Rp30.000'), findsOneWidget);
    expect(find.text('Rp70.000'), findsOneWidget);
    expect(tester.takeException(), isNull);
    const path = String.fromEnvironment('RECEIPT_PREVIEW_PATH');
    if (path.isNotEmpty) {
      await tester.runAsync(() async {
        final boundary = previewKey.currentContext!.findRenderObject()!
            as RenderRepaintBoundary;
        final image = await boundary.toImage(pixelRatio: 2);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          final file = File(path);
          await file.parent.create(recursive: true);
          await file.writeAsBytes(data!.buffer.asUint8List());
        } finally {
          image.dispose();
        }
      });
    }
  });
}
