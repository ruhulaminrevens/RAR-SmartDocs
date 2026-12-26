/// The in-app assistant's understanding: answers from this vault's own
/// lists (documents, renewals, the review queue, cloud copies), on this
/// device. Nothing here sends anything anywhere, and nothing is saved: the
/// chat lives only while its window is open. Document text is used only to
/// find a document, never shown or sent.
library;

/// One document as the assistant sees it.
class AssistantDoc {
  const AssistantDoc({
    required this.id,
    required this.title,
    required this.category,
    this.categoryBn = '',
    this.company = '',
    this.folder = '',
    this.expiry,
    this.expiresText = '',
    this.review = false,
    this.text = '',
  });

  final String id;
  final String title;
  final String category;
  final String categoryBn;
  final String company;
  final String folder;
  final DateTime? expiry;
  final String expiresText;

  /// Still in the review queue, not filed yet.
  final bool review;

  /// Read text (OCR or the PDF's own), only to find the document.
  final String text;
}

class AssistantRenewal {
  const AssistantRenewal({required this.title, required this.company, required this.daysLeft});
  final String title;
  final String company;
  final int daysLeft;
}

/// What the assistant knows of the vault that is open.
class AssistantFacts {
  const AssistantFacts({
    required this.vault,
    required this.docs,
    this.renewals = const [],
    this.waiting = 0,
    this.cloudName = '',
    this.cloudConnected = false,
    this.inCloud = 0,
    this.waitingForCloud = 0,
    this.sample = false,
  });

  final String vault;
  final List<AssistantDoc> docs;
  final List<AssistantRenewal> renewals;
  final int waiting;
  final String cloudName;
  final bool cloudConnected;
  final int inCloud;
  final int waitingForCloud;
  final bool sample;
}

class AssistantReply {
  const AssistantReply(this.text, {this.docs = const [], this.missed = false});
  final String text;

  /// Documents the answer is about, shown under it to open.
  final List<AssistantDoc> docs;

  /// The rules had no answer.
  final bool missed;
}

/// য়, ড় and ঢ় have two spellings in Unicode; keyboards use either. One form for both.
String _one(String s) => s.replaceAll('\u09DF', '\u09AF\u09BC').replaceAll('\u09DC', '\u09A1\u09BC').replaceAll('\u09DD', '\u09A2\u09BC');

/// Lower case, one spelling of Bangla letters, Bangla digits as Latin, punctuation as spaces.
String assistantNorm(String s) => _one(s)
    .toLowerCase()
    .replaceAllMapped(RegExp('[০-৯]'), (m) => (m[0]!.codeUnitAt(0) - 0x09e6).toString())
    .replaceAll(RegExp('[\\s_.,/?!।:;()"\'-]+'), ' ')
    .trim();

Set<String> _words(List<String> l) => {for (final w in l) assistantNorm(w)};

final _stop = _words([
  // Bangla
  'আমার', 'আমাদের', 'কোথায়', 'কোথায়', 'কই', 'আছে', 'আছেন', 'কি', 'কী', 'কোন', 'কোনটা', 'কোনগুলো', 'টা', 'টি',
  'এর', 'এটা', 'এটি', 'ওটা', 'সেটা', 'এই', 'ওই', 'সেই', 'খুঁজে', 'খুজে', 'খোঁজো', 'খুঁজুন', 'দাও', 'দিন', 'দেন', 'দেখাও',
  'দেখান', 'দেখাও', 'বলো', 'বলুন', 'বলেন', 'ফাইল', 'ফাইলটা', 'ডকুমেন্ট', 'ডকুমেন্টটা', 'কাগজ', 'কাগজটা', 'রাখা', 'রেখেছি',
  'রাখছি', 'পাব', 'পাবো', 'পাই', 'একটু', 'প্লিজ', 'আর', 'ও', 'এবং', 'সব', 'সবগুলো', 'গুলো', 'না', 'নাই', 'নেই', 'হবে',
  'কবে', 'কখন', 'এটার', 'এটির', 'ওটার', 'সেটার', 'এইটা', 'এইটার', 'মোট', 'কয়টা', 'কতগুলো', 'কতটা', 'কত',
  // romanized Bangla
  'amar', 'kothay', 'kothai', 'koi', 'ache', 'ase', 'ki', 'kon', 'konta', 'ta', 'ti', 'er', 'eta', 'ota', 'sheta', 'ei',
  'oi', 'etar', 'koyta', 'total', 'many', 'how', 'count', 'its', 'khuje', 'dao', 'den', 'dekhao', 'dekhan', 'bolo', 'bolen', 'file', 'kagoj', 'pabo', 'pai', 'please', 'plz',
  // English
  'where', 'is', 'are', 'my', 'the', 'a', 'an', 'of', 'find', 'show', 'me', 'open', 'document', 'documents', 'doc', 'docs',
  'files', 'paper', 'papers', 'do', 'i', 'have', 'kept', 'it', 'this', 'that', 'please', 'in', 'for', 'to', 'which', 'what',
  'when', 'does', 'will',
]);

