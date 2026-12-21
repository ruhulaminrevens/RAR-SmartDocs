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

/// Clean, readable vault name: `Category - Subject - Date.ext`, for example
/// "Deed - Plot 2 - 2023-2029.pdf" or "Passport - John - 2025-03-17.pdf".
///
/// The subject is what is left of the original name once scanner, phone and
/// WhatsApp noise and the category's own words are taken out, so two deeds
/// keep apart. The workspace is the folder above, so it is not repeated.
/// Only characters that every cloud provider accepts are used.
String suggestedName({
  String workspace = '',
  required DocCategory category,
  required String originalName,
  String? year,
}) {
  final ext = RegExp(r'\.([A-Za-z0-9]{2,5})$').firstMatch(originalName)?.group(1)?.toLowerCase();
  if (category.code == otherCode) return originalName;
  var base = originalName
      .replaceAll(RegExp(r'\.[A-Za-z0-9]{2,5}$'), '')
      .replaceAll(RegExp(r'\b(IMG|VID|DOC|AUD|PTT|STK)-\d{8}-WA\d+', caseSensitive: false), ' ');

  // Dates: a span like 2023-2029 says most, then a full date, then the year.
  String? date;
  final span = RegExp(r'(?<!\d)(20\d\d)\s*[-–_ ]\s*(20\d\d|\d\d)(?![\d-])').firstMatch(base);
  final full = RegExp(r'(?<!\d)(20\d\d)[-_.]?(0[1-9]|1[0-2])[-_.]?(0[1-9]|[12]\d|3[01])(?!\d)').firstMatch(base);
  if (span != null && full?.start != span.start) {
    final end = span.group(2)!;
    date = '${span.group(1)}-${end.length == 2 ? '20$end' : end}';
    base = base.replaceRange(span.start, span.end, ' ');
  }
  if (full != null) {
    date ??= '${full.group(1)}-${full.group(2)}-${full.group(3)}';
    base = base.replaceAll(RegExp(r'(?<!\d)20\d\d[-_.]?(0[1-9]|1[0-2])[-_.]?(0[1-9]|[12]\d|3[01])(?:[_ -]?\d{4,6})?(?!\d)'), ' ');
  }
  date ??= year;

  base = base
      .replaceAll(RegExp(r'[_\.\-+]+'), ' ')
      // WhatsApp, camera, scanner and AI image noise.
      .replaceAll(RegExp(r'\b(IMG|DSC|PXL|SCN|SCAN|CamScanner|ChatGPT Image|Screenshot|WhatsApp Image)\b', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\b(document|scanned|scan|copy|final|new|image|photo|file|untitled|removebg|preview)\b', caseSensitive: false), ' ')
      .replaceAll(RegExp(r'\(\d+\)'), ' ');
  if (year != null) base = base.replaceAll(RegExp('(?<!\\d)$year(?!\\d)'), ' ');
  // Long digit runs are timestamps or serials from the device, not names.
  base = base.replaceAll(RegExp(r'(?<![\dA-Za-z])\d{6,}(?![\dA-Za-z])'), ' ');
  // The category already says "Deed"; do not repeat it in the subject.
  final words = {...category.keywords, ...category.nameKeywords, category.en, category.bn}
      .map((k) => k.toLowerCase().trim())
      .where((k) => k.isNotEmpty)
      .toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final k in words) {
    final latin = RegExp(r'^[a-z0-9 &/()]+$').hasMatch(k);
    final pattern = latin ? RegExp('(?<![a-z0-9])${RegExp.escape(k)}(?![a-z0-9])', caseSensitive: false) : RegExp(RegExp.escape(k));
    base = base.replaceAll(pattern, ' ');
  }
  base = base.replaceAll(RegExp(r'[\\/:*?"<>|#%{}~&]+'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final subject = base.split(' ').where((w) => w.isNotEmpty).map(_niceWord).join(' ');
  final clipped = subject.length > 60 ? subject.substring(0, 60).trim() : subject;

  final parts = [category.en.replaceAll(RegExp(r'[\\/:*?"<>|]+'), ' ').trim(), clipped, if (date != null) date]
      .where((p) => p.isNotEmpty)
      .toList();
  final name = parts.join(' - ');
  return ext == null ? name : '$name.$ext';
}

/// "JOHN" → "John", "acme" → "Acme"; acronyms (NZ, MD, BIN), words with
/// digits and Bangla stay as written.
String _niceWord(String w) {
  if (!RegExp(r'^[A-Za-z]+$').hasMatch(w)) return w;
  if (w.length <= 3 && w == w.toUpperCase()) return w;
  if (w != w.toUpperCase() && w != w.toLowerCase()) return w; // already mixed case
  return w[0].toUpperCase() + w.substring(1).toLowerCase();
}

/// Adds " (2)", " (3)" … before the extension until the name is not taken.
String uniqueName(String name, bool Function(String) taken) {
  if (!taken(name)) return name;
  final m = RegExp(r'^(.*?)(\.[A-Za-z0-9]{2,5})?$').firstMatch(name)!;
  for (var i = 2;; i++) {
    final candidate = '${m.group(1)} ($i)${m.group(2) ?? ''}';
    if (!taken(candidate)) return candidate;
  }
}

/// WhatsApp names its media IMG-20261220-WA0012.jpg, DOC-…-WA0003.pdf.
bool looksLikeWhatsApp(String fileName, String path) =>
    RegExp(r'^(IMG|VID|DOC|AUD|PTT|STK)-\d{8}-WA\d+', caseSensitive: false).hasMatch(fileName) ||
    path.toLowerCase().contains('whatsapp');
