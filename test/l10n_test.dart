import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/l10n/strings.dart';

void main() {
  test('AR and EN string tables have identical keys', () {
    expect(AppStrings.ar.keys.toSet(), equals(AppStrings.en.keys.toSet()));
  });
}
