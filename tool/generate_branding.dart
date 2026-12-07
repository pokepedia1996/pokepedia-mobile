// Generates the launcher-icon and splash sources under `branding/` from the
// Toplo wordmark in `branding/source/` (exported from the `Toplo · Logo Final`
// frame in pen.dev).
//
// Run after changing the brand:
//   dart run tool/generate_branding.dart
//   dart run flutter_launcher_icons
//   dart run flutter_native_splash:create
//
// The outputs are build inputs for `flutter_launcher_icons` and
// `flutter_native_splash`, not bundled assets — nothing here ships inside the
// app, so they live outside `assets/`.
import 'dart:io';
import 'dart:math';

import 'package:image/image.dart' as img;

/// Ink letters, for light backgrounds.
const _logo = 'branding/source/toplo-logo.png';

/// Cream letters, for the dark theme.
const _logoDark = 'branding/source/toplo-logo-krem.png';

/// The icon frame's background in the logo sheet.
final _iconBackground = img.ColorRgb8(0xF4, 0xF0, 0xE4);

img.Image _load(String path) {
  final file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('missing source: $path');
    exit(1);
  }
  final decoded = img.decodePng(file.readAsBytesSync());
  if (decoded == null) {
    stderr.writeln('could not decode: $path');
    exit(1);
  }
  return decoded;
}

/// Writes [source], scaled to [width] with its aspect kept, centred on a
/// [canvas]-square over [background] when one is given and transparency when
/// not. [safeCircle] is the diameter a round mask keeps; the wordmark's corners
/// must stay inside it.
void _write(
  String path,
  img.Image source, {
  required int canvas,
  required int width,
  int? safeCircle,
  img.Color? background,
}) {
  final scaled = img.copyResize(
    source,
    width: width,
    interpolation: img.Interpolation.average,
  );
  final limit = safeCircle ?? canvas * sqrt2;
  if (sqrt(pow(scaled.width, 2) + pow(scaled.height, 2)) > limit) {
    stderr.writeln('$path: wordmark would be cut by the mask');
    exit(1);
  }
  final out = img.Image(width: canvas, height: canvas, numChannels: 4);
  if (background != null) {
    img.fill(out, color: background);
  }
  img.compositeImage(
    out,
    scaled,
    dstX: ((canvas - scaled.width) / 2).round(),
    dstY: ((canvas - scaled.height) / 2).round(),
  );
  File(path).writeAsBytesSync(img.encodePng(out));
  stdout.writeln('wrote $path (${out.width}x${out.height})');
}

void main() {
  final logo = _load(_logo);
  final logoDark = _load(_logoDark);

  // iOS and legacy Android take one opaque square; the platform masks its own
  // corners over it.
  _write(
    'branding/app-icon.png',
    logo,
    canvas: 1024,
    width: 732,
    background: _iconBackground,
  );

  // Android's adaptive foreground is masked to a 66dp circle at worst, out of
  // a 108dp canvas.
  _write(
    'branding/app-icon-foreground.png',
    logo,
    canvas: 1024,
    width: 469,
    safeCircle: 625,
  );

  // The splash composites over the theme's own background colour, so the
  // wordmark travels alone.
  _write('branding/splash-mark.png', logo, canvas: 512, width: 480);
  _write('branding/splash-mark-dark.png', logoDark, canvas: 512, width: 480);

  // Android 12 hands the splash a 1152px canvas and shows the middle 768 of
  // it inside a circle.
  for (final (path, source) in [
    ('branding/splash-icon-android12.png', logo),
    ('branding/splash-icon-android12-dark.png', logoDark),
  ]) {
    _write(path, source, canvas: 1152, width: 600, safeCircle: 768);
  }
}