final _intentWords = _words([
  'মেয়াদ', 'মেয়াদ', 'মেয়াদের', 'মেয়াদের', 'মেয়াদী', 'শেষ', 'হচ্ছে', 'হয়ে', 'হয়ে', 'গেছে', 'নবায়ন', 'নবায়ন', 'রিনিউ',
  'expire', 'expires', 'expiry', 'expiring', 'expired', 'renew', 'renewal', 'renewals', 'validity', 'valid', 'until',
  'meyad', 'sesh', 'kobe',
]);

/// "পাসপোর্টটা", "পাসপোর্টের" → "পাসপোর্ট": common Bangla endings that would hide a word.
String _stem(String w) {
  for (final end in _ends) {
    if (w.length > end.length + 2 && w.endsWith(end)) return w.substring(0, w.length - end.length);
  }
  return w;
}

final _ends = [for (final e in const ['গুলোর', 'গুলো', 'টার', 'টির', 'খানা', 'টা', 'টি', 'য়ের', 'ের', 'এর', 'র']) _one(e)];

/// A word worth searching for, or null for "কোথায়", "my" and the like.
String? _term(String w) {
  if (_stop.contains(w) || _intentWords.contains(w)) return null;
  final st = _stem(w);
  return _stop.contains(st) || _intentWords.contains(st) || st.length < 2 ? null : st;
}

bool _has(String q, String pattern) => RegExp(_one(pattern), caseSensitive: false).hasMatch(q);

class DocAssistant {
  DocAssistant(this.facts, {DateTime? today}) : _today = _day(today ?? DateTime.now());

  final AssistantFacts facts;
  final DateTime _today;
  late final Map<AssistantDoc, String> _index = {
    for (final d in facts.docs)
      d: assistantNorm('${d.title} ${d.category} ${d.categoryBn} ${d.company} ${d.folder.replaceAll('/', ' ')} ${d.text} ${d.expiresText}'),
  };

  /// The documents the last answer was about, for "এটার মেয়াদ কবে?".
  List<AssistantDoc> lastShown = const [];

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static const help = 'আমি এগুলো পারি:\n'
      '• কোন document কোথায় আছে খুঁজে দেওয়া, যেমন "passport কোথায়?"\n'
      '• কোনটার মেয়াদ শেষ হচ্ছে বা শেষ হয়ে গেছে বলা\n'
      '• Review-এ কয়টা file অপেক্ষা করছে, cloud-এ সব copy গেছে কিনা বলা\n'
      'Document-এর লেখা এই app-এর বাইরে কোথাও যায় না।';

