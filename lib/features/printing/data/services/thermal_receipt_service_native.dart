import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:intl/intl.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';

import 'printer_device_service_native.dart';
import 'thermal_receipt_header.dart';
import '../../domain/entities/printer_device.dart';
import '../../domain/entities/receipt_preferences.dart';
import '../../../transactions/domain/entities/transaction_entity.dart';
import '../../../../core/utils/business_time.dart';
import '../../../../core/utils/receipt_text.dart';

class ThermalReceiptService {
  ThermalReceiptService({PrinterDeviceService? printerDeviceService})
      : _printerDeviceService = printerDeviceService ?? PrinterDeviceService();

  final PrinterDeviceService _printerDeviceService;
  bool _isPrinting = false;
  static const footerFeedLines = 3;
  static final _currency = NumberFormat.currency(
    locale: 'id_ID',
    symbol: 'Rp',
    decimalDigits: 0,
  );
  static final _dateTime = DateFormat('dd/MM/yy HH:mm', 'id_ID');

  static String buildEstimateSummary(TransactionEntity transaction) {
    if (!transaction.hasEstimatedFinish) return 'tanpa estimasi';
    final diff =
        transaction.estimatedFinishAt.difference(transaction.createdAt);
    final totalHours = diff.inHours;
    if (totalHours <= 0) return 'segera';

    final days = totalHours ~/ 24;
    final hours = totalHours % 24;
    if (days > 0 && hours > 0) {
      return '$days hari $hours jam';
    }
    if (days > 0) {
      return '$days hari';
    }
    return '$totalHours jam';
  }

