import 'package:flutter/services.dart';

/// Resolve bundled fonts on any host, without developer-specific SDK paths.
Future<void> loadPreviewFonts({bool testAliases = false}) async {
  if (!const bool.fromEnvironment('CAPTURE_UI')) return;
  final fonts = {
    'PaxFoxRoboto': 'assets/fonts/Roboto-Regular.ttf',
    'MaterialIcons': 'fonts/MaterialIcons-Regular.otf',
    'packages/font_awesome_flutter/FontAwesomeBrands': 'packages/font_awesome_flutter/lib/fonts/Font-Awesome-7-Brands-Regular-400.otf',
    'packages/font_awesome_flutter/FontAwesomeSolid': 'packages/font_awesome_flutter/lib/fonts/Font-Awesome-7-Free-Solid-900.otf',
    if (testAliases) ...{
      'Roboto': 'assets/fonts/Roboto-Regular.ttf',
      'Ahem': 'assets/fonts/Roboto-Regular.ttf',
    },
  };
  for (final font in fonts.entries) {
    await (FontLoader(font.key)..addFont(rootBundle.load(font.value))).load();
  }
}