  AssistantReply answer(String raw) {
    final q = assistantNorm(raw);
    if (q.isEmpty) return const AssistantReply(help);
    final words = q.split(' ');

    if (words.length <= 3 && _has(q, r'^(hi|hello|hey|salam|assalam|হাই|হ্যালো|হেলো|সালাম|আসসালামু)')) {
      return AssistantReply('হ্যালো! ${facts.vault}-এর document নিয়ে কী জানতে চান?');
    }
    if (_has(q, r'(কী পারো|কি পারো|কী পারেন|কি পারেন|সাহায্য|help|what can you do|ki paro)')) {
      return const AssistantReply(help);
    }
    if (facts.docs.isEmpty && !facts.sample) {
      return const AssistantReply('এই vault-এ এখনো কোনো document নেই। Files পাতায় "Add files" দিয়ে শুরু করুন, তারপর আমি খুঁজে দিতে পারব।');
    }

    final asksExpiry = _has(q, r'(মেয়াদ|নবায়ন|রিনিউ|expir|renew|validity|meyad|শেষ হ|কত দিন বাকি|koto din|days left|how long)');
    final refersBack = _has(q, r'(^| )(এটা|এটার|এটি|এটির|ওটা|ওটার|সেটা|সেটার|এইটা|এইটার|it|its|this|that|eta|etar|ota)( |$)');
    final terms = [for (final w in words) if (_term(w) case final t?) t];

    if (asksExpiry) {
      if (refersBack && lastShown.isNotEmpty && terms.isEmpty) return _expiryOf(lastShown);
      if (terms.isNotEmpty) {
        final hits = _find(terms);
        if (hits.isNotEmpty) return _expiryOf(hits);
      }
      return _renewals();
    }

    if (_has(q, r'(review|রিভিউ|অপেক্ষা|pending|পেন্ডিং|বাকি আছে|approve)')) {
      final n = facts.waiting;
      return AssistantReply(n == 0
          ? 'Review queue খালি, কোনো file আপনার জন্য অপেক্ষা করছে না।'
          : 'Review queue-তে $n টা file আপনার দেখার অপেক্ষায় আছে। Review পাতায় দেখে Approve বা Reject করুন।');
    }

    if (_has(q, r'(cloud|ক্লাউড|drive|ড্রাইভ|onedrive|dropbox|backup|ব্যাকআপ|sync|সিঙ্ক)')) return _cloud();

    final counting = _has(q, r'(কয়টা|কয়টা|কতগুলো|কতটা|কত টা|koyta|how many|count|মোট)');
    if (counting) {
      if (terms.isEmpty) return _count();
      final hits = _find(terms);
      final shown = _remember(hits);
      return AssistantReply(
          hits.isEmpty ? 'এই নামে কোনো document পাইনি।' : '${hits.length} টা document পেয়েছি।',
          docs: shown);
    }

    if (refersBack && lastShown.isNotEmpty && terms.isEmpty) return _where(lastShown);
    if (terms.isNotEmpty) {
      final hits = _find(terms);
      if (hits.isNotEmpty) return _where(hits);
      return AssistantReply('"${terms.join(' ')}" নামে বা লেখায় কোনো document পাইনি। অন্য নামে খুঁজে দেখুন, যেমন category-র নাম।',
          missed: true);
    }
    return const AssistantReply('এটা এখনো বুঝতে পারিনি। "help" লিখলে বলব কী কী পারি।', missed: true);
  }

  List<AssistantDoc> _remember(List<AssistantDoc> hits) {
    lastShown = hits.take(5).toList();
    return lastShown;
  }

  /// Documents with every term; failing that, those with the most terms, at least half of them.
  List<AssistantDoc> _find(List<String> terms) {
    final all = facts.docs.where((d) => terms.every(_index[d]!.contains)).toList();
    if (all.isNotEmpty || terms.length < 2) return all;
    var best = 0;
    final scored = <(AssistantDoc, int)>[];
    for (final d in facts.docs) {
      final n = terms.where(_index[d]!.contains).length;
      if (n > 0) scored.add((d, n));
      if (n > best) best = n;
    }
    if (best * 2 < terms.length) return const [];
    return [for (final (d, n) in scored) if (n == best) d];
  }

  String _place(AssistantDoc d) => [
        d.review ? 'Review queue' : (d.folder.isEmpty ? d.category : d.folder.replaceAll('/', ' › ')),
        if (d.company.isNotEmpty) d.company,
      ].join(' · ');

  AssistantReply _where(List<AssistantDoc> hits) {
    final shown = _remember(hits);
    final lines = [for (final d in shown) '• ${d.title}: ${_place(d)}'];
    final more = hits.length > shown.length ? '\nআরও ${hits.length - shown.length} টা আছে; নাম আরও নির্দিষ্ট করে লিখুন।' : '';
    final head = hits.length == 1 ? 'পেয়েছি:' : '${hits.length} টা পেয়েছি:';
    return AssistantReply('$head\n${lines.join('\n')}$more', docs: shown);
  }