  Future<List<int>> buildReceipt(
    TransactionEntity transaction, {
    String businessName = 'CLEAN FRESH LAUNDRY',
    String businessPhone = '',
    String paperSize = '58 mm',
    DateTime? printedAt,
    ReceiptPreferences receiptPreferences = ReceiptPreferences.defaults,
    ReceiptCopy receiptCopy = ReceiptCopy.customer,
  }) async {
    if (!receiptPreferences.hasPrintableContent) {
      throw const PrinterException(
          'Pilih informasi bon di Pengaturan Pencetakan.');
    }
    final profile = await CapabilityProfile.load();
    final generator = Generator(
      paperSize == '80 mm' ? PaperSize.mm80 : PaperSize.mm58,
      profile,
    );
    final bytes = <int>[...generator.reset()];
    // Font B would persist on later rows; always restore normal printer text.
    bytes.addAll(generator.setGlobalFont(PosFontType.fontA));
    bool show(ReceiptField field) => receiptPreferences.includes(field);
    var hasSection = false;
    void beginSection() {
      if (hasSection) bytes.addAll(generator.hr());
      hasSection = true;
    }

    void amountRow(String label, int amount, {bool emphasis = false}) {
      final height = emphasis ? PosTextSize.size2 : PosTextSize.size1;
      bytes.addAll(generator.row([
        PosColumn(
            text: label,
            width: 5,
            styles: PosStyles(bold: emphasis, height: height)),
        PosColumn(
            text: _currency.format(amount),
            width: 7,
            styles: PosStyles(
                align: PosAlign.right, bold: emphasis, height: height)),
      ]));
    }

    final hasCustomerName = show(ReceiptField.customerName);
    final hasCustomerPhone = show(ReceiptField.customerPhone) &&
        transaction.customerPhone.trim().isNotEmpty;
    final hasOutletPhone =
        show(ReceiptField.outletPhone) && businessPhone.trim().isNotEmpty;
    if (receiptCopy == ReceiptCopy.itemTag ||
        show(ReceiptField.outlet) ||
        show(ReceiptField.qr) ||
        hasCustomerName ||
        hasCustomerPhone ||
        hasOutletPhone ||
        show(ReceiptField.invoice)) {
      beginSection();
      if (receiptCopy == ReceiptCopy.itemTag) {
        bytes.addAll(generator.text('PENANDA BARANG',
            styles: const PosStyles(align: PosAlign.center, bold: true)));
      }
      if (show(ReceiptField.outlet)) {
        bytes.addAll(generator.text(businessName,
            styles: const PosStyles(
              align: PosAlign.center,
              bold: true,
              height: PosTextSize.size2,
              width: PosTextSize.size2,
            )));
      }
      if (hasOutletPhone) {
        bytes.addAll(generator.text(businessPhone.trim(),
            styles: const PosStyles(align: PosAlign.center)));
      }
      if (show(ReceiptField.qr)) {
        bytes.addAll(await buildThermalReceiptHeader(
          generator: generator,
          invoice: transaction.invoice,
          customerName: hasCustomerName ? transaction.customerName : '',
          customerPhone: hasCustomerPhone ? transaction.customerPhone : '',
          width: paperSize == '80 mm' ? 576 : 384,
          showInvoice: show(ReceiptField.invoice),
        ));
      } else {
        if (hasCustomerName) {
          bytes.addAll(generator.text(transaction.customerName,
              styles: const PosStyles(bold: true, height: PosTextSize.size2)));
        }
        if (show(ReceiptField.invoice)) {
          bytes.addAll(generator.text(transaction.invoice));
        }
        if (hasCustomerPhone)
          bytes.addAll(generator.text(transaction.customerPhone));
      }
    }

    if (show(ReceiptField.enteredAt) ||
        show(ReceiptField.estimatedFinish) ||
        show(ReceiptField.printedAt)) {
      beginSection();
      if (show(ReceiptField.enteredAt)) {
        bytes.addAll(generator.text(
            'Masuk: ${_dateTime.format(BusinessTime.wallTime(transaction.createdAt))} WIB'));
      }
      if (show(ReceiptField.estimatedFinish)) {
        final estimate = transaction.hasEstimatedFinish
            ? '${_dateTime.format(BusinessTime.wallTime(transaction.estimatedFinishAt))} WIB'
            : 'Tanpa estimasi';
        bytes.addAll(generator.text('Est. akhir: $estimate'));
      }
      if (show(ReceiptField.printedAt)) {
        bytes.addAll(generator.text(
            'Dicetak: ${_dateTime.format(BusinessTime.wallTime(printedAt ?? DateTime.now()))} WIB'));
      }
    }

    if (show(ReceiptField.services)) {
      beginSection();
      bytes.addAll(generator.text('RINCIAN LAYANAN',
          styles: const PosStyles(bold: true)));
      for (final line in transaction.serviceLines) {
        bytes.addAll(generator.text(line.name,
            styles: const PosStyles(bold: true, height: PosTextSize.size2)));
        bytes.addAll(generator.text(ReceiptText.serviceCalculation(
            quantity: line.quantity,
            unit: line.unit,
            unitPrice: line.unitPrice)));
        if (line.expressFee > 0) {
          bytes.addAll(generator
              .text('Express termasuk: ${_currency.format(line.expressFee)}'));
        }
        bytes.addAll(generator.row([
          PosColumn(text: 'Subtotal', width: 4),
          PosColumn(
              text: _currency.format(line.subtotal),
              width: 8,
              styles: const PosStyles(align: PosAlign.right)),
        ]));
        bytes.addAll(generator.text(line.estimatedFinishAt == null
            ? (line.hasKnownTiming
                ? 'Tanpa estimasi'
                : 'Estimasi tidak tersedia')
            : 'Est. ${_dateTime.format(BusinessTime.wallTime(line.estimatedFinishAt!))} WIB'));
        if (show(ReceiptField.serviceStatus)) {
          bytes.addAll(generator.text('Status: ${line.status.label}'));
        }
      }
    }

    final notes = transaction.notes?.trim() ?? '';
    if (show(ReceiptField.notes) && notes.isNotEmpty) {
      beginSection();
      bytes.addAll(
          generator.text('Catatan', styles: const PosStyles(bold: true)));
      bytes.addAll(generator.text(notes));
    }
    if ([
      ReceiptField.total,
      ReceiptField.paymentStatus,
      ReceiptField.paidAmount,
      ReceiptField.remainingPayment,
      ReceiptField.paymentMethod
    ].any(show)) {
      beginSection();
      if (show(ReceiptField.total))
        amountRow('Total', transaction.total, emphasis: true);
      if (show(ReceiptField.paymentStatus)) {
        bytes.addAll(generator.text(
            transaction.paymentStatus.label.toUpperCase(),
            styles: const PosStyles(align: PosAlign.right, bold: true)));
      }
      if (show(ReceiptField.paidAmount))
        amountRow('Dibayar', transaction.paidAmount);
      if (show(ReceiptField.remainingPayment)) {
        amountRow('Sisa',
            transaction.remainingPayment.clamp(0, transaction.total).toInt());
      }
      if (show(ReceiptField.paymentMethod)) {
        bytes.addAll(generator.row([
          PosColumn(text: 'Metode', width: 5),
          PosColumn(
              text: transaction.paymentMethod.label,
              width: 7,
              styles: const PosStyles(align: PosAlign.right)),
        ]));
      }
    }
    if (show(ReceiptField.footer)) {
      beginSection();
      bytes.addAll(generator.text(ReceiptText.thermalCollectionPaymentNote,
          styles: const PosStyles(align: PosAlign.center)));
      bytes.addAll(generator.text('Terima kasih.',
          styles: const PosStyles(align: PosAlign.center)));
    }
    // Clear the tear/cut edge without adding the five hidden lines from cut().
    // Reset double-height text so the three footer lines have consistent height.
    bytes.addAll(
        generator.setStyles(const PosStyles(fontType: PosFontType.fontA)));
    bytes.addAll(generator.feed(footerFeedLines));
    bytes.addAll([0x1d, 0x56, 0x00]);
    return bytes;
  }

