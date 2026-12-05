import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:laundry_management_system/core/constants/storage_keys.dart';
import 'package:laundry_management_system/features/auth/data/models/user_model.dart';
import 'package:laundry_management_system/features/auth/domain/entities/user_entity.dart';
import 'package:laundry_management_system/features/auth/presentation/providers/auth_providers.dart';
import 'package:laundry_management_system/features/printing/domain/entities/receipt_preferences.dart';
import 'package:laundry_management_system/features/settings/data/datasources/settings_remote_datasource.dart';
import 'package:laundry_management_system/features/settings/data/repositories/local_settings_repository.dart';
import 'package:laundry_management_system/features/settings/domain/entities/laundry_settings.dart';
import 'package:laundry_management_system/features/settings/presentation/providers/settings_providers.dart';
import 'package:laundry_management_system/features/settings/presentation/screens/print_settings_screen.dart';
import 'package:laundry_management_system/features/settings/presentation/screens/settings_screen.dart';
import 'package:laundry_management_system/shared/enums/user_role.dart';

const _business = LaundrySettings(
    businessName: 'Outlet server',
    phone: '081111111111',
    address: 'Alamat server',
    paperSize: '58 mm');

class _Remote extends SettingsRemoteDataSource {
  int saves = 0;
  @override
  Future<LaundrySettings> getSettings() async => _business;
  @override
  Future<LaundrySettings> saveSettings(LaundrySettings settings) async {
    saves++;
    return settings;
  }

  @override
  Future<Uint8List> downloadBackup() async => Uint8List(0);
  @override
  Future<void> restoreBackup(Map<String, dynamic> backup) async {}
}

UserEntity _user(UserRole role) => UserEntity(
    id: role == UserRole.owner ? 'owner-a' : 'kasir-a',
    name: 'Akun uji',
    username: 'fixture',
    role: role,
    ownerId: 'owner-a',
    isActive: true,
    createdAt: DateTime(2026));

class _Session extends SessionNotifier {
  _Session(this.role);
  final UserRole role;
  @override
  Future<UserEntity?> build() async => _user(role);
}

class _Repository extends LocalSettingsRepository {
  _Repository(super.preferences);
  bool fail = false;
  Completer<void>? pending;
  @override
  Future<void> saveDeviceSettings(LaundrySettings value,
      {String? ownerId}) async {
    if (fail) throw StateError('Simulasi gagal simpan');
    if (pending != null) await pending!.future;
    await super.saveDeviceSettings(value, ownerId: ownerId);
  }
}

Widget _app(SharedPreferences preferences, _Remote remote,
        {UserRole role = UserRole.owner,
        LocalSettingsRepository? repository,
        bool mainSettings = false}) =>
    ProviderScope(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(preferences),
          sessionProvider.overrideWith(() => _Session(role)),
          currentOperationalOwnerScopeIdProvider.overrideWithValue('owner-a'),
          settingsRemoteDataSourceProvider.overrideWithValue(remote),
          if (repository != null)
            settingsRepositoryProvider.overrideWithValue(repository),
          currentProfileProvider
              .overrideWith((ref) async => UserModel.fromEntity(_user(role))),
          accountPasswordMinLengthProvider.overrideWith((ref) async => 12),
        ],
        child: MaterialApp(
            home: mainSettings
                ? const SettingsScreen()
                : Builder(
                    builder: (context) => Scaffold(
                        body: TextButton(
                            onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                    builder: (_) =>
                                        const PrintSettingsScreen())),
                            child: const Text('Buka pencetakan'))))));

Future<void> _open(WidgetTester tester) async {
  await tester.tap(find.text('Buka pencetakan'));
  await tester.pumpAndSettle();
}

