/// Rule-based classifier (blueprint S210): file name + extracted text →
/// category, year, expiry date and a confidence score. Deterministic, runs
/// on the device, never sends text anywhere.
library;

import 'categories.dart';

class Classification {
  const Classification({
    required this.category,
    required this.confidence,
    this.year,
    this.expiry,
    this.reasons = const [],
  });

  final DocCategory category;
  final int confidence; // 0–100
  final String? year;
  final DateTime? expiry;
  final List<String> reasons;
}

/// Files at or above this confidence are filed without waiting for review,
/// unless their category always needs a person to look (NID, medical).
const autoFileThreshold = 85;

bool shouldAutoFile(Classification c) =>
    c.confidence >= autoFileThreshold && !c.category.reviewRequired && c.category.code != otherCode;

const _bnDigits = '০১২৩৪৫৬৭৮৯';

/// Lower-case, Bangla digits to ASCII, composed nukta letters, and
/// separators (_ - . +) to spaces so "Trade_Lic-2026" reads "trade lic 2026".
String normalizeText(String input) {
  final b = StringBuffer();
  for (final r in input.runes) {
    final ch = String.fromCharCode(r);
    final d = _bnDigits.indexOf(ch);
    b.write(d >= 0 ? '$d' : ch);
  }
  return b
      .toString()
      .replaceAll('\u09AF\u09BC', '\u09DF') // য় → য়
      .replaceAll('\u09A1\u09BC', '\u09DC') // ড় → ড়
      .replaceAll('\u09A2\u09BC', '\u09DD') // ঢ় → ঢ়
      .toLowerCase()
      .replaceAll(RegExp(r'[_\-\.\+]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ');
}

bool _contains(String haystack, String keyword) {
  final k = normalizeText(keyword).trim();
  if (k.isEmpty) return false;
  final latinShort = RegExp(r'^[a-z0-9 /]+$').hasMatch(k) && k.length <= 5;
  if (!latinShort) return haystack.contains(k);
  return RegExp('(^|[^a-z0-9])${RegExp.escape(k)}(\$|[^a-z0-9])').hasMatch(haystack);
}

Classification classify({
  required String fileName,
  String text = '',
  required List<DocCategory> categories,
  DateTime? now,
}) {
  if (fileName.toLowerCase().endsWith('.vcf')) {
    return Classification(category: categoryByCode(categories, 'visiting-card'), confidence: 98);
  }
  final today = now ?? DateTime.now();
  final name = normalizeText(fileName.replaceAll(RegExp(r'\.[A-Za-z0-9]{2,5}$'), ''));
  final body = normalizeText(text.length > 20000 ? text.substring(0, 20000) : text);

  final scores = <DocCategory, int>{};
  final why = <DocCategory, List<String>>{};
  for (final c in categories) {
    var s = 0;
    final hits = <String>[];
    for (final k in c.keywords.toSet()) {
      // Longer, more specific phrases count for more.
      final weight = k.length >= 8 ? 1.25 : 1.0;
      if (_contains(name, k)) {
        s += (45 * weight).round();
        hits.add('name: $k');
      }
      if (body.isNotEmpty && _contains(body, k)) {
        s += (35 * weight).round();
        hits.add('text: $k');
      }
    }
    for (final k in c.nameKeywords.toSet()) {
      if (_contains(name, k)) {
        s += 45;
        hits.add('name: $k');
      }
    }
    if (s > 0) {
      scores[c] = s;
      why[c] = hits;
    }
  }

  // "Other Licenses" only wins when nothing more specific matched.
  if (scores.length > 1) scores.removeWhere((c, _) => c.code == 'other-licenses');

  final year = _findYear('$name $body', today);
  final expiry = _findExpiry(body, today);

  if (scores.isEmpty && _looksLikeLetterhead(body)) {
    final pad = categories.where((c) => c.code == 'letterhead').firstOrNull;
    if (pad != null) {
      // A blank pad has the company's name and contact lines and little else.
      return Classification(
        category: pad,
        confidence: 60,
        year: year,
        expiry: expiry,
        reasons: const ['text: company name and contact lines only'],
      );
    }
  }

  if (scores.isEmpty) {
    return Classification(
      category: categoryByCode(categories, otherCode),
      confidence: body.trim().isEmpty ? 25 : 35,
      year: year,
      expiry: expiry,
      reasons: const ['no keyword matched'],
    );
  }

  final ranked = scores.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final best = ranked.first;
  var confidence = (45 + best.value).clamp(5, 98);
  if (ranked.length > 1 && ranked[1].value >= best.value * 0.8) {
    confidence = confidence.clamp(5, 70); // two categories look equally likely
  }
  // "License" alone says little about which licence it is.
  if (best.key.code == 'other-licenses') confidence = confidence.clamp(5, 70);
  confidence = confidence.clamp(5, 98);
  return Classification(
    category: best.key,
    confidence: confidence,
    year: year,
    expiry: expiry,
    reasons: why[best.key] ?? const [],
  );
}

final _contactCues = [
  RegExp(r'(^|[^a-z])(tel|phone|mobile|cell|hotline|fax)([^a-z]|$)'),
  RegExp(r'[a-z0-9._%-]+@[a-z0-9.-]+ [a-z]{2,}|[a-z0-9._%-]+@[a-z0-9-]+\b'),
  RegExp(r'(^|[^a-z])(www|website|web)([^a-z]|$)'),
  RegExp(r'(^|[^a-z])(address|head office|corporate office|factory)([^a-z]|$)'),
  RegExp(normalizeText('ঠিকানা|ফোন|মোবাইল|প্রধান কার্যালয়')),
];

/// A scanned blank pad: short text with at least two kinds of contact line.
bool _looksLikeLetterhead(String body) {
  final t = body.trim();
  if (t.isEmpty || t.length > 600) return false;
  return _contactCues.where((r) => r.hasMatch(t)).length >= 2;
}

String? _findYear(String s, DateTime today) {
  final years = RegExp(r'(?<![0-9])(20[0-9]{2})(?![0-9])')
      .allMatches(s)
      .map((m) => int.parse(m.group(1)!))
      .where((y) => y >= 2000 && y <= today.year + 2)
      .toList();
  if (years.isEmpty) return null;
  // A fiscal year written "2026-2027" files under its first year.
  years.sort();
  final latest = years.last;
  return '${years.contains(latest - 1) ? latest - 1 : latest}';
}

const _months = {
  'jan': 1, 'feb': 2, 'mar': 3, 'apr': 4, 'may': 5, 'jun': 6,
  'jul': 7, 'aug': 8, 'sep': 9, 'oct': 10, 'nov': 11, 'dec': 12,
  'জানুয়ারি': 1, 'ফেব্রুয়ারি': 2, 'মার্চ': 3, 'এপ্রিল': 4, 'মে': 5, 'জুন': 6,
  'জুলাই': 7, 'আগস্ট': 8, 'সেপ্টেম্বর': 9, 'অক্টোবর': 10, 'নভেম্বর': 11, 'ডিসেম্বর': 12,
};

final _expiryCue = RegExp(
  '(expir[a-z]*|valid (?:till|until|up ?to|upto)|validity|renewal date|${normalizeText('মেয়াদ')}|${normalizeText('মেয়াদ')})',
);

/// Looks for a date within 60 characters after an expiry cue.
DateTime? _findExpiry(String body, DateTime today) {
  if (body.isEmpty) return null;
  for (final cue in _expiryCue.allMatches(body)) {
    final end = (cue.end + 60).clamp(0, body.length);
    final d = parseFirstDate(body.substring(cue.end, end));
    if (d != null && d.year >= today.year - 5 && d.year <= today.year + 15) return d;
  }
  return null;
}

/// dd/mm/yyyy, dd-mm-yyyy, dd.mm.yyyy (after normalising separators to
/// spaces), yyyy mm dd, and "30 June 2027" in English or Bangla.
DateTime? parseFirstDate(String s) {
  final t = normalizeText(s).replaceAll('/', ' ').replaceAll(',', ' ');
  final numeric = RegExp(r'(\d{1,4}) (\d{1,2}) (\d{2,4})').firstMatch(t);
  final named = RegExp(r'(\d{1,2})(?:st|nd|rd|th)? ([a-z\u0980-\u09ff]+) (\d{4})').firstMatch(t);
  DateTime? fromNumeric;
  if (numeric != null) {
    var a = int.parse(numeric.group(1)!), b = int.parse(numeric.group(2)!), c = int.parse(numeric.group(3)!);
    if (a > 999) {
      fromNumeric = _safeDate(a, b, c);
    } else {
      if (c < 100) c += 2000;
      fromNumeric = _safeDate(c, b, a);
    }
  }
  DateTime? fromNamed;
  if (named != null) {
    final word = named.group(2)!;
    final m = _months.entries.where((e) => word.startsWith(e.key)).map((e) => e.value).firstOrNull;
    if (m != null) fromNamed = _safeDate(int.parse(named.group(3)!), m, int.parse(named.group(1)!));
  }
  if (fromNumeric != null && fromNamed != null) {
    return numeric!.start <= named!.start ? fromNumeric : fromNamed;
  }
  return fromNumeric ?? fromNamed;
}

DateTime? _safeDate(int y, int m, int d) {
  if (m < 1 || m > 12 || d < 1 || d > 31) return null;
  final dt = DateTime(y, m, d);
  return dt.month == m ? dt : null;
}

/// Clean file name for the vault, `Workspace_Category_Year.ext`,
/// using only characters that are safe in every cloud provider.
String suggestedName({
  required String workspace,
  required DocCategory category,
  required String originalName,
  String? year,
}) {
  final ext = RegExp(r'\.([A-Za-z0-9]{2,5})$').firstMatch(originalName)?.group(1)?.toLowerCase();
  if (category.code == otherCode) return originalName;
  String clean(String s) => s
      .replaceAll(RegExp(r'[^A-Za-z0-9\u0980-\u09FF]+'), '_')
      .replaceAll(RegExp(r'_+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  final parts = [clean(workspace), clean(category.en), if (year != null) year];
  final base = parts.where((p) => p.isNotEmpty).join('_');
  return ext == null ? base : '$base.$ext';
}

/// WhatsApp names its media IMG-20261220-WA0012.jpg, DOC-…-WA0003.pdf.
bool looksLikeWhatsApp(String fileName, String path) =>
    RegExp(r'^(IMG|VID|DOC|AUD|PTT|STK)-\d{8}-WA\d+', caseSensitive: false).hasMatch(fileName) ||
    path.toLowerCase().contains('whatsapp');
