import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/domain/categories.dart';
import 'package:smartdocs/domain/classifier.dart';

void main() {
  final now = DateTime(2026, 12, 20);
  Classification c(String name, [String text = '']) =>
      classify(fileName: name, text: text, categories: companyCategories, now: now);

  test('category codes match the shared contract templates', () {
    for (final (file, list) in [
      ('bd-company-compliance.json', companyCategories),
      ('personal.json', personalCategories),
    ]) {
      final json = jsonDecode(File('../../packages/contracts/templates/$file').readAsStringSync()) as Map<String, dynamic>;
      final codes = [for (final c in json['categories'] as List) (c as Map)['code']];
      expect(list.map((c) => c.code).toList(), codes, reason: file);
      for (final c in json['categories'] as List) {
        final m = c as Map;
        final ours = list.firstWhere((x) => x.code == m['code']);
        expect(ours.restricted, m['restricted'] ?? false, reason: '${m['code']} restricted');
      }
    }
  });

  test('file name alone files a trade license under its year with high confidence', () {
    final r = c('Trade_License_2026.pdf');
    expect(r.category.code, 'trade-license');
    expect(r.year, '2026');
    expect(shouldAutoFile(r), isTrue);
  });

  test('Bangla text with Bangla digits is understood', () {
    final r = c('scan_0098.jpg', 'ঢাকা উত্তর সিটি কর্পোরেশন\nট্রেড লাইসেন্স ২০২৬-২০২৭\nমেয়াদ: ৩০/০৬/২০২৭');
    expect(r.category.code, 'trade-license');
    expect(r.year, '2026');
    expect(r.expiry, DateTime(2027, 6, 30));
  });

  test('English expiry phrases with month names', () {
    final r = c('certificate.pdf', 'Bangladesh Standards and Testing Institution ... Valid till 15 March 2027');
    expect(r.category.code, 'bsti');
    expect(r.expiry, DateTime(2027, 3, 15));
  });

  test('short keywords match whole words only', () {
    expect(c('printing_invoice.pdf').category.code, 'receipts');
    expect(c('TIN_certificate.pdf').category.code, 'tin');
  });

  test('unknown files go to review, never auto-filed', () {
    final r = c('photo_2026-11-03.jpg');
    expect(r.category.code, otherCode);
    expect(shouldAutoFile(r), isFalse);
  });

  test('NID always waits for a person, however sure', () {
    final r = c('NID_front.jpg', 'জাতীয় পরিচয়পত্র National ID Card');
    expect(r.category.code, 'nid');
    expect(r.confidence, greaterThanOrEqualTo(85));
    expect(shouldAutoFile(r), isFalse);
  });

  test('two equally likely categories lower confidence', () {
    final r = c('Fire_license_and_Factory_license.pdf');
    expect(r.confidence, lessThan(autoFileThreshold));
  });

  test('suggested names are readable, specific and keep the extension', () {
    DocCategory cat(String code) => companyCategories.firstWhere((c) => c.code == code);
    String n(String code, String file, [String? year]) =>
        suggestedName(category: cat(code), originalName: file, year: year);
    expect(n('trade-license', 'IMG-20261220-WA0012.JPG', '2026'), 'Trade License - 2026.jpg');
    expect(n('deed', 'PLOT 2 DEED 2023-2029 Document_2025-03-17.pdf', '2023'), 'Deed & Dolil - Plot 2 - 2023-2029.pdf');
    expect(n('passport', 'JOHN PASSPORT 2025-03-17_114247.pdf', '2025'), 'Passport - John - 2025-03-17.pdf');
    expect(n('bank', 'ABC BNK.pdf'), 'Bank - ABC BNK.pdf');
    expect(n('seal-signature', 'MD SIR SIGNATURE copy.png'), 'Seal & Signature - MD SIR.png');
    expect(n('letterhead', 'Example_Traders_Letterhead.docx'), 'Letterhead & Pad - Example Traders.docx');
    expect(n('receipts', 'Acme UK 1234-26 Scan2026-07-14_154448.pdf', '2026'), 'Receipts & Bills - Acme UK 1234 26 - 2026-07-14.pdf');
    final other = companyCategories.firstWhere((c) => c.code == otherCode);
    expect(suggestedName(workspace: 'X', category: other, originalName: 'a.pdf'), 'a.pdf');
    final taken = {'Deed & Dolil - 2023.pdf', 'Deed & Dolil - 2023 (2).pdf'};
    expect(uniqueName('Deed & Dolil - 2023.pdf', taken.contains), 'Deed & Dolil - 2023 (3).pdf');
    expect(uniqueName('Bank.pdf', taken.contains), 'Bank.pdf');
  });

  test('WhatsApp media names are recognised', () {
    expect(looksLikeWhatsApp('IMG-20261220-WA0012.jpg', 'IMG-20261220-WA0012.jpg'), isTrue);
    expect(looksLikeWhatsApp('scan.pdf', 'Downloads/WhatsApp Documents/scan.pdf'), isTrue);
    expect(looksLikeWhatsApp('scan.pdf', 'Downloads/scan.pdf'), isFalse);
  });

  test('a bare "license" is never auto-filed', () {
    final r = c('license_scan.pdf');
    expect(r.category.code, 'other-licenses');
    expect(shouldAutoFile(r), isFalse);
  });

  test('dates: numeric, ISO and invalid', () {
    expect(parseFirstDate('31-12-2026'), DateTime(2026, 12, 31));
    expect(parseFirstDate('2027.01.05'), DateTime(2027, 1, 5));
    expect(parseFirstDate('31/02/2026'), isNull);
  });

  test('business includes personal codes and vCard plus sensitive personal documents', () {
    expect(companyCategories.map((c)=>c.code), containsAll(personalCategories.map((c)=>c.code)));
    for (final pair in {'id.vcf':'visiting-card','passport.pdf':'passport','জন্ম নিবন্ধন.pdf':'birth',
        'marriage_certificate.jpg':'marriage','dolil.pdf':'deed','visa.pdf':'visa','air_ticket.pdf':'ticket',
        'TIN_certificate.pdf':'tin','electric_bill.pdf':'receipts'}.entries) {
      final result = classify(fileName:pair.key,categories:personalCategories);
      expect(result.category.code,pair.value, reason:pair.key);
      if (result.category.restricted) expect(shouldAutoFile(result),isFalse);
    }
  });

  test('letterhead, company pad, seal and signature files are recognised', () {
    expect(c('Example_Letterhead_2026.pdf').category.code, 'letterhead');
    expect(c('company pad.jpg').category.code, 'letterhead');
    expect(c('লেটার প্যাড.png').category.code, 'letterhead');
    expect(c('MD_Seal.png').category.code, 'seal-signature');
    expect(c('signature MD.png').category.code, 'seal-signature');
    expect(c('অফিস সিল.jpg').category.code, 'seal-signature');
    expect(c('scan.jpg', 'Specimen Signature of the Managing Director').category.code, 'seal-signature');
    expect(shouldAutoFile(c('Example_Letterhead_2026.pdf')), isTrue);
  });

  test('a "signature" line inside a document does not make it a signature', () {
    final r = c('Trade_License_2026.pdf', 'Trade License 2026 ... Authorised signature and seal of the officer');
    expect(r.category.code, 'trade-license');
    expect(c('signed_agreement.pdf').category.code, isNot('seal-signature'));
    expect(c('design_brief.pdf').category.code, isNot('seal-signature'));
  });

  test('a scanned blank pad with only contact lines goes to Letterhead for review', () {
    final r = c('Scan_20261221.pdf', 'EXAMPLE TRADING LTD\nHead Office: Dhaka\nPhone: 0000 000000\nEmail: info@example.com\nwww.example.com');
    expect(r.category.code, 'letterhead');
    expect(shouldAutoFile(r), isFalse);
    // Personal vaults have the same two folders.
    final p = classify(fileName: 'My signature.png', categories: personalCategories, now: now);
    expect(p.category.code, 'seal-signature');
  });

  test('LC and import papers go to LC & Import Docs, not TIN or BIN', () {
    const text = 'BILL OF EXCHANGE No. 0001/TEST For USD 1,000.00 drawn under L/C NO. 123456 '
        'TIN NO. 0000-0000-0000, VAT NO. 000000000-0000 COMMERCIAL INVOICE PACKING LIST';
    for (final list in [companyCategories, personalCategories]) {
      final r = classify(fileName: 'SAMPLE GOODS_2025-04-06.pdf', text: text, categories: list, now: now);
      expect(r.category.code, 'trade-docs');
    }
  });
}
