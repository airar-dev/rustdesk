import 'package:flutter_hbb/airar/airar_branding.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('managed UI text uses AIRAR branding', () {
    expect(applyAirarBranding('About RustDesk', enabled: true), 'About AIRAR');
    expect(applyAirarBranding('Rust remote access', enabled: true),
        'AIRAR remote access');
  });

  test('upstream branding remains unchanged outside managed builds', () {
    expect(
        applyAirarBranding('About RustDesk', enabled: false), 'About RustDesk');
  });
}
