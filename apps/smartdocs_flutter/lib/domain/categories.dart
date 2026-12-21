/// Document categories for the two workspace kinds. Codes match
/// packages/contracts/templates/*.json (a test keeps them in step); the
/// keywords here are what the classifier looks for in file names and text.
library;

class DocCategory {
  const DocCategory({
    required this.code,
    required this.en,
    required this.bn,
    required this.keywords,
    this.nameKeywords = const [],
    this.restricted = false,
    this.reviewRequired = false,
    this.perYear = false,
  });

  final String code;
  final String en;
  final String bn;

  /// Lower-case English or Bangla phrases. Matching is on word boundaries
  /// for short Latin keywords so "tin" does not match "printing".
  final List<String> keywords;

  /// Words that only count in the file name, because inside a document they
  /// say little: every letter has a "signature" line, a deed mentions a
  /// stamp. A seal or signature image has almost no text to read, so its
  /// name is the best clue.
  final List<String> nameKeywords;
  final bool restricted;

  /// Always goes to the review queue, however sure the classifier is.
  final bool reviewRequired;

  /// Filed under a year sub-folder (for example Trade License / 2026).
  final bool perYear;

  /// Folder name in the user's cloud storage.
  String get folder => en;
}

const otherCode = 'other-documents';

const personalCategories = <DocCategory>[
  DocCategory(code: 'tin', en: 'TIN', bn: 'টিআইএন', keywords: ['tin', 'e-tin', 'etin', 'taxpayer identification', 'করদাতা শনাক্তকরণ', 'টিআইএন']),
  DocCategory(code: 'nid', en: 'NID', bn: 'জাতীয় পরিচয়পত্র', restricted: true, reviewRequired: true, keywords: ['nid', 'national id', 'national identity', 'জাতীয় পরিচয়পত্র', 'জাতীয় পরিচয়পত্র']),
  DocCategory(code: 'passport', en: 'Passport', bn: 'পাসপোর্ট', restricted: true, reviewRequired: true, keywords: ['passport', 'পাসপোর্ট']),
  DocCategory(code: 'birth', en: 'Birth Certificate', bn: 'জন্ম নিবন্ধন', restricted: true, reviewRequired: true, keywords: ['birth certificate', 'birth registration', 'জন্ম নিবন্ধন', 'জন্ম সনদ']),
  DocCategory(code: 'marriage', en: 'Marriage Certificate', bn: 'বিবাহ সনদ', restricted: true, reviewRequired: true, keywords: ['marriage certificate', 'marriage registration', 'nikah', 'কাবিন', 'নিকাহ', 'বিবাহ সনদ']),
  DocCategory(code: 'deed', en: 'Deed & Dolil', bn: 'দলিল', restricted: true, reviewRequired: true, keywords: ['deed', 'dolil', 'দলিল']),
  DocCategory(code: 'visiting-card', en: 'Visiting Card', bn: 'ভিজিটিং কার্ড', keywords: ['visiting card', 'business card', 'v-card', 'vcard', 'ভিজিটিং কার্ড']),
  DocCategory(code: 'visa', en: 'Visa', bn: 'ভিসা', restricted: true, reviewRequired: true, keywords: ['visa', 'ভিসা']),
  DocCategory(code: 'ticket', en: 'Tickets', bn: 'টিকিট', keywords: ['ticket', 'boarding pass', 'টিকিট']),
  DocCategory(code: 'identity', en: 'Identity', bn: 'পরিচয়পত্র', restricted: true, reviewRequired: true, keywords: ['identity card', 'পরিচয়পত্র']),
  DocCategory(code: 'education', en: 'Education', bn: 'শিক্ষা', keywords: ['academic certificate', 'transcript', 'marksheet', 'mark sheet', 'ssc', 'hsc', 'admit card', 'শিক্ষা']),
  DocCategory(code: 'health', en: 'Medical Reports', bn: 'চিকিৎসা', restricted: true, reviewRequired: true, keywords: ['prescription', 'medical report', 'lab report', 'diagnostic', 'hospital', 'ব্যবস্থাপত্র']),
  DocCategory(code: 'bank', en: 'Bank', bn: 'ব্যাংক', restricted: true, keywords: ['bank statement', 'statement of account', 'cheque', 'ব্যাংক']),
  DocCategory(code: 'tax', en: 'Tax', bn: 'কর', perYear: true, keywords: ['tax return', 'e-return', 'return acknowledgement', 'আয়কর']),
  DocCategory(code: 'property', en: 'Property', bn: 'সম্পত্তি', keywords: ['khatian', 'mutation', 'খতিয়ান', 'নামজারি']),
  DocCategory(code: 'insurance', en: 'Insurance', bn: 'বীমা', keywords: ['insurance', 'policy no', 'বীমা']),
  DocCategory(code: 'travel', en: 'Travel', bn: 'ভ্রমণ', keywords: ['travel', 'itinerary', 'ভ্রমণ']),
  DocCategory(code: 'family', en: 'Family', bn: 'পরিবার', keywords: ['family', 'পরিবার']),
  DocCategory(code: 'trade-docs', en: 'LC & Import Docs', bn: 'এলসি ও আমদানি নথি', perYear: true, keywords: ['bill of exchange', 'letter of credit', 'l/c no', 'lc no', 'l/c', 'commercial invoice', 'packing list', 'bill of lading', 'b/l no', 'proforma invoice', 'pro-forma invoice', 'certificate of origin', 'shipping documents', 'shipping advice', 'insurance cover note', 'lca', 'এলসি', 'ঋণপত্র', 'বিল অব এক্সচেঞ্জ']),
  DocCategory(code: 'receipts', en: 'Receipts & Bills', bn: 'রসিদ ও বিল', perYear: true, keywords: ['receipt', 'invoice', 'bill', 'bills', 'রসিদ', 'বিল']),
  DocCategory(code: 'letterhead', en: 'Letterhead & Pad', bn: 'লেটারহেড ও প্যাড', keywords: ['letterhead', 'letter head', 'letter pad', 'company pad', 'office pad', 'লেটারহেড', 'লেটার হেড', 'লেটার প্যাড', 'প্যাড'], nameKeywords: ['pad', 'lh']),
  DocCategory(code: 'seal-signature', en: 'Seal & Signature', bn: 'সিল ও স্বাক্ষর', keywords: ['specimen signature', 'signature specimen', 'signature card', 'company seal', 'common seal', 'office seal', 'rubber stamp', 'নমুনা স্বাক্ষর', 'সিলমোহর', 'সীলমোহর'], nameKeywords: ['seal', 'stamp', 'signature', 'sign', 'sig', 'signatory', 'সিল', 'সীল', 'মোহর', 'স্বাক্ষর', 'দস্তখত']),
  DocCategory(code: otherCode, en: 'Other Documents', bn: 'অন্যান্য ডকুমেন্ট', keywords: []),
];

