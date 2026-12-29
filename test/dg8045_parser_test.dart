import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/core/router/adapter_registry.dart';
import 'package:router_control/core/router/huawei/dg8045_adapter.dart';
import 'package:router_control/core/router/huawei/hg8145v5_adapter.dart';
import 'package:router_control/core/router/models.dart';

void main() {
  group('Dg8045Parser JSON unwrapping & CSRF', () {
    test('strips while(1); /*...*/ hijacking wrapper', () {
      const raw = 'while(1); /*{"DeviceName":"DG8045","UpTime":3600}*/';
      final decoded = Dg8045Parser.decodeJson(raw) as Map<String, dynamic>;
      expect(decoded['DeviceName'], 'DG8045');
      expect(decoded['UpTime'], 3600);
    });

    test('extracts CSRF meta tags from HTML', () {
      const html = '''
        <head>
          <meta name="csrf_param" content="abc123param" />
          <meta content="xyz789token" name="csrf_token" />
        </head>
      ''';
      final csrf = Dg8045Parser.extractHtmlCsrf(html);
      expect(csrf, isNotNull);
      expect(csrf!.param, 'abc123param');
      expect(csrf.token, 'xyz789token');
    });

    test('extracts CSRF from JSON response', () {
      final decoded = Dg8045Parser.decodeJson(
        'while(1); /*{"csrf":{"csrf_param":"p1","csrf_token":"t1"},"errorCategory":"ok"}*/',
      );
      final csrf = Dg8045Parser.extractJsonCsrf(decoded);
      expect(csrf?.param, 'p1');
      expect(csrf?.token, 't1');
    });
  });

  group('Dg8045Crypto SCRAM-SHA256', () {
    test('produces deterministic 64-char hex client proof', () {
      final proof1 = Dg8045Crypto.scramClientProof(
        password: 'we_password_123',
        saltHex: '0102030405060708090a0b0c0d0e0f10',
        iterations: 100,
        firstNonce: 'aabbccdd11223344',
        serverNonce: 'aabbccdd1122334455667788',
      );
      final proof2 = Dg8045Crypto.scramClientProof(
        password: 'we_password_123',
        saltHex: '0102030405060708090a0b0c0d0e0f10',
        iterations: 100,
        firstNonce: 'aabbccdd11223344',
        serverNonce: 'aabbccdd1122334455667788',
      );
      expect(proof1, equals(proof2));
      expect(proof1.length, 64);
      expect(RegExp(r'^[0-9a-f]{64}$').hasMatch(proof1), isTrue);
    });
  });

  group('Dg8045Parser payloads', () {
    test('parses deviceinfo', () {
      const raw = '''while(1); /*{
        "DeviceName": "DG8045",
        "SerialNumber": "WE8045SN999",
        "SoftwareVersion": "V100R019C10SPC120",
        "HardwareVersion": "VER.B",
        "UpTime": 7200,
        "CpuUsed": 18,
        "MemUsed": 44
      }*/''';
      final info = Dg8045Parser.parseDeviceInfo(raw);
      expect(info.model, 'DG8045');
      expect(info.serial, 'WE8045SN999');
      expect(info.softwareVersion, 'V100R019C10SPC120');
      expect(info.uptime, const Duration(hours: 2));
      expect(info.cpuPercent, 18);
      expect(info.memPercent, 44);
    });

    test('parses connected VDSL dslinfo with tenths-dB scaling & grade', () {
      const raw = '''while(1); /*{
        "Status": "Showtime",
        "ModulationType": "VDSL2",
        "DownstreamNoiseMargin": 145,
        "UpstreamNoiseMargin": 182,
        "DownstreamAttenuation": 112,
        "UpstreamAttenuation": 95,
        "DownstreamCurrRate": 32500,
        "UpstreamCurrRate": 5120,
        "DownstreamMaxRate": 68000,
        "UpstreamMaxRate": 14000,
        "DownstreamCRCErrors": 4,
        "DownstreamFECErrors": 120
      }*/''';
      final dsl = Dg8045Parser.parseDslInfo(raw);
      expect(dsl.connected, isTrue);
      expect(dsl.modulation, 'VDSL2');
      expect(dsl.snrDownDb, closeTo(14.5, 0.01));
      expect(dsl.attenuationDownDb, closeTo(11.2, 0.01));
      expect(dsl.currentDownKbps, 32500);
      expect(dsl.crcErrors, 4);
      expect(dsl.lineGrade, SignalGrade.excellent);
    });

    test('parses disconnected dslinfo as AP mode', () {
      const raw = 'while(1); /*{"Status": "Down", "DownstreamCurrRate": 0}*/';
      final dsl = Dg8045Parser.parseDslInfo(raw);
      expect(dsl.connected, isFalse);
      expect(dsl.lineGrade, SignalGrade.unknown);
    });

    test('parses HostInfo devices with band, RSSI, and MAC normalization', () {
      const raw = '''while(1); /*[
        {
          "HostName": "PS5-LivingRoom",
          "IPAddress": "192.168.1.15",
          "MACAddress": "aa-bb-cc-dd-ee-01",
          "Active": true,
          "Layer2Interface": "LAN1"
        },
        {
          "HostName": "Pixel-8",
          "IPAddress": "192.168.1.22",
          "MACAddress": "aa:bb:cc:dd:ee:02",
          "Active": true,
          "Layer2Interface": "SSID5",
          "RSSI": -54,
          "LinkRate": 866
        }
      ]*/''';
      final devices = Dg8045Parser.parseHosts(raw);
      expect(devices.length, 2);
      expect(devices[0].mac, 'AA:BB:CC:DD:EE:01');
      expect(devices[0].kind, ConnectionKind.lan);
      expect(devices[1].kind, ConnectionKind.wifi5);
      expect(devices[1].rssi, -54);
      expect(devices[1].linkRateMbps, 866);
    });

    test('parses MAC filter, WLAN basic/advanced, traffic, and advanced network', () {
      final mac = Dg8045Parser.parseMacFilter(
        '{"Enable":true,"FilterMode":"Blacklist","MacFilterList":[{"ID":"1","MACAddress":"11:22:33:44:55:66"}]}',
      );
      expect(mac.enabled, isTrue);
      expect(mac.isBlacklist, isTrue);
      expect(mac.contains('11:22:33:44:55:66'), isTrue);

      final wlans = Dg8045Parser.parseWlanConfigs(
        '[{"ID":"1","WifiSsid":"WE_2G","WifiFrequency":"2.4GHz","WifiHide":false,"WifiChannel":"6","WifiBandwidth":"20/40MHz"},'
        '{"ID":"5","WifiSsid":"WE_5G","WifiFrequency":"5GHz","WifiHide":true,"WifiChannel":"36","WifiBandwidth":"80MHz"}]',
      );
      expect(wlans.length, 2);
      expect(wlans[0].is5g, isFalse);
      expect(wlans[0].channel, '6');
      expect(wlans[1].is5g, isTrue);
      expect(wlans[1].hidden, isTrue);
      expect(wlans[1].bandwidth, '80MHz');

      final adv = Dg8045Parser.parseWlanAdvanced(
        wpsRaw: '{"WpsEnable":false}',
        guestRaw: '{"Enable":true,"WifiSsid":"WE_Guest"}',
      );
      expect(adv.wpsEnabled, isFalse);
      expect(adv.guestWifiEnabled, isTrue);
      expect(adv.guestSsid, 'WE_Guest');

      final traffic = Dg8045Parser.parseTrafficCounters(
        '[{"TotalBytesReceived":1000000,"TotalBytesSent":250000}]',
      );
      expect(traffic?.rx, 1000000);
      expect(traffic?.tx, 250000);

      final net = Dg8045Parser.parseAdvancedNetwork(
        upnpRaw: '{"Enable":true}',
        dnsRaw: '{"PrimaryDNS":"1.1.1.1","SecondaryDNS":"1.0.0.1"}',
        dhcpRaw: '[{"MACAddress":"AA:BB:CC:DD:EE:01","IPAddress":"192.168.1.50","HostName":"PS5"}]',
        firewallRaw: '{"FirewallLevel":"Medium"}',
        portMapRaw: '[{"PortMappingDescription":"PSN","PortMappingProtocol":"UDP","ExternalPort":"3074","InternalPort":"3074","InternalClient":"192.168.1.50"}]',
      );
      expect(net.upnpEnabled, isTrue);
      expect(net.primaryDns, '1.1.1.1');
      expect(net.firewallLevel, 'Medium');
      expect(net.staticDhcp.length, 1);
      expect(net.portForwards.length, 1);
    });
  });

  group('AdapterRegistry & RouterCapabilities', () {
    test('registers both HG8145V5 and DG8045 with accurate capabilities', () {
      expect(AdapterRegistry.models.containsKey(HuaweiHG8145V5Adapter.modelId), isTrue);
      expect(AdapterRegistry.models.containsKey(HuaweiDG8045Adapter.modelId), isTrue);

      final hg = AdapterRegistry.create(
        const RouterProfile(
          name: 'Fiber',
          baseUrl: 'https://192.168.100.1',
          username: 'admin',
          model: HuaweiHG8145V5Adapter.modelId,
        ),
        'pass',
      );
      final dg = AdapterRegistry.create(
        const RouterProfile(
          name: 'VDSL',
          baseUrl: 'http://192.168.1.1',
          username: 'admin',
          model: HuaweiDG8045Adapter.modelId,
        ),
        'pass',
      );

      expect(hg.routerCapabilities.supportsOptical, isTrue);
      expect(hg.routerCapabilities.supportsDsl, isFalse);

      expect(dg.routerCapabilities.supportsOptical, isFalse);
      expect(dg.routerCapabilities.supportsDsl, isTrue);
      expect(dg.routerCapabilities.supportsUpnp, isTrue);
      expect(dg.routerCapabilities.supportsDnsConfig, isTrue);

      hg.dispose();
      dg.dispose();
    });
  });
}
