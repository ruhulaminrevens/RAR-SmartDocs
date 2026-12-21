import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/native_main.dart' as native;

void main() {
  test('native persistence, conflicts and read-only folder discovery', () async {
    final dir = await Directory.systemTemp.createTemp('vault');
    addTearDown(() => dir.delete(recursive: true));

    final a = native.NativeVault(dir);
    a.writeSetting('index', '1');
    a.writeSetting('index', '2');
    await a.saveOriginal('../id', Uint8List.fromList([1]));

    final b = native.NativeVault(dir);
    expect(b.readSetting('index'), '2');
    expect(await b.loadOriginal('../id'), [1]);
    await expectLater(b.saveOriginal('../id', Uint8List.fromList([2])), throwsStateError);
    expect(await b.loadOriginal('../id'), [1]);

    // Verify new PlatformBridge offline capabilities stay honest, and native SDEC AES-256-GCM works.
    expect(b.oneDriveConfigured, isFalse);
    expect(await b.storageQuota(), isNull);
    await expectLater(b.oneDriveSignIn(), throwsUnsupportedError);
    final secret = Uint8List.fromList([1, 2, 3, 4, 5]);
    final sealed = await b.encryptBackup(secret, 'NativePass#2026');
    expect(await b.decryptBackup(sealed, 'NativePass#2026'), secret);
    await expectLater(b.decryptBackup(sealed, 'WrongPass#9999'), throwsFormatException);

    // Allowed root file, hidden file, unsupported extension, symlink, nested folder & blocked folder.
    final pdf = await File.fromUri(dir.uri.resolve('a.PDF')).writeAsBytes([42]);
    await File.fromUri(dir.uri.resolve('.hidden.jpg')).writeAsBytes([33]);
    await File.fromUri(dir.uri.resolve('a.txt')).writeAsBytes([4]);
    if (!Platform.isWindows) {
      await Link.fromUri(dir.uri.resolve('alias.pdf')).create(pdf.path);
    }

    final whatsappDir = await Directory.fromUri(dir.uri.resolve('WhatsApp Images/')).create();
    await File.fromUri(whatsappDir.uri.resolve('IMG-001.jpg')).writeAsBytes([7, 8]);

    final blockedDir = await Directory.fromUri(dir.uri.resolve('AppData/')).create();
    await File.fromUri(blockedDir.uri.resolve('secret.pdf')).writeAsBytes([99]);

    final hiddenDir = await Directory.fromUri(dir.uri.resolve('.git/')).create();
    await File.fromUri(hiddenDir.uri.resolve('ignored.pdf')).writeAsBytes([88]);

    final batch = await native.readBatch([dir]);
    expect(batch.map((f) => f.path).toSet(), {'a.PDF', 'WhatsApp Images/IMG-001.jpg'});
    expect(batch.every((f) => !f.path.contains(dir.path)), isTrue);
    expect(await pdf.readAsBytes(), [42]);
  });
}