const companyCategories = <DocCategory>[
  DocCategory(code: 'bida', en: 'BIDA', bn: 'বিডা', keywords: ['bida', 'investment development authority', 'বিডা']),
  DocCategory(code: 'rjsc', en: 'RJSC', bn: 'আরজেএসসি', keywords: ['rjsc', 'joint stock', 'incorporation', 'memorandum', 'articles of association', 'যৌথ মূলধন']),
  DocCategory(code: 'bin', en: 'BIN (VAT)', bn: 'বিআইএন', keywords: ['bin', 'vat registration', 'mushak', 'মূসক', 'business identification', 'বিআইএন']),
  DocCategory(code: 'trade-license', en: 'Trade License', bn: 'ট্রেড লাইসেন্স', perYear: true, keywords: ['trade lic', 'trade license', 'trade licence', 'tradelicense', 'ট্রেড লাইসেন্স', 'ট্রেড লাইসেন্স', 'trad/', 'ট্রেড লাইসেন্স সনদ']),
  DocCategory(code: 'wholesale-license', en: 'Wholesale License', bn: 'পাইকারি লাইসেন্স', keywords: ['wholesale lic', 'wholesale license', 'wholesale licence', 'পাইকারি']),
  DocCategory(code: 'import-license', en: 'Import License', bn: 'আমদানি লাইসেন্স', keywords: ['import lic', 'import license', 'import licence', 'আমদানি']),
  DocCategory(code: 'irc', en: 'IRC', bn: 'আইআরসি', keywords: ['irc', 'import registration certificate']),
  DocCategory(code: 'factory-license', en: 'Factory License', bn: 'কারখানা লাইসেন্স', keywords: ['factory lic', 'factory license', 'factory licence', 'কারখানা']),
  DocCategory(code: 'fire-license', en: 'Fire License', bn: 'ফায়ার লাইসেন্স', keywords: ['fire lic', 'fire license', 'fire licence', 'fire service', 'civil defence', 'ফায়ার', 'অগ্নি']),
  DocCategory(code: 'bsti', en: 'BSTI', bn: 'বিএসটিআই', keywords: ['bsti', 'standards and testing', 'বিএসটিআই']),
  DocCategory(code: 'formulation-license', en: 'Formulation License', bn: 'ফর্মুলেশন লাইসেন্স', keywords: ['formulation lic', 'formulation license', 'formulation licence', 'ফর্মুলেশন']),
  DocCategory(code: 'advertisement-license', en: 'Advertisement License', bn: 'বিজ্ঞাপন লাইসেন্স', keywords: ['advertisement lic', 'advertisement license', 'advertisement licence', 'বিজ্ঞাপন']),
  DocCategory(code: 'trademark', en: 'Trademark', bn: 'ট্রেডমার্ক', keywords: ['trademark', 'trade mark', 'ট্রেডমার্ক']),
  DocCategory(code: 'membership', en: 'Membership', bn: 'সদস্যপদ', keywords: ['membership', 'chamber', 'association certificate', 'সদস্যপদ']),
  DocCategory(code: 'other-licenses', en: 'Other Licenses', bn: 'অন্যান্য লাইসেন্স', keywords: ['license', 'licence', 'লাইসেন্স']),
  ...personalCategories,
];

List<DocCategory> categoriesFor(String workspaceKind) =>
    workspaceKind == 'personal' ? personalCategories : companyCategories;

DocCategory categoryByCode(List<DocCategory> list, String code) =>
    list.firstWhere((c) => c.code == code, orElse: () => list.firstWhere((c) => c.code == otherCode));