  Future<bool> print(
    TransactionEntity transaction, {
    required String macAddress,
    String businessName = 'CLEAN FRESH LAUNDRY',
    String businessPhone = '',
    String paperSize = '58 mm',
    ReceiptPreferences receiptPreferences = ReceiptPreferences.defaults,
    ReceiptCopy receiptCopy = ReceiptCopy.customer,
  }) async {
    if (_isPrinting) {
      throw const PrinterException(
          'Proses cetak masih berjalan. Tunggu sebentar.');
    }
    _isPrinting = true;
    var readyToConnect = false;
    try {
      final printerAddress = macAddress.trim();
      if (!RegExp(r'^(?:[0-9A-Fa-f]{2}:){5}[0-9A-Fa-f]{2}$')
          .hasMatch(printerAddress)) {
        throw const PrinterException(
          'Printer belum dipilih atau alamat printer tidak valid. Pilih kembali printer di Pengaturan.',
        );
      }
      // Check immediately before connecting too, in case permission changed
      // since selection or printing is called outside the transaction screen.
      await _printerDeviceService.ensureReady();
      readyToConnect = true;
      final bytes = await buildReceipt(
        transaction,
        businessName: businessName,
        businessPhone: businessPhone,
        paperSize: paperSize,
        receiptPreferences: receiptPreferences,
        receiptCopy: receiptCopy,
      );

      // The plugin returns false when connect() is called while an old output
      // stream exists. Always close it first so a second receipt can connect.
      await PrintBluetoothThermal.disconnect;
      var connected = await PrintBluetoothThermal.connect(
          macPrinterAddress: printerAddress);
      if (!connected) {
        await Future<void>.delayed(const Duration(milliseconds: 350));
        await PrintBluetoothThermal.disconnect;
        connected = await PrintBluetoothThermal.connect(
            macPrinterAddress: printerAddress);
      }
      if (!connected) return false;

      return await PrintBluetoothThermal.writeBytes(bytes);
    } on PrinterException {
      rethrow;
    } catch (error) {
      throw PrinterException('Gagal berkomunikasi dengan printer: $error');
    } finally {
      // Do not leave the plugin's stream open: it blocks the next connect().
      if (readyToConnect) {
        try {
          await PrintBluetoothThermal.disconnect;
        } catch (_) {
          // The next print will perform a clean disconnect/reconnect anyway.
        }
      }
      _isPrinting = false;
    }
  }
}
