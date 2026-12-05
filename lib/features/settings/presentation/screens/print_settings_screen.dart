import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/widgets/navigation_write_guard.dart';
import '../../../../core/widgets/top_notice.dart';
import '../../../../core/widgets/unsaved_changes_guard.dart';
import '../../../printing/domain/entities/receipt_preferences.dart';
import '../../domain/entities/laundry_settings.dart';
import '../providers/settings_providers.dart';

class PrintSettingsScreen extends ConsumerWidget {
  const PrintSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(laundrySettingsProvider).when(
            data: (value) => _PrintSettingsForm(value: value),
            loading: () => Scaffold(
                appBar: AppBar(title: const Text('Pengaturan Pencetakan')),
                body: const Center(child: CircularProgressIndicator())),
            error: (_, __) => Scaffold(
                appBar: AppBar(title: const Text('Pengaturan Pencetakan')),
                body: Center(
                    child: TextButton(
                        onPressed: () =>
                            ref.invalidate(laundrySettingsProvider),
                        child: const Text('Coba lagi')))),
          );
}

class _PrintSettingsForm extends ConsumerStatefulWidget {
  const _PrintSettingsForm({required this.value});
  final LaundrySettings value;

  @override
  ConsumerState<_PrintSettingsForm> createState() => _PrintSettingsFormState();
}

class _PrintSettingsFormState extends ConsumerState<_PrintSettingsForm> {
  late final String _initialPaper = widget.value.paperSize;
  late final ReceiptPreferences _initialReceipt =
      widget.value.receiptPreferences;
  late final ReceiptPreferences _initialItemReceipt =
      widget.value.itemReceiptPreferences;
  late String _paper = _initialPaper == '80 mm' ? '80 mm' : '58 mm';
  late ReceiptPreferences _customerReceipt = _initialReceipt;
  late ReceiptPreferences _itemReceipt = _initialItemReceipt;
  ReceiptCopy _copy = ReceiptCopy.customer;
  bool _saving = false;

  ReceiptPreferences get _receipt =>
      _copy == ReceiptCopy.customer ? _customerReceipt : _itemReceipt;
  set _receipt(ReceiptPreferences value) {
    if (_copy == ReceiptCopy.customer) {
      _customerReceipt = value;
    } else {
      _itemReceipt = value;
    }
  }

  bool get _hasChanges =>
      _paper != _initialPaper ||
      _customerReceipt != _initialReceipt ||
      _itemReceipt != _initialItemReceipt;

