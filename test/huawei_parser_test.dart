import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/core/router/huawei/huawei_parser.dart';
import 'package:router_control/core/router/models.dart';

void main() {
  group('HuaweiParser', () {
    test('unescapes Huawei hex escapes and parses opticinfo', () {
      const html = r'''
        function stOpticInfo(domain,transOpticPower,revOpticPower,voltage,temperature,bias) {}
        var opticInfos = new Array(
          new stOpticInfo("InternetGatewayDevice\x2eX_HW_DEBUG\x2eAMP\x2eOptic","2.31","-19.45","3290","46.5","12400"),
          null
        );
      ''';
      final o = HuaweiParser.parseOptical(html);
      expect(o.txDbm, closeTo(2.31, 0.01));
      expect(o.rxDbm, closeTo(-19.45, 0.01));
      expect(o.voltageV, closeTo(3.29, 0.01));
      expect(o.temperatureC, closeTo(46.5, 0.01));
      expect(o.biasMa, closeTo(12.4, 0.01));
      expect(o.rxGrade, SignalGrade.excellent);
    });

    test('parses LAN devices and classifies 2.4G / 5G / LAN ports', () {
      const asp = r'''
        function USERDevice(Domain,IpAddr,MacAddr,Port,IpType,DevType,DevStatus,PortType,Time,HostName) {}
        var list = new Array(
          new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eHosts\x2eHost\x2e1","192.168.100.12","aa-bb-cc-dd-ee-01","SSID1","DHCP","Phone","Online","WIFI","100","Pixel"),
          new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eHosts\x2eHost\x2e2","192.168.100.15","AA:BB:CC:DD:EE:02","SSID5","DHCP","PC","Online","WIFI","200","MacBook"),
          new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eHosts\x2eHost\x2e3","192.168.100.20","AA:BB:CC:DD:EE:03","LAN2","DHCP","TV","Offline","ETH","300","LivingTV"),
          null
        );
      ''';
      final devices = HuaweiParser.parseLanDevices(asp);
      expect(devices.length, 3);
      expect(devices[0].mac, 'AA:BB:CC:DD:EE:01');
      expect(devices[0].kind, ConnectionKind.wifi24);
      expect(devices[0].online, isTrue);
      expect(devices[1].kind, ConnectionKind.wifi5);
      expect(devices[2].kind, ConnectionKind.lan);
      expect(devices[2].online, isFalse);
    });

    test('parses MAC filter mode and entries', () {
      const html = r'''
        var enableFilter = "1";
        var MacFilterRight = "1";
        var MacFilterPolicy = "0";
        function stMacFilter(domain, SourceMACAddress) {}
        var MacFilter = new Array(
          new stMacFilter("InternetGatewayDevice\x2eX_HW_Security\x2eMacFilter\x2e1","11:22:33:44:55:66"),
          null
        );
      ''';
      final state = HuaweiParser.parseMacFilter(html);
      expect(state.enabled, isTrue);
      expect(state.isBlacklist, isTrue);
      expect(state.contains('11-22-33-44-55-66'), isTrue);
    });

    test('extracts hidden page token', () {
      const html = '<input type="hidden" name="onttoken" id="hwonttoken" value="abc123def">';
      expect(HuaweiParser.extractPageToken(html), 'abc123def');
    });

    test('parses byte counters for WAN and LAN sides', () {
      const html = '''
        function stWanStats(domain, BytesSent, BytesReceived) {}
        var stats = new Array(new stWanStats("d1","1000","5000"), null);
      ''';
      final wan = HuaweiParser.parseByteCounters(html);
      expect(wan, (rx: 5000, tx: 1000));
      final lan = HuaweiParser.parseByteCounters(html, lanSide: true);
      expect(lan, (rx: 1000, tx: 5000));
    });
  });
}
