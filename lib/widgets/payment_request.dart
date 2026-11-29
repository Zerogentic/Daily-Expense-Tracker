import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../format.dart';
import '../models.dart';
import '../state.dart';
import '../theme.dart';

final _upiId = RegExp(r'^[a-zA-Z0-9.\-_]{2,}@[a-zA-Z]{2,}$');
const _whatsAppGreen = Color(0xFF25D366);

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

/// Opens the phone's contact list (Android) and returns the picked number and name.
Future<({String phone, String name})?> pickContact() async {
  if (!Platform.isAndroid) return null;
  try {
    final r = await const MethodChannel('zg/contacts').invokeMapMethod<String, String>('pickPhone');
    if (r == null || (r['phone'] ?? '').isEmpty) return null;
    return (phone: r['phone']!, name: r['name'] ?? '');
  } catch (_) {
    return null;
  }
}

/// Edits a friend's name and phone number (used to message them directly).
Future<void> editPerson(BuildContext context, Person person) async {
  final state = AppScope.read(context);
  final name = TextEditingController(text: person.name);
  final phone = TextEditingController(text: person.phone);
  final saved = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: AppColors.surface,
      title: Text('Edit ${person.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: name,
              textCapitalization: TextCapitalization.words,
              decoration: fieldDecoration('Name'),
            ),
            const SizedBox(height: 12),
            PhoneField(controller: phone),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
      ],
    ),
  );
  if (saved != true) return;
  await state.updatePerson(person, name: name.text.trim().isEmpty ? person.name : name.text.trim(), phone: phone.text);
}

class PhoneField extends StatelessWidget {
  const PhoneField({super.key, required this.controller, this.autofocus = false, this.onPickedName});

  final TextEditingController controller;
  final bool autofocus;

  /// Called with the contact's name when one is picked from contacts.
  final void Function(String name)? onPickedName;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: TextInputType.phone,
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9+ \-]'))],
      decoration: fieldDecoration('WhatsApp / mobile number', hint: 'e.g. 98765 43210').copyWith(
        suffixIcon: Platform.isAndroid
            ? IconButton(
                tooltip: 'Pick from contacts',
                icon: const Icon(Icons.contacts_rounded, color: AppColors.accent),
                onPressed: () async {
                  final c = await pickContact();
                  if (c == null) return;
                  controller.text = c.phone;
                  onPickedName?.call(c.name);
                },
              )
            : null,
      ),
    );
  }
}

/// Asks for a friend's number before the first WhatsApp message.
/// Returns the number, '' to choose the chat in WhatsApp instead, or null to cancel.
Future<String?> _askPhone(BuildContext context, Person person) async {
  final phone = TextEditingController();
  String? error;
  return showDialog<String>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialog) => AlertDialog(
        backgroundColor: AppColors.surface,
        title: Text('${person.name}\'s number'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Saved once, so requests open straight in your chat with ${person.name}.',
                  style: const TextStyle(color: AppColors.muted, height: 1.4)),
              const SizedBox(height: 14),
              PhoneField(controller: phone, autofocus: !Platform.isAndroid),
              if (error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(error!, style: const TextStyle(color: AppColors.bad, fontSize: 12.5)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, ''), child: const Text('Choose chat instead')),
          FilledButton(
            onPressed: () {
              if (AppState.waNumber(phone.text) == null) {
                setDialog(() => error = 'Enter a 10-digit mobile number');
                return;
              }
              Navigator.pop(ctx, phone.text.trim());
            },
            child: const Text('Save'),
          ),
        ],
      ),
    ),
  );
}

/// Makes sure the user's UPI ID is set. Returns false if they backed out.
Future<bool> _ensureUpi(BuildContext context) async {
  if (AppScope.read(context).myUpi.isNotEmpty) return true;
  return editMyUpi(context);
}

/// Opens WhatsApp on [person]'s chat with the request typed in. Returns true if sent off.
Future<bool> sendOnWhatsApp(BuildContext context, Person person, double amount, {String? forWhat}) async {
  final state = AppScope.read(context);
  if (!await _ensureUpi(context) || !context.mounted) return false;
  var p = state.personById(person.id!) ?? person;
  if (p.phone.isEmpty) {
    final phone = await _askPhone(context, p);
    if (phone == null) return false;
    if (phone.isNotEmpty) {
      await state.updatePerson(p, phone: phone);
      p = state.personById(p.id!) ?? p;
    }
  }
  final text = state.requestText(p, amount: amount, forWhat: forWhat);
  final opened = await _open(state.whatsAppLink(p.phone, text));
  if (!opened) await Share.share(text); // no WhatsApp: any app will do
  await state.markRequested(p);
  return true;
}

Future<bool> _sendBySms(BuildContext context, Person person, double amount, {String? forWhat}) async {
  final state = AppScope.read(context);
  final text = state.requestText(person, amount: amount, forWhat: forWhat);
  final opened = await _open(state.smsLink(person.phone, text));
  if (!opened) await Share.share(text);
  await state.markRequested(person);
  return true;
}