  String _left(AssistantDoc d) {
    final e = d.expiry;
    if (e == null) {
      final t = d.expiresText.trim();
      return t.isEmpty || t == '—' ? 'মেয়াদের তারিখ নেই' : 'মেয়াদ: $t';
    }
    final days = _day(e).difference(_today).inDays;
    final date = '${e.day} ${_months[e.month - 1]} ${e.year}';
    if (days < 0) return 'মেয়াদ শেষ হয়ে গেছে $date-এ (${-days} দিন আগে)';
    if (days == 0) return 'মেয়াদ আজ শেষ ($date)';
    return 'মেয়াদ $date পর্যন্ত, আর $days দিন বাকি';
  }

  static const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  AssistantReply _expiryOf(List<AssistantDoc> hits) {
    final shown = _remember(hits);
    return AssistantReply([for (final d in shown) '• ${d.title}: ${_left(d)}'].join('\n'), docs: shown);
  }

  AssistantReply _renewals() {
    final soon = facts.renewals.where((r) => r.daysLeft <= 60).toList()..sort((a, b) => a.daysLeft.compareTo(b.daysLeft));
    final dated = [for (final d in facts.docs) if (d.expiry != null && !d.review) d]
      ..sort((a, b) => a.expiry!.compareTo(b.expiry!));
    if (soon.isEmpty) {
      return AssistantReply(dated.isEmpty
          ? 'কোনো filed document-এ মেয়াদের তারিখ নেই। Vault-এ document খুলে "Expiry" দিলে আমি মনে রাখব।'
          : 'আগামী ৬০ দিনে কোনোটার মেয়াদ শেষ হচ্ছে না। সবচেয়ে আগে: ${dated.first.title}, ${_left(dated.first)}।',
          docs: _remember(dated.take(1).toList()));
    }
    final lines = [
      for (final r in soon.take(6))
        '• ${r.title}${r.company.isEmpty ? '' : ' (${r.company})'}: ${r.daysLeft < 0 ? 'মেয়াদ শেষ, ${-r.daysLeft} দিন আগে' : r.daysLeft == 0 ? 'আজ শেষ' : 'আর ${r.daysLeft} দিন'}',
    ];
    final over = soon.where((r) => r.daysLeft < 0).length;
    final head = over > 0
        ? '${soon.length} টার মেয়াদ ৬০ দিনের মধ্যে, তার $over টার শেষ হয়ে গেছে:'
        : '${soon.length} টার মেয়াদ ৬০ দিনের মধ্যে শেষ হচ্ছে:';
    lastShown = const [];
    return AssistantReply('$head\n${lines.join('\n')}\nCommand center-এর "Renewals" থেকে calendar reminder নিতে পারেন।');
  }

  AssistantReply _count() {
    final filed = facts.docs.where((d) => !d.review).toList();
    final by = <String, int>{};
    for (final d in filed) {
      by[d.category] = (by[d.category] ?? 0) + 1;
    }
    final top = by.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final lines = [for (final e in top.take(5)) '• ${e.key}: ${e.value}'];
    lastShown = const [];
    return AssistantReply('${facts.vault}-এ ${filed.length} টা document filed আছে'
        '${facts.waiting > 0 ? ', আর ${facts.waiting} টা review-এর অপেক্ষায়' : ''}।'
        '${lines.isEmpty ? '' : '\n${lines.join('\n')}'}');
  }

  AssistantReply _cloud() {
    lastShown = const [];
    if (!facts.cloudConnected) {
      return const AssistantReply('এই vault-এর জন্য কোনো cloud এখনো connect করা নেই, তাই copy শুধু এই device-এ আছে। Setup পাতা থেকে Google Drive বা OneDrive connect করুন।');
    }
    final name = facts.cloudName.isEmpty ? 'cloud' : facts.cloudName;
    return AssistantReply(facts.waitingForCloud == 0
        ? '$name-এ ${facts.inCloud} টা copy আছে, কোনোটা বাকি নেই।'
        : '$name-এ ${facts.inCloud} টা copy আছে, ${facts.waitingForCloud} টা এখনো যায়নি। Setup পাতার "Sync" চাপলে আবার চেষ্টা করবে।');
  }
}
