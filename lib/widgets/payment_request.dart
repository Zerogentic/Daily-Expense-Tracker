import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../format.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';

final _upiId = RegExp(r'^[a-zA-Z0-9.\-_]{2,}@[a-zA-Z]{2,}$');

/// Asks for (or edits) the user's UPI ID. Returns true when one is saved.
Future<bool> editMyUpi(BuildContext context) async {
  final state = AppScope.read(context);
  final id = TextEditingController(text: state.myUpi);
  final name = TextEditingController(text: state.myUpiName);
  String? error;
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: const Text('Your UPI ID'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Friends pay you back to this ID. It stays on your phone and only goes into requests you send.',
                  style: TextStyle(color: AppColors.muted, height: 1.4)),
              const SizedBox(height: 14),
              TextField(
                controller: id,
                autofocus: true,
                keyboardType: TextInputType.emailAddress,
                decoration: fieldDecoration('UPI ID', hint: 'e.g. rajesh@okhdfcbank').copyWith(errorText: error),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: name,
                textCapitalization: TextCapitalization.words,
                decoration: fieldDecoration('Your name (optional)', hint: 'Shown in their UPI app'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (!_upiId.hasMatch(id.text.trim())) {
                setDialog(() => error = 'Looks like name@bank, e.g. rajesh@okhdfcbank');
                return;
              }
              Navigator.pop(ctx, true);
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
  if (saved != true) return false;
  await state.setMyUpi(id.text.trim(), name.text.trim());
  return true;
}

/// Shows a UPI QR code for what [person] owes (or [amount] for one expense)
/// that they can scan, with a button to send it on WhatsApp or SMS.
Future<void> requestPayment(BuildContext context, Person person, {double? amount, String? forWhat}) async {
  final state = AppScope.read(context);
  if (state.myUpi.isEmpty) {
    final ok = await editMyUpi(context);
    if (!ok || !context.mounted) return;
  }
  final owed = amount ?? state.balanceOf(person);
  if (owed <= 0.005) return;
  final link = state.upiLink(owed, forWhat == null ? 'Split settle-up' : 'Split: $forWhat');
  final messenger = ScaffoldMessenger.of(context);

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Ask ${person.name} to pay',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(ctx),
                  icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                ),
              ],
            ),
            if (forWhat != null)
              Text('Their share for $forWhat', style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 8),
            Center(
              child: Text(money(owed),
                  style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: AppColors.receive)),
            ),
            const SizedBox(height: 14),
            Center(
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                child: QrImageView(data: link, version: QrVersions.auto, size: 220, backgroundColor: Colors.white),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Scan with any UPI app to pay ${state.myUpiName.isEmpty ? state.myUpi : '${state.myUpiName} (${state.myUpi})'}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
              onPressed: () async {
                await _shareRequest(state, person, owed, link, forWhat);
              },
              icon: const Icon(Icons.send_rounded),
              label: const Text('Send request (WhatsApp, SMS…)'),
            ),
            TextButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: state.myUpi));
                messenger.showSnackBar(const SnackBar(content: Text('UPI ID copied.')));
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: Text('Copy ${state.myUpi}'),
            ),
          ],
        ),
      ),
    ),
  );
}

/// From a split expense: request one friend's share, or pick which friend.
Future<void> requestFromSplit(BuildContext context, Txn txn) async {
  final state = AppScope.read(context);
  final splits = state.ledgerFor(txn).where((e) => e.kind == LedgerKind.split).toList();
  if (splits.isEmpty) return;
  if (splits.length == 1) {
    final p = state.personById(splits.single.personId);
    if (p != null) await requestPayment(context, p, amount: splits.single.amount, forWhat: txn.title);
    return;
  }
  final picked = await showModalBottomSheet<LedgerEntry>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Who should pay?',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
          ),
          for (final e in splits)
            ListTile(
              title: Text(state.personById(e.personId)?.name ?? ''),
              trailing: Text(money(e.amount),
                  style: const TextStyle(fontWeight: FontWeight.w700, color: AppColors.receive)),
              onTap: () => Navigator.pop(ctx, e),
            ),
          const SizedBox(height: 12),
        ],
      ),
    ),
  );
  if (picked == null || !context.mounted) return;
  final p = state.personById(picked.personId);
  if (p != null) await requestPayment(context, p, amount: picked.amount, forWhat: txn.title);
}

Future<void> _shareRequest(AppState state, Person person, double amount, String link, String? forWhat) async {
  final text = state.requestText(person, amount: amount, forWhat: forWhat);
  try {
    final png = await _qrPng(link);
    final dir = await getTemporaryDirectory();
    final file = File('${dir.path}/upi-request-${person.id}.png');
    await file.writeAsBytes(png, flush: true);
    await Share.shareXFiles([XFile(file.path, mimeType: 'image/png')], text: text);
  } catch (_) {
    await Share.share(text); // still send the message if the picture can't be made
  }
}

/// The QR code as a PNG with a white border, so it scans from a chat.
Future<Uint8List> _qrPng(String data) async {
  const size = 720.0, pad = 56.0;
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(const Rect.fromLTWH(0, 0, size, size), Paint()..color = Colors.white);
  canvas.translate(pad, pad);
  QrPainter(
    data: data,
    version: QrVersions.auto,
    gapless: true,
    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black),
    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black),
  ).paint(canvas, const Size(size - 2 * pad, size - 2 * pad));
  final image = await recorder.endRecording().toImage(size.toInt(), size.toInt());
  final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
  return bytes!.buffer.asUint8List();
}
