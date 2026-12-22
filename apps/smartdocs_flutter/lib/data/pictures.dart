part of 'local_vault.dart';

/// The profile photo and the vault logos of this account. Small PNGs kept on
/// this device next to the originals; they are never uploaded.
extension PictureStore on LiveRepository {
  /// The slot of the person's own photo; a vault's logo uses the vault id.
  static const profileSlot = 'profile';

  String _pictureKey(String slot) => 'picture.v1.$_actor.$slot';

  bool hasPicture(String slot) => (bridge.readSetting(_pictureKey(slot)) ?? '').isNotEmpty;

  /// The picture when it is in memory. Otherwise starts reading it and tells
  /// the screens when it is there.
  Uint8List? picture(String slot) {
    final blob = bridge.readSetting(_pictureKey(slot)) ?? '';
    if (blob.isEmpty) return null;
    final ready = _pictures[blob];
    if (ready == null && _pictureReads.add(blob)) unawaited(_readPicture(blob));
    return ready;
  }

  Future<void> _readPicture(String blob) async {
    try {
      final bytes = await bridge.loadOriginal(blob);
      if (bytes == null || _disposed) return;
      _pictures[blob] = bytes;
      _changed();
    } catch (_) {
      // The initials stay when device storage cannot be read.
    }
  }

  /// Keeps [png] for [slot], or takes the picture away when null.
  Future<void> setPicture(String slot, Uint8List? png) async {
    final key = _pictureKey(slot);
    final old = bridge.readSetting(key) ?? '';
    final blob = png == null ? '' : '$key.${sha256.convert(png).toString().substring(0, 16)}';
    if (blob == old) return;
    if (png != null) {
      await bridge.saveOriginal(blob, png);
      _pictures[blob] = png;
    }
    bridge.writeSetting(key, blob);
    if (old.isNotEmpty) {
      _pictures.remove(old);
      _pictureReads.remove(old);
      await bridge.deleteOriginal(old);
    }
    _changed();
  }
}
