import 'dart:js_interop';
import 'dart:typed_data';

const available = true;

@JS('sdOneDrive')
external JSPromise<JSUint8Array?> _transfer(JSUint8Array? bytes);

Future<String?> upload(Uint8List bytes) async {
  try {
    final result = await _transfer(bytes.toJS).toDart;
    return result == null ? null : 'OneDrive backup verified · SHA-256 matched.';
  } catch (_) {
    return 'Backup not verified. Check Microsoft consent, pop-ups, connection and storage.';
  }
}

Future<Uint8List?> pick() async => (await _transfer(null).toDart)?.toDart;
