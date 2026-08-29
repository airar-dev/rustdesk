import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AIRAR logo assets are bundled for all theme fallbacks', () async {
    for (final asset in const [
      'assets/icon.png',
      'assets/logo.png',
      'assets/logo_light.png',
      'assets/logo_dark.png',
    ]) {
      expect((await rootBundle.load(asset)).lengthInBytes, greaterThan(0));
    }
  });
}
