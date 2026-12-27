import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/core/storage/device_repository.dart';
import 'package:router_control/features/fiber_wifi/fiber_wifi_controller.dart';

void main() {
  group('BlockSchedule.isActiveAt', () {
    test('daytime window matches weekday and minutes', () {
      // Mon only (bit 0 = 1), 14:00 -> 16:00
      const s = BlockSchedule(mac: 'AA:BB:CC:DD:EE:FF', days: 1, startMin: 14 * 60, endMin: 16 * 60);
      expect(s.isActiveAt(DateTime(2026, 12, 28, 14, 30)), isTrue); // Monday
      expect(s.isActiveAt(DateTime(2026, 12, 28, 16, 0)), isFalse);
      expect(s.isActiveAt(DateTime(2026, 12, 29, 14, 30)), isFalse); // Tuesday
    });

    test('overnight window spans midnight into next day', () {
      // Mon only (bit 0 = 1), 23:00 -> 07:00
      const s = BlockSchedule(mac: 'AA:BB:CC:DD:EE:FF', days: 1, startMin: 23 * 60, endMin: 7 * 60);
      expect(s.isActiveAt(DateTime(2026, 12, 28, 23, 30)), isTrue); // Mon 23:30
      expect(s.isActiveAt(DateTime(2026, 12, 29, 6, 45)), isTrue); // Tue 06:45
      expect(s.isActiveAt(DateTime(2026, 12, 29, 7, 0)), isFalse); // Tue 07:00
    });
  });

  group('QuotaConfig', () {
    test('calculates cycle start and next renewal across month boundary', () {
      const q = QuotaConfig(limitGb: 250, renewDay: 15);
      expect(q.cycleStart(DateTime(2026, 12, 20)), DateTime(2026, 12, 15));
      expect(q.nextRenewal(DateTime(2026, 12, 20)), DateTime(2027, 1, 15));
      expect(q.cycleStart(DateTime(2026, 12, 10)), DateTime(2026, 11, 15));
    });
  });

  group('buildWifiQrPayload', () {
    test('escapes special characters per Wi-Fi QR spec', () {
      final qr = buildWifiQrPayload(ssid: 'WE;Home:5G', password: r'a\b,c', hidden: true);
      expect(qr, r'WIFI:T:WPA;S:WE\;Home\:5G;P:a\\b\,c;H:true;;');
    });
  });
}
