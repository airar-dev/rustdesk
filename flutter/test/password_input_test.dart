import 'package:flutter_hbb/common/password_input.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('remote access passwords preserve leading and trailing whitespace', () {
    expect(remoteAccessPassword('  secret  '), '  secret  ');
    expect(remoteAccessPassword('\tsecret\n'), '\tsecret\n');
  });

  test('OS passwords preserve whitespace while usernames are normalized', () {
    expect(remoteOsPassword(' pass '), ' pass ');
    expect(remoteOsUsername(' user '), 'user');
  });
}
