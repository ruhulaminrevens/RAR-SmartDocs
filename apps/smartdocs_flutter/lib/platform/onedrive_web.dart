import 'dart:js_interop';
import 'dart:typed_data';

const available = true;

@JS('sdOneDrive')
external JSPromise<JSUint8Array?> _transfer(JSUint8Array? bytes);

Future<bool> upload(Uint8List bytes) async =>
    (await _transfer(bytes.toJS).toDart) != null;

Future<Uint8List?> pick() async => (await _transfer(null).toDart)?.toDart;
