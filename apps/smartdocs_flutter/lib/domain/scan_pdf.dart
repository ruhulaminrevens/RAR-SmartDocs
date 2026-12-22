import 'dart:convert';
import 'dart:typed_data';

/// One photographed page: a JPEG and its pixel size.
class ScanPage {
  const ScanPage({required this.jpeg, required this.width, required this.height});

  final Uint8List jpeg;
  final int width;
  final int height;
}

/// Joins photographed pages into one PDF, one page per photo.
///
/// Every page is 595 points wide (A4 width) and as tall as the photo's shape
/// needs, so nothing is cropped or stretched. The JPEG bytes go in as they
/// are (DCTDecode), so the PDF is barely bigger than the photos.
Uint8List buildImagePdf(List<ScanPage> pages) {
  if (pages.isEmpty) throw ArgumentError('No pages to join.');
  final out = BytesBuilder(copy: false);
  final offsets = <int>[];
  void raw(String s) => out.add(latin1.encode(s));
  void obj(String body) {
    offsets.add(out.length);
    raw('${offsets.length} 0 obj\n$body\nendobj\n');
  }

  raw('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');
  // 1: catalog, 2: page tree, then three objects per page.
  final kids = [for (var i = 0; i < pages.length; i++) '${3 + i * 3} 0 R'].join(' ');
  obj('<< /Type /Catalog /Pages 2 0 R >>');
  obj('<< /Type /Pages /Kids [$kids] /Count ${pages.length} >>');
  for (var i = 0; i < pages.length; i++) {
    final p = pages[i];
    if (p.width <= 0 || p.height <= 0) throw ArgumentError('Page ${i + 1} has no size.');
    const w = 595.0;
    final h = (w * p.height / p.width).clamp(100.0, 14400.0);
    final page = 3 + i * 3, content = page + 1, image = page + 2;
    final draw = 'q ${w.toStringAsFixed(2)} 0 0 ${h.toStringAsFixed(2)} 0 0 cm /Im$i Do Q';
    obj('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${w.toStringAsFixed(2)} ${h.toStringAsFixed(2)}] '
        '/Resources << /XObject << /Im$i $image 0 R >> >> /Contents $content 0 R >>');
    obj('<< /Length ${draw.length} >>\nstream\n$draw\nendstream');
    offsets.add(out.length);
    raw('$image 0 obj\n<< /Type /XObject /Subtype /Image /Width ${p.width} /Height ${p.height} '
        '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${p.jpeg.length} >>\nstream\n');
    out.add(p.jpeg);
    raw('\nendstream\nendobj\n');
  }
  final xref = out.length;
  raw('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    raw('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  raw('trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return out.takeBytes();
}

/// One A4 page (portrait, or landscape for a wide picture) with [page]
/// centred inside a small margin. The JPEG goes in untouched, so the PDF
/// keeps every pixel of the picture; only the page around it is A4.
Uint8List buildA4Pdf(ScanPage page, {double margin = 14}) {
  if (page.width <= 0 || page.height <= 0) throw ArgumentError('The picture has no size.');
  final landscape = page.width > page.height;
  final pw = landscape ? 841.89 : 595.28, ph = landscape ? 595.28 : 841.89;
  final k = [(pw - 2 * margin) / page.width, (ph - 2 * margin) / page.height].reduce((a, b) => a < b ? a : b);
  final w = page.width * k, h = page.height * k;
  final x = (pw - w) / 2, y = (ph - h) / 2;
  final out = BytesBuilder(copy: false);
  final offsets = <int>[];
  void raw(String s) => out.add(latin1.encode(s));
  void obj(String body) {
    offsets.add(out.length);
    raw('${offsets.length} 0 obj\n$body\nendobj\n');
  }

  String n(double v) => v.toStringAsFixed(2);
  raw('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');
  obj('<< /Type /Catalog /Pages 2 0 R >>');
  obj('<< /Type /Pages /Kids [3 0 R] /Count 1 >>');
  final draw = 'q ${n(w)} 0 0 ${n(h)} ${n(x)} ${n(y)} cm /Im0 Do Q';
  obj('<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${n(pw)} ${n(ph)}] '
      '/Resources << /XObject << /Im0 5 0 R >> >> /Contents 4 0 R >>');
  obj('<< /Length ${draw.length} >>\nstream\n$draw\nendstream');
  offsets.add(out.length);
  raw('5 0 obj\n<< /Type /XObject /Subtype /Image /Width ${page.width} /Height ${page.height} '
      '/ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${page.jpeg.length} >>\nstream\n');
  out.add(page.jpeg);
  raw('\nendstream\nendobj\n');
  final xref = out.length;
  raw('xref\n0 ${offsets.length + 1}\n0000000000 65535 f \n');
  for (final o in offsets) {
    raw('${o.toString().padLeft(10, '0')} 00000 n \n');
  }
  raw('trailer\n<< /Size ${offsets.length + 1} /Root 1 0 R >>\nstartxref\n$xref\n%%EOF\n');
  return out.takeBytes();
}

/// "Scan 21 Dec 2026, 10-15.pdf"
String scanFileName(DateTime t) {
  const months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  String two(int n) => n.toString().padLeft(2, '0');
  return 'Scan ${t.day} ${months[t.month - 1]} ${t.year}, ${two(t.hour)}-${two(t.minute)}.pdf';
}
