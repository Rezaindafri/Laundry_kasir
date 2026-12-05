import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:esc_pos_utils_plus/esc_pos_utils_plus.dart';
import 'package:flutter/painting.dart';
import 'package:image/image.dart' as img;
import 'package:qr_flutter/qr_flutter.dart';

/// Keeps the QR/customer header rasterized, but uses the broadly supported
/// ESC * bit-image command instead of the obsolete GS v 0 raster command.
Future<List<int>> buildThermalReceiptHeader({
  required Generator generator,
  required String invoice,
  required String customerName,
  required String customerPhone,
  required int width,
  bool showInvoice = true,
}) async {
  final qrLimit = width == 384 ? 168.0 : 240.0;
  final validated = QrValidator.validate(
    data: invoice,
    version: QrVersions.auto,
    errorCorrectionLevel: QrErrorCorrectLevel.M,
  );
  final qr = validated.qrCode;
  if (qr == null) throw StateError('Kode QR struk tidak valid.');

  final moduleDots = math.max(4, (qrLimit / qr.moduleCount).floor());
  final qrSize = (moduleDots * qr.moduleCount).toDouble();
  final quiet = (moduleDots * 4).toDouble();
  final textX = qrSize + quiet * 2 + 12;
  if (textX >= width - 24) {
    throw StateError('Kode QR terlalu panjang untuk struk.');
  }
  final textWidth = width - textX - 4;
  final invoiceStyle = TextStyle(
    fontSize: width == 384 ? 20 : 24,
    fontFamily: 'monospace',
    fontWeight: FontWeight.normal,
  );
  final code = TextPainter(
    text: TextSpan(text: invoice, style: invoiceStyle),
    textDirection: TextDirection.ltr,
  )..layout();
  final separator = invoice.lastIndexOf('-');
  final displayedInvoice = code.width > textWidth && separator > 0
      ? '${invoice.substring(0, separator + 1)}\n${invoice.substring(separator + 1)}'
      : invoice;
  code.dispose();

  final phone = TextPainter(
    text: TextSpan(
      text: customerPhone.trim(),
      style: TextStyle(
        color: const Color(0xFF000000),
        fontSize: width == 384 ? 24 : 30,
        fontFamily: 'monospace',
        height: 1.2,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: width.toDouble());
  final phoneBesideQr = phone.width <= textWidth;
  final text = TextPainter(
    text: TextSpan(
      style: TextStyle(
        color: const Color(0xFF000000),
        fontSize: width == 384 ? 30 : 34,
        fontFamily: 'monospace',
        height: 1.2,
      ),
      children: [
        TextSpan(
          text: customerName,
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        if (showInvoice)
          TextSpan(
            text: '${customerName.isEmpty ? '' : '\n'}$displayedInvoice',
            style: invoiceStyle,
          ),
        if (customerPhone.trim().isNotEmpty && phoneBesideQr)
          TextSpan(
            text:
                '${customerName.isEmpty && !showInvoice ? '' : '\n'}${customerPhone.trim()}',
            style: TextStyle(fontSize: width == 384 ? 24 : 30),
          ),
      ],
    ),
    textDirection: TextDirection.ltr,
  )..layout(maxWidth: textWidth);
  final headerHeight = math.max(qrSize + quiet * 2, text.height + 4).ceil();
  final height =
      headerHeight + (phoneBesideQr ? 0 : (phone.height + 4).ceil());
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..drawRect(
      Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF),
    );
  canvas.save();
  canvas.translate(
    customerName.isEmpty && customerPhone.trim().isEmpty && !showInvoice
        ? (width - qrSize) / 2
        : quiet,
    quiet,
  );
  QrPainter.withQr(
    qr: qr,
    gapless: true,
    eyeStyle: const QrEyeStyle(
      eyeShape: QrEyeShape.square,
      color: Color(0xFF000000),
    ),
    dataModuleStyle: const QrDataModuleStyle(
      dataModuleShape: QrDataModuleShape.square,
      color: Color(0xFF000000),
    ),
  ).paint(canvas, Size.square(qrSize));
  canvas.restore();
  text.paint(canvas, Offset(textX, (headerHeight - text.height) / 2));
  if (!phoneBesideQr) {
    phone.paint(canvas, Offset(0, (headerHeight + 4).toDouble()));
  }
  phone.dispose();
  text.dispose();

  final picture = recorder.endRecording();
  late final ui.Image image;
  try {
    image = await picture.toImage(width, height);
  } finally {
    picture.dispose();
  }
  try {
    final rgba = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (rgba == null) throw StateError('Header struk gagal dibuat.');
    final bitmap = img.Image.fromBytes(
      width: width,
      height: height,
      bytes: rgba.buffer,
      bytesOffset: rgba.offsetInBytes,
      numChannels: 4,
    );
    return generator.image(bitmap, align: PosAlign.left);
  } finally {
    image.dispose();
  }
}