  Future<void> _save() async {
    if (_saving) return;
    final invalid = !_customerReceipt.hasPrintableContent
        ? ReceiptCopy.customer
        : !_itemReceipt.hasPrintableContent
            ? ReceiptCopy.itemTag
            : null;
    if (invalid != null) {
      setState(() => _copy = invalid);
      TopNotice.of(context).showTopNotice(const SnackBar(
          content: Text('Pilih minimal satu informasi utama bon.')));
      return;
    }
    setState(() => _saving = true);
    try {
      final current =
          ref.read(laundrySettingsProvider).valueOrNull ?? widget.value;
      await withNavigationWriteLock(
          ref,
          () => ref.read(laundrySettingsProvider.notifier).saveDeviceSettings(
              current.copyWith(
                  paperSize: _paper,
                  receiptPreferences: _customerReceipt,
                  itemReceiptPreferences: _itemReceipt)));
      if (!mounted) return;
      TopNotice.of(context).showTopNotice(
          const SnackBar(content: Text('Pengaturan pencetakan tersimpan.')));
      Navigator.of(context).pop();
    } catch (_) {
      if (mounted) {
        TopNotice.of(context).showTopNotice(const SnackBar(
            content: Text('Pengaturan gagal disimpan. Coba lagi.')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _fields(Iterable<ReceiptField> fields) => LayoutBuilder(
        builder: (context, constraints) {
          final columns = constraints.maxWidth >= 280 ? 2 : 1;
          return Wrap(
            spacing: 8,
            children: [
              for (final field in fields)
                SizedBox(
                  width: (constraints.maxWidth - (columns - 1) * 8) / columns,
                  height: 76,
                  child: CheckboxListTile(
                    key: ValueKey('receipt-field-${field.name}'),
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                    title: Text(_labels[field]!),
                    value: _receipt.includes(field),
                    onChanged: _saving ||
                            (field == ReceiptField.serviceStatus &&
                                !_receipt.includes(ReceiptField.services))
                        ? null
                        : (enabled) => setState(() =>
                            _receipt = _receipt.withField(field, enabled!)),
                  ),
                ),
            ],
          );
        },
      );

  @override
  Widget build(BuildContext context) => NavigationWriteGuard(
        child: UnsavedChangesGuard(
          hasUnsavedChanges: () => _hasChanges,
          child: Scaffold(
            appBar: AppBar(
              title: const Text('Pengaturan Pencetakan'),
              actions: [
                IconButton(
                    tooltip: 'Gunakan isi default',
                    icon: const Icon(Icons.restore_rounded),
                    onPressed: _saving
                        ? null
                        : () => setState(
                            () => _receipt = ReceiptPreferences.defaults))
              ],
            ),
            body: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: SegmentedButton<ReceiptCopy>(
                  segments: const [
                    ButtonSegment(
                        value: ReceiptCopy.customer,
                        icon: Icon(Icons.person_outline),
                        label: Text('Pelanggan')),
                    ButtonSegment(
                        value: ReceiptCopy.itemTag,
                        icon: Icon(Icons.sell_outlined),
                        label: Text('Kasir')),
                  ],
                  selected: {_copy},
                  onSelectionChanged: _saving
                      ? null
                      : (selection) => setState(() => _copy = selection.first),
                ),
              ),
              Expanded(
                  child: ListView(
                key: ValueKey(_copy),
                padding: const EdgeInsets.all(16),
                children: [
                  Text(_copy.printLabel,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 12),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const ListTile(
                                  contentPadding: EdgeInsets.zero,
                                  leading: Icon(Icons.bluetooth_rounded),
                                  title: Text('Jenis printer'),
                                  subtitle: Text('Thermal Bluetooth (ESC/POS)'),
                                ),
                                Text(widget.value.defaultPrinterName ??
                                    (widget.value.defaultPrinter == null
                                        ? 'Printer belum dipilih'
                                        : 'Printer tersimpan')),
                                const SizedBox(height: 16),
                                Text('Ukuran kertas',
                                    style:
                                        Theme.of(context).textTheme.titleSmall),
                                const SizedBox(height: 8),
                                Wrap(spacing: 12, children: [
                                  for (final paper in ['58 mm', '80 mm'])
                                    ChoiceChip(
                                      label: Text(paper),
                                      selected: _paper == paper,
                                      onSelected: _saving
                                          ? null
                                          : (_) =>
                                              setState(() => _paper = paper),
                                    ),
                                ]),
                              ]))),
                  const SizedBox(height: 16),
                  Text('Informasi bon',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Card(
                      child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          child: _fields(ReceiptPreferences.defaults.fields))),
                  const SizedBox(height: 12),
                  Card(
                      child: ExpansionTile(
                          title: const Text('Informasi tambahan'),
                          childrenPadding:
                              const EdgeInsets.symmetric(horizontal: 12),
                          children: [
                        _fields(ReceiptField.values.where((field) =>
                            !ReceiptPreferences.defaults.includes(field)))
                      ])),
                  const SizedBox(height: 12),
                  const Text('Tersimpan di perangkat ini.'),
                ],
              )),
            ]),
            bottomNavigationBar: SafeArea(
              minimum: const EdgeInsets.all(16),
              child: FilledButton(
                onPressed: _saving ? null : _save,
                child: Text(_saving ? 'Menyimpan...' : 'Simpan pengaturan'),
              ),
            ),
          ),
        ),
      );
}

const _labels = {
  ReceiptField.outlet: 'Nama outlet',
  ReceiptField.qr: 'Kode QR',
  ReceiptField.customerName: 'Nama pelanggan',
  ReceiptField.invoice: 'Nomor transaksi',
  ReceiptField.enteredAt: 'Waktu masuk',
  ReceiptField.estimatedFinish: 'Estimasi akhir',
  ReceiptField.services: 'Detail layanan',
  ReceiptField.total: 'Total tagihan',
  ReceiptField.paymentStatus: 'Status pembayaran',
  ReceiptField.outletPhone: 'Telepon outlet',
  ReceiptField.customerPhone: 'Telepon pelanggan',
  ReceiptField.printedAt: 'Waktu cetak',
  ReceiptField.serviceStatus: 'Status layanan',
  ReceiptField.notes: 'Catatan transaksi',
  ReceiptField.paidAmount: 'Sudah dibayar',
  ReceiptField.remainingPayment: 'Sisa tagihan',
  ReceiptField.paymentMethod: 'Metode pembayaran',
  ReceiptField.footer: 'Pesan penutup',
};
