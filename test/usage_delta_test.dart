import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/core/router/models.dart';
import 'package:router_control/core/storage/repositories.dart';

void main() {
  group('UsageRepository.counterDelta', () {
    test('normal monotonic increment', () {
      expect(UsageRepository.counterDelta(1000, 3500, const Duration(seconds: 10)), 2500);
    });

    test('router reboot reset counts traffic since reboot', () {
      expect(UsageRepository.counterDelta(500000000, 120000, const Duration(minutes: 5)), 120000);
    });

    test('32-bit wraparound', () {
      const max32 = 0x100000000;
      expect(UsageRepository.counterDelta(max32 - 1000, 500, const Duration(seconds: 5)), 1500);
    });

    test('clamps impossible spike', () {
      expect(UsageRepository.counterDelta(0, 999999999999, const Duration(seconds: 1)), 0);
    });
  });

  group('RouterProfile.normalizeBaseUrl', () {
    test('defaults scheme to https and strips trailing slash', () {
      expect(RouterProfile.normalizeBaseUrl('192.168.100.1/'), 'https://192.168.100.1');
      expect(RouterProfile.normalizeBaseUrl('http://100.64.0.1:8080/'), 'http://100.64.0.1:8080');
      expect(RouterProfile.normalizeBaseUrl('not a url ://'), isNull);
    });
  });
}