Future<void> _toggle(WidgetTester tester, ReceiptField field) async {
  final target = find.byKey(ValueKey('receipt-field-${field.name}'));
  await tester.scrollUntilVisible(target.hitTestable(), 140,
      scrollable: find.byType(Scrollable).first);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('default content matches requested receipt and survives JSON round trip',
      () {
    expect(ReceiptPreferences.defaults.fields, {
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
    final selected = ReceiptPreferences.defaults
        .withField(ReceiptField.qr, false)
        .withField(ReceiptField.remainingPayment, true);
    expect(ReceiptPreferences.fromJson(selected.toJson()), selected);
    expect(ReceiptPreferences.defaults.includes(ReceiptField.qr), isTrue);
    expect(() => selected.fields.clear(), throwsUnsupportedError);
  });

  test('receipt choices persist per owner without changing business drafts',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final repository = LocalSettingsRepository(preferences);
    await repository.save(_business, ownerId: 'owner-a');
    final choices =
        ReceiptPreferences.defaults.withField(ReceiptField.footer, true);
    await repository.saveDeviceSettings(
        _business.copyWith(
            businessName: 'Draf',
            paperSize: '80 mm',
            defaultPrinter: 'AA:BB',
            receiptPreferences: choices),
        ownerId: 'owner-a');
    final recreated = LocalSettingsRepository(preferences);
    expect(recreated.load(ownerId: 'owner-a').receiptPreferences, choices);
    expect(recreated.load(ownerId: 'owner-a').businessName, 'Outlet server');
    expect(recreated.load(ownerId: 'owner-b').receiptPreferences,
        ReceiptPreferences.defaults);
    expect(recreated.load(ownerId: 'owner-b').paperSize, '80 mm');
    expect(recreated.load(ownerId: 'owner-b').defaultPrinter, 'AA:BB');
  });

  test(
      'adding item tag preferences preserves existing customer choices and owner boundaries',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final customer = ReceiptPreferences.defaults
        .withField(ReceiptField.remainingPayment, true);
    await preferences.setString('${StorageKeys.receiptPreferences}.owner-a',
        '{"fields":{"remainingPayment":true}}');
    final repository = LocalSettingsRepository(preferences);
    final previous = repository.load(ownerId: 'owner-a');
    expect(previous.receiptPreferences, customer);
    expect(previous.itemReceiptPreferences, ReceiptPreferences.defaults);
    final item = ReceiptPreferences(
        fields: {ReceiptField.invoice, ReceiptField.customerName});
    await repository.saveDeviceSettings(
        previous.copyWith(itemReceiptPreferences: item),
        ownerId: 'owner-a');
    final restored =
        LocalSettingsRepository(preferences).load(ownerId: 'owner-a');
    expect(restored.preferencesFor(ReceiptCopy.customer), customer);
    expect(restored.preferencesFor(ReceiptCopy.itemTag), item);
    expect(repository.load(ownerId: 'owner-b').itemReceiptPreferences,
        ReceiptPreferences.defaults);
  });

  test('malformed, missing or empty receipt preferences safely use defaults',
      () async {
    final preferences = await SharedPreferences.getInstance();
    final key = '${StorageKeys.receiptPreferences}.owner-a';
    final repository = LocalSettingsRepository(preferences);
    expect(repository.load(ownerId: 'owner-a').receiptPreferences,
        ReceiptPreferences.defaults);
    for (final value in ['{broken', '[]', '{"fields":{"qr":"false"}}']) {
      await preferences.setString(key, value);
      expect(repository.load(ownerId: 'owner-a').receiptPreferences,
          ReceiptPreferences.defaults);
    }
    await preferences.setBool(key, false);
    expect(repository.load(ownerId: 'owner-a').receiptPreferences,
        ReceiptPreferences.defaults);
    final empty = ReceiptPreferences(fields: const []);
    expect(empty.hasPrintableContent, isFalse);
    expect(ReceiptPreferences.fromJson(empty.toJson()),
        ReceiptPreferences.defaults);
    await expectLater(
        repository.saveDeviceSettings(
            _business.copyWith(receiptPreferences: empty),
            ownerId: 'owner-a'),
        throwsArgumentError);
  });

  for (final role in [UserRole.owner, UserRole.kasir]) {
    testWidgets('pencil opens dedicated printing settings for ${role.name}',
        (tester) async {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final preferences = await SharedPreferences.getInstance();
      await tester.pumpWidget(
          _app(preferences, _Remote(), role: role, mainSettings: true));
      await tester.pumpAndSettle();
      final edit = find.byTooltip('Atur pencetakan bon');
      await tester.scrollUntilVisible(edit.hitTestable(), 180,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      expect(find.byType(PrintSettingsScreen), findsOneWidget);
      expect(find.text('Thermal Bluetooth (ESC/POS)'), findsOneWidget);
      expect(find.text('100 mm'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('save persists selections and paper after scope recreation',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    final remote = _Remote();
    await tester.pumpWidget(_app(preferences, remote));
    await tester.pumpAndSettle();
    await _open(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, '80 mm'));
    await tester.pumpAndSettle();
    await _toggle(tester, ReceiptField.qr);
    await tester.scrollUntilVisible(
        find.text('Informasi tambahan').hitTestable(), 140,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Informasi tambahan'));
    await tester.pumpAndSettle();
    await _toggle(tester, ReceiptField.paidAmount);
    await tester.tap(find.text('Simpan pengaturan'));
    await tester.pumpAndSettle();
    expect(find.byType(PrintSettingsScreen), findsNothing);
    expect(find.text('Pengaturan pencetakan tersimpan.'), findsOneWidget);
    final saved = LocalSettingsRepository(preferences).load(ownerId: 'owner-a');
    expect(saved.paperSize, '80 mm');
    expect(saved.receiptPreferences.includes(ReceiptField.qr), isFalse);
    expect(saved.receiptPreferences.includes(ReceiptField.paidAmount), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await tester.pumpWidget(_app(preferences, remote));
    await tester.pumpAndSettle();
    await _open(tester);
    expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '80 mm'))
            .selected,
        isTrue);
    expect(
        tester
            .widget<CheckboxListTile>(
                find.byKey(const ValueKey('receipt-field-qr')))
            .value,
        isFalse);
    expect(remote.saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'device Back confirms a changed draft and discard leaves storage intact',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(preferences, _Remote()));
    await tester.pumpAndSettle();
    await _open(tester);
    await _toggle(tester, ReceiptField.qr);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Batalkan perubahan?'), findsOneWidget);
    await tester.tap(find.text('Lanjut mengisi'));
    await tester.pumpAndSettle();
    expect(find.byType(PrintSettingsScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ya, batalkan'));
    await tester.pumpAndSettle();
    expect(find.byType(PrintSettingsScreen), findsNothing);
    expect(
        LocalSettingsRepository(preferences)
            .load(ownerId: 'owner-a')
            .receiptPreferences,
        ReceiptPreferences.defaults);
    expect(tester.takeException(), isNull);
  });

  testWidgets('failed save keeps draft and shows failure instead of success',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    final repository = _Repository(preferences);
    final remote = _Remote();
    await tester.pumpWidget(_app(preferences, remote, repository: repository));
    await tester.pumpAndSettle();
    await _open(tester);
    await _toggle(tester, ReceiptField.qr);
    repository.fail = true;
    await tester.tap(find.text('Simpan pengaturan'));
    await tester.pumpAndSettle();
    expect(find.text('Pengaturan gagal disimpan. Coba lagi.'), findsOneWidget);
    expect(find.byType(PrintSettingsScreen), findsOneWidget);
    expect(
        tester
            .widget<CheckboxListTile>(
                find.byKey(const ValueKey('receipt-field-qr')))
            .value,
        isFalse);
    expect(remote.saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Back is blocked while preferences are being saved',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    final repository = _Repository(preferences);
    await tester
        .pumpWidget(_app(preferences, _Remote(), repository: repository));
    await tester.pumpAndSettle();
    await _open(tester);
    await _toggle(tester, ReceiptField.qr);
    repository.pending = Completer<void>();
    await tester.tap(find.text('Simpan pengaturan'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(PrintSettingsScreen), findsOneWidget);
    expect(find.text('Menyimpan...'), findsOneWidget);
    repository.pending!.complete();
    await tester.pumpAndSettle();
    expect(find.byType(PrintSettingsScreen), findsNothing);
    expect(
        repository
            .load(ownerId: 'owner-a')
            .receiptPreferences
            .includes(ReceiptField.qr),
        isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('restoring default content preserves the chosen paper size',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await LocalSettingsRepository(preferences).save(
        _business.copyWith(
            paperSize: '80 mm', receiptPreferences: ReceiptPreferences.all),
        ownerId: 'owner-a');
    await tester.pumpWidget(_app(preferences, _Remote()));
    await tester.pumpAndSettle();
    await _open(tester);
    await tester.tap(find.byTooltip('Gunakan isi default'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan pengaturan'));
    await tester.pumpAndSettle();
    final restored =
        LocalSettingsRepository(preferences).load(ownerId: 'owner-a');
    expect(restored.receiptPreferences, ReceiptPreferences.defaults);
    expect(restored.paperSize, '80 mm');
    expect(tester.takeException(), isNull);
  });

  testWidgets('an empty receipt cannot be saved', (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(preferences, _Remote()));
    await tester.pumpAndSettle();
    await _open(tester);
    for (final field in ReceiptPreferences.defaults.fields) {
      await _toggle(tester, field);
    }
    await tester.tap(find.text('Simpan pengaturan'));
    await tester.pumpAndSettle();
    expect(
        find.text('Pilih minimal satu informasi utama bon.'), findsOneWidget);
    expect(find.byType(PrintSettingsScreen), findsOneWidget);
    expect(
        LocalSettingsRepository(preferences)
            .load(ownerId: 'owner-a')
            .receiptPreferences,
        ReceiptPreferences.defaults);
    expect(tester.takeException(), isNull);
  });

  testWidgets('customer and cashier tabs keep separate drafts and persist both',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    final remote = _Remote();
    await tester.pumpWidget(_app(preferences, remote));
    await tester.pumpAndSettle();
    await _open(tester);
    await _toggle(tester, ReceiptField.qr);
    await tester.tap(find.text('Kasir'));
    await tester.pumpAndSettle();
    expect(find.text('Penanda Barang'), findsOneWidget);
    expect(
        tester
            .widget<CheckboxListTile>(
                find.byKey(const ValueKey('receipt-field-qr')))
            .value,
        isTrue);
    await _toggle(tester, ReceiptField.customerName);
    await tester.tap(find.text('Pelanggan'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CheckboxListTile>(
                find.byKey(const ValueKey('receipt-field-qr')))
            .value,
        isFalse);
    await tester.tap(find.text('Simpan pengaturan'));
    await tester.pumpAndSettle();
    final saved = LocalSettingsRepository(preferences).load(ownerId: 'owner-a');
    expect(saved.receiptPreferences.includes(ReceiptField.qr), isFalse);
    expect(
        saved.receiptPreferences.includes(ReceiptField.customerName), isTrue);
    expect(saved.itemReceiptPreferences.includes(ReceiptField.qr), isTrue);
    expect(saved.itemReceiptPreferences.includes(ReceiptField.customerName),
        isFalse);
    expect(remote.saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'default reset affects only selected receipt and Back detects another tab draft',
      (tester) async {
    final preferences = await SharedPreferences.getInstance();
    await tester.pumpWidget(_app(preferences, _Remote()));
    await tester.pumpAndSettle();
    await _open(tester);
    await _toggle(tester, ReceiptField.qr);
    await tester.tap(find.text('Kasir'));
    await tester.pumpAndSettle();
    await _toggle(tester, ReceiptField.customerName);
    await tester.tap(find.byTooltip('Gunakan isi default'));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<CheckboxListTile>(
                find.byKey(const ValueKey('receipt-field-customerName')))
            .value,
        isTrue);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Batalkan perubahan?'), findsOneWidget);
    await tester.tap(find.text('Ya, batalkan'));
    await tester.pumpAndSettle();
    final restored =
        LocalSettingsRepository(preferences).load(ownerId: 'owner-a');
    expect(restored.receiptPreferences, ReceiptPreferences.defaults);
    expect(restored.itemReceiptPreferences, ReceiptPreferences.defaults);
    expect(tester.takeException(), isNull);
  });
}