Future<bool> _open(String link) async {
  try {
    return await launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

/// Right after a split: ask each friend for their share, one tap each.
/// One friend opens WhatsApp straight away.
Future<void> sendSplitRequests(BuildContext context, Txn txn) async {
  final state = AppScope.read(context);
  final splits = state.ledgerFor(txn).where((e) => e.kind == LedgerKind.split).toList();
  if (splits.isEmpty) return;
  if (!await _ensureUpi(context) || !context.mounted) return;
  if (splits.length == 1) {
    final p = state.personById(splits.single.personId);
    if (p != null) await sendOnWhatsApp(context, p, splits.single.amount, forWhat: txn.title);
    return;
  }
  final sent = <int>{};
  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text('Ask friends to pay',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
              const SizedBox(height: 4),
              Text('Each request opens in WhatsApp with a pay link. Just tap send.',
                  style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 12),
              for (final e in splits)
                Builder(builder: (_) {
                  final p = state.personById(e.personId);
                  if (p == null) return const SizedBox.shrink();
                  final done = sent.contains(p.id);
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text(money(e.amount),
                        style: const TextStyle(color: AppColors.receive, fontWeight: FontWeight.w700)),
                    trailing: done
                        ? const Row(mainAxisSize: MainAxisSize.min, children: [
                            Icon(Icons.check_circle_rounded, color: AppColors.good, size: 20),
                            SizedBox(width: 6),
                            Text('Sent', style: TextStyle(color: AppColors.good, fontWeight: FontWeight.w600)),
                          ])
                        : FilledButton.icon(
                            style: FilledButton.styleFrom(backgroundColor: _whatsAppGreen, foregroundColor: Colors.black),
                            onPressed: () async {
                              final ok = await sendOnWhatsApp(ctx, p, e.amount, forWhat: txn.title);
                              if (ok) setSheet(() => sent.add(p.id!));
                            },
                            icon: const Icon(Icons.send_rounded, size: 18),
                            label: const Text('Send'),
                          ),
                  );
                }),
              const SizedBox(height: 8),
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(sent.isEmpty ? 'Later' : 'Done')),
            ],
          ),
        ),
      ),
    ),
  );
}

/// The full request for [person]: QR code to scan in person, WhatsApp, SMS,
/// or share the QR picture. [amount] for one expense, else all they owe.
Future<void> requestPayment(BuildContext context, Person person, {double? amount, String? forWhat}) async {
  final state = AppScope.read(context);
  if (!await _ensureUpi(context) || !context.mounted) return;
  final owed = amount ?? state.balanceOf(person);
  if (owed <= 0.005) return;
  final link = state.upiLink(owed, state.requestNote(forWhat));
  final messenger = ScaffoldMessenger.of(context);

  await showModalBottomSheet<void>(
    context: context,
    backgroundColor: AppColors.surface,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: AnimatedBuilder(
          animation: state,
          builder: (ctx, _) {
            final p = state.personById(person.id!) ?? person;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text('Ask ${p.name} to pay',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.text)),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close_rounded, color: AppColors.muted),
                    ),
                  ],
                ),
                if (forWhat != null) Text('Their share for $forWhat', style: const TextStyle(color: AppColors.muted)),
                if (p.requestedAt != null)
                  Text('Last asked ${daysAgo(p.requestedAt!)}',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                const SizedBox(height: 8),
                Center(
                  child: Text(money(owed),
                      style: const TextStyle(fontSize: 34, fontWeight: FontWeight.w800, color: AppColors.receive)),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: _whatsAppGreen,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  onPressed: () async {
                    final ok = await sendOnWhatsApp(ctx, p, owed, forWhat: forWhat);
                    if (ok) messenger.showSnackBar(SnackBar(content: Text('We\'ll remind you if ${p.name} hasn\'t paid in 3 days.')));
                  },
                  icon: const Icon(Icons.send_rounded),
                  label: const Text('Send on WhatsApp', style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.border)),
                        onPressed: () => _sendBySms(ctx, p, owed, forWhat: forWhat),
                        icon: const Icon(Icons.sms_rounded, size: 18),
                        label: const Text('SMS'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(side: const BorderSide(color: AppColors.border)),
                        onPressed: () async {
                          await _shareRequest(state, p, owed, link, forWhat);
                          await state.markRequested(p);
                        },
                        icon: const Icon(Icons.ios_share_rounded, size: 18),
                        label: const Text('Other apps'),
                      ),
                    ),
                  ],
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.phone_rounded, color: AppColors.muted),
                  title: Text(p.phone.isEmpty ? 'Add ${p.name}\'s number' : p.phone),
                  subtitle: Text(
                      p.phone.isEmpty ? 'So WhatsApp opens straight in your chat' : 'Requests go to this number',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  trailing: const Icon(Icons.edit_rounded, color: AppColors.muted, size: 20),
                  onTap: () => editPerson(ctx, p),
                ),
                const Divider(height: 20),
                const Text('With them now? Let them scan this',
                    textAlign: TextAlign.center, style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                const SizedBox(height: 10),
                Center(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18)),
                    child: QrImageView(data: link, version: QrVersions.auto, size: 190, backgroundColor: Colors.white),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: state.myUpi));
                    messenger.showSnackBar(const SnackBar(content: Text('UPI ID copied.')));
                  },
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  label: Text('Copy ${state.myUpi}'),
                ),
              ],
            );
          },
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

/// "today", "yesterday", "3 days ago".
String daysAgo(DateTime d) {
  final now = DateTime.now();
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  if (days <= 0) return 'today';
  if (days == 1) return 'yesterday';
  return '$days days ago';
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
