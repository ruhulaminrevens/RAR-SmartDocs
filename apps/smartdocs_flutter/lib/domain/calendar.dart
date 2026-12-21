/// Calendar reminders for document expiry dates, as an .ics file that
/// Google Calendar, Outlook and phone calendars can import.
library;

class ExpiryReminder {
  const ExpiryReminder({required this.id, required this.title, required this.expiry, this.detail = ''});

  final String id;
  final String title;
  final DateTime expiry;
  final String detail;
}

String _escape(String s) => s
    .replaceAll(r'\', r'\\')
    .replaceAll(';', r'\;')
    .replaceAll(',', r'\,')
    .replaceAll(RegExp(r'\r?\n'), r'\n');

String _day(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

String _stamp(DateTime d) {
  final u = d.toUtc();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${_day(u)}T${two(u.hour)}${two(u.minute)}${two(u.second)}Z';
}

/// Lines longer than 75 bytes are folded, as the calendar format requires.
String _fold(String line) {
  final units = line.runes.toList();
  final out = StringBuffer();
  var count = 0;
  for (final r in units) {
    final ch = String.fromCharCode(r);
    final size = r < 0x80 ? 1 : r < 0x800 ? 2 : r < 0x10000 ? 3 : 4;
    if (count + size > 74) {
      out.write('\r\n ');
      count = 1;
    }
    out.write(ch);
    count += size;
  }
  return out.toString();
}

/// One all-day event on each expiry date, with alerts 30 days and 7 days
/// before. Re-importing the same file updates events instead of doubling
/// them, because each event keeps the document's id.
String buildExpiryCalendar(List<ExpiryReminder> items, {required DateTime now}) {
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//RAR SmartDocs//Expiry reminders//EN',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
  ];
  for (final r in items) {
    final next = DateTime(r.expiry.year, r.expiry.month, r.expiry.day + 1);
    final summary = 'মেয়াদ শেষ: ${r.title}';
    lines.addAll([
      'BEGIN:VEVENT',
      'UID:${r.id}@smartdocs.freebangla.com',
      'DTSTAMP:${_stamp(now)}',
      'DTSTART;VALUE=DATE:${_day(r.expiry)}',
      'DTEND;VALUE=DATE:${_day(next)}',
      'SUMMARY:${_escape(summary)}',
      if (r.detail.isNotEmpty) 'DESCRIPTION:${_escape(r.detail)}',
      'TRANSP:TRANSPARENT',
      for (final before in const [30, 7]) ...[
        'BEGIN:VALARM',
        'ACTION:DISPLAY',
        'DESCRIPTION:${_escape('$before দিন পরে মেয়াদ শেষ: ${r.title}')}',
        'TRIGGER:-P${before}D',
        'END:VALARM',
      ],
      'END:VEVENT',
    ]);
  }
  lines.add('END:VCALENDAR');
  return '${lines.map(_fold).join('\r\n')}\r\n';
}
