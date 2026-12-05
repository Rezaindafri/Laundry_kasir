import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../../../../core/constants/storage_keys.dart';
import '../../domain/entities/laundry_settings.dart';
import '../../../printing/domain/entities/receipt_preferences.dart';

class LocalSettingsRepository {
  final SharedPreferences preferences;
  const LocalSettingsRepository(this.preferences);
  static const _name = 'settings_laundry_name';
  static const _phone = 'settings_laundry_phone';
  static const _address = 'settings_laundry_address';
  static const _paper = 'settings_paper_size';
  static const _printer = 'settings_default_printer';
  static const _printerName = StorageKeys.defaultPrinterName;
  String _businessKey(String key, String? ownerId) =>
      ownerId == null || ownerId.isEmpty ? key : '$key.$ownerId';

  LaundrySettings load({String? ownerId}) => LaundrySettings(
        businessName: preferences.getString(_businessKey(_name, ownerId)) ??
            'Clean Fresh Laundry',
        phone: preferences.getString(_businessKey(_phone, ownerId)) ?? '',
        address: preferences.getString(_businessKey(_address, ownerId)) ?? '',
        paperSize: preferences.getString(_paper) ?? '58 mm',
        defaultPrinter: preferences.getString(_printer),
        defaultPrinterName: preferences.getString(_printerName),
        receiptPreferences:
            _loadReceiptPreferences(StorageKeys.receiptPreferences, ownerId),
        itemReceiptPreferences: _loadReceiptPreferences(
            StorageKeys.itemReceiptPreferences, ownerId),
      );

  ReceiptPreferences _loadReceiptPreferences(String key, String? ownerId) {
    final value = preferences.get(_businessKey(key, ownerId));
    if (value is! String) return ReceiptPreferences.defaults;
    try {
      return ReceiptPreferences.fromJson(jsonDecode(value));
    } on FormatException {
      return ReceiptPreferences.defaults;
    }
  }

  Future<void> save(LaundrySettings value, {String? ownerId}) async {
    await preferences.setString(
        _businessKey(_name, ownerId), value.businessName);
    await preferences.setString(_businessKey(_phone, ownerId), value.phone);
    await preferences.setString(_businessKey(_address, ownerId), value.address);
    await saveDeviceSettings(value, ownerId: ownerId);
  }

  /// Printer and paper belong to this installation, not to an owner or server.
  /// Saving a printer must not commit an unfinished business-settings form.
  Future<void> saveDeviceSettings(LaundrySettings value,
      {String? ownerId}) async {
    if (!value.receiptPreferences.hasPrintableContent ||
        !value.itemReceiptPreferences.hasPrintableContent) {
      throw ArgumentError('Pilih minimal satu informasi utama bon.');
    }
    final receiptSaved = await preferences.setString(
        _businessKey(StorageKeys.receiptPreferences, ownerId),
        jsonEncode(value.receiptPreferences.toJson()));
    if (!receiptSaved) throw StateError('Pengaturan bon gagal disimpan.');
    if (!await preferences.setString(
        _businessKey(StorageKeys.itemReceiptPreferences, ownerId),
        jsonEncode(value.itemReceiptPreferences.toJson()))) {
      throw StateError('Pengaturan penanda barang gagal disimpan.');
    }
    if (!await preferences.setString(_paper, value.paperSize)) {
      throw StateError('Ukuran kertas gagal disimpan.');
    }
    if (value.defaultPrinter == null || value.defaultPrinter!.isEmpty) {
      await preferences.remove(_printer);
      await preferences.remove(_printerName);
    } else {
      await preferences.setString(_printer, value.defaultPrinter!);
      if (value.defaultPrinterName == null ||
          value.defaultPrinterName!.isEmpty) {
        await preferences.remove(_printerName);
      } else {
        await preferences.setString(_printerName, value.defaultPrinterName!);
      }
    }
  }
}
