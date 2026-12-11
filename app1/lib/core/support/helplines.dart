import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../providers.dart';
import '../data/repositories.dart';

class Helpline {
  const Helpline({required this.name, required this.number, this.hours});
  final String name;
  final String number;
  final String? hours;

  factory Helpline.fromJson(Map<String, dynamic> j) => Helpline(
      name: (j['name'] ?? '').toString(),
      number: (j['number'] ?? j['phone'] ?? '').toString(),
      hours: j['hours']?.toString());
}

class SupportConfig {
  const SupportConfig(
      {required this.helplines, required this.campusName, required this.campusPhone});
  final List<Helpline> helplines;
  final String campusName;
  final String campusPhone;
}

/// Fallback used if the bundled asset cannot be read. Campus contact matches the
/// backend seed (app_config.json: SJCE Mysore).
const _fallback = SupportConfig(
  helplines: [
    Helpline(name: 'Tele-MANAS', number: '14416', hours: '24x7'),
    Helpline(name: 'KIRAN', number: '1800-599-0019', hours: '24x7'),
    Helpline(name: 'Emergency services', number: '112'),
  ],
  campusName: 'SJCE Mysore',
  campusPhone: '1234567890',
);

SupportConfig _parse(Map<String, dynamic> j) {
  final list = (j['helplines'] as List? ?? const [])
      .map((e) => Helpline.fromJson(Map<String, dynamic>.from(e as Map)))
      .where((h) => h.number.isNotEmpty)
      .toList();
  final campus = (j['campusEmergency'] ?? j['campus']) as Map?;
  return SupportConfig(
    helplines: list.isEmpty ? _fallback.helplines : list,
    campusName: (campus?['name'] ?? _fallback.campusName).toString(),
    campusPhone: (campus?['phone'] ?? _fallback.campusPhone).toString(),
  );
}

/// Bundled file first (works offline), refreshed from GET /config/public when
/// possible (cached for 7 days).
final supportConfigProvider = FutureProvider<SupportConfig>((ref) async {
  var cfg = _fallback;
  try {
    cfg = _parse(jsonDecode(await rootBundle.loadString('assets/helplines.json'))
        as Map<String, dynamic>);
  } catch (_) {}
  final db = ref.read(databaseProvider);
  final cached = await db.cacheGet('public_config', allowStale: true);
  if (cached != null && cached.body is Map) {
    cfg = _merge(cfg, Map<String, dynamic>.from(cached.body as Map));
  }
  if (cached == null || !cached.fresh) {
    try {
      final remote = await ref.read(reposProvider).publicConfig();
      await db.cachePut('public_config', remote, const Duration(days: 7));
      cfg = _merge(cfg, remote);
    } catch (_) {/* stay with bundled/cached */}
  }
  return cfg;
});

SupportConfig _merge(SupportConfig base, Map<String, dynamic> j) {
  final p = _parse(j);
  final hasHelplines = (j['helplines'] as List?)?.isNotEmpty ?? false;
  final hasCampus = (j['campusEmergency'] ?? j['campus']) != null;
  return SupportConfig(
    helplines: hasHelplines ? p.helplines : base.helplines,
    campusName: hasCampus ? p.campusName : base.campusName,
    campusPhone: hasCampus ? p.campusPhone : base.campusPhone,
  );
}

/// Opens the dialer. Returns false when the device cannot place calls so the UI
/// can show the number with a Copy button.
Future<bool> callNumber(String number) async {
  final clean = number.replaceAll(RegExp(r'[^0-9+]'), '');
  try {
    return await launchUrl(Uri(scheme: 'tel', path: clean));
  } catch (_) {
    return false;
  }
}

Future<void> openLink(String url) async {
  final uri = Uri.tryParse(url);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) return;
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
