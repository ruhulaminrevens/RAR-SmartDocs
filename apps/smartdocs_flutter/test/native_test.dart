import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:smartdocs/native_main.dart' as native;

void main(){
  test('native persistence, conflicts and read-only folder discovery',()async{
    final dir=await Directory.systemTemp.createTemp('vault');
    addTearDown(()=>dir.delete(recursive:true));
    final a=native.NativeVault(dir);
    a.writeSetting('index','1');
    a.writeSetting('index','2');
    await a.saveOriginal('../id',Uint8List.fromList([1]));
    final b=native.NativeVault(dir);
    expect(b.readSetting('index'),'2');
    expect(await b.loadOriginal('../id'),[1]);
    await expectLater(b.saveOriginal('../id',Uint8List.fromList([2])),throwsStateError);
    expect(await b.loadOriginal('../id'),[1]);
    final pdf=await File.fromUri(dir.uri.resolve('a.PDF')).writeAsBytes([42]);
    await File.fromUri(dir.uri.resolve('.hidden.jpg')).writeAsBytes([33]);
    await File.fromUri(dir.uri.resolve('a.txt')).writeAsBytes([4]);
    if(!Platform.isWindows) await Link.fromUri(dir.uri.resolve('alias.pdf')).create(pdf.path);
    expect((await native.readBatch([dir])).single.name,'a.PDF');
    expect(await pdf.readAsBytes(),[42]);
  });
}
