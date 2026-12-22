import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../data/local_vault.dart';
import '../../theme/tokens.dart';

/// Up to two letters that stand for [name] when there is no picture.
String initialsOf(String name) {
  final words = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty && RegExp(r'[A-Za-z\u0980-\u09FF]').hasMatch(w[0])).toList();
  if (words.isEmpty) return 'SD';
  final first = String.fromCharCode(words.first.runes.first);
  final second = words.length > 1 ? String.fromCharCode(words[1].runes.first) : '';
  return (first + second).toUpperCase();
}

/// A vault's own logo, or its first letter on the brand gradient.
class SpaceLogo extends StatelessWidget {
  const SpaceLogo({super.key, required this.repository, required this.space, this.size = 32});

  final LiveRepository repository;
  final VaultSpace space;
  final double size;

  @override
  Widget build(BuildContext context) {
    final png = repository.picture(space.id);
    final radius = BorderRadius.circular(size * 0.28);
    if (png != null) {
      // White behind it, since most logos are drawn for white paper.
      return Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(size * 0.06),
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: Colors.white, borderRadius: radius, border: Border.all(color: Palette.of(context).line)),
        child: Image.memory(png, fit: BoxFit.contain, gaplessPlayback: true, excludeFromSemantics: true),
      );
    }
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(gradient: AppGradients.brand, borderRadius: radius),
      child: ExcludeSemantics(
        child: Text(
          initialsOf(space.name).characters.first,
          style: TextStyle(fontFamily: AppFonts.display, fontFamilyFallback: AppFonts.fallback, fontSize: size * 0.44, fontWeight: FontWeight.w700, color: Colors.white),
        ),
      ),
    );
  }
}

/// The person's photo in a brand ring, or their initials.
class ProfileAvatar extends StatelessWidget {
  const ProfileAvatar({super.key, required this.name, this.repository, this.size = 32});

  final String name;

  /// Null in the demo, which has no photo.
  final LiveRepository? repository;
  final double size;

  @override
  Widget build(BuildContext context) {
    final png = repository?.picture(PictureStore.profileSlot);
    return Semantics(
      label: name,
      child: Container(
        width: size,
        height: size,
        padding: EdgeInsets.all(math.max(2, size * 0.04)),
        decoration: const BoxDecoration(shape: BoxShape.circle, gradient: AppGradients.brand),
        child: Container(
          alignment: Alignment.center,
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: Palette.of(context).selection, shape: BoxShape.circle),
          child: png != null
              ? Image.memory(png, width: size, height: size, fit: BoxFit.cover, gaplessPlayback: true, excludeFromSemantics: true)
              : ExcludeSemantics(
                  child: Text(initialsOf(name), style: TextStyle(fontWeight: FontWeight.w600, fontSize: size * 0.4)),
                ),
        ),
      ),
    );
  }
}

const _side = 256;

/// Makes a small square PNG of a picked picture: a photo is cropped to its
/// middle, a logo is kept whole.
Future<Uint8List> squarePicture(Uint8List bytes, {required bool logo}) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
  // Decoded small, so a phone photo does not fill the memory.
  final codec = await ui.instantiateImageCodecWithSize(buffer, getTargetSize: (w, h) {
    final scale = _side / (logo ? math.max(w, h) : math.min(w, h));
    if (scale >= 1) return ui.TargetImageSize(width: w, height: h);
    return ui.TargetImageSize(width: math.max(1, (w * scale).round()), height: math.max(1, (h * scale).round()));
  });
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  final recorder = ui.PictureRecorder();
  final w = image.width.toDouble(), h = image.height.toDouble();
  final fit = _side / (logo ? math.max(w, h) : math.min(w, h));
  final canvas = Canvas(recorder)..clipRect(const Rect.fromLTWH(0, 0, _side * 1.0, _side * 1.0));
  canvas.drawImageRect(
    image,
    Rect.fromLTWH(0, 0, w, h),
    Rect.fromCenter(center: const Offset(_side / 2, _side / 2), width: w * fit, height: h * fit),
    Paint()..filterQuality = FilterQuality.medium,
  );
  final drawing = recorder.endRecording();
  final small = await drawing.toImage(_side, _side);
  final png = await small.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  drawing.dispose();
  small.dispose();
  return png!.buffer.asUint8List();
}

/// Lets the person pick a picture for [slot] and keeps it on this device.
Future<String?> choosePicture(LiveRepository repository, String slot) async {
  final logo = slot != PictureStore.profileSlot;
  final Uint8List? bytes;
  try {
    bytes = await repository.bridge.pickPicture();
  } catch (_) {
    return 'ছবিটা নেওয়া যায়নি। ১৫ MB-র ছোট JPG বা PNG দিন।';
  }
  if (bytes == null) return null;
  final Uint8List png;
  try {
    png = await squarePicture(bytes, logo: logo);
  } catch (_) {
    return 'এই ছবিটা পড়া যাচ্ছে না। JPG, PNG বা WebP দিন।';
  }
  await repository.setPicture(slot, png);
  return logo ? 'Logo বসানো হয়েছে।' : 'Profile photo বসানো হয়েছে।';
}
