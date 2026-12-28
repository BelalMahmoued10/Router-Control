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

    // GetLanUserDevInfo.asp layout from WE HG8145V5 (TEDATA2). Replace with the
    // verbatim router response when available; addresses here are placeholders.
    test('GetLanUserDevInfo TEDATA2: UserDevList only, dedup by MAC, RSSI from WifiWorkingModes', () {
      const asp = r'''
function USERDevice(Domain,IpAddr,MacAddr,Port,IpType,DevType,DevStatus,PortType,Time,HostName,IPv4Enabled,IPv6Enabled,DeviceType,UserDevAlias,UserSpecifiedDeviceType)
{ this.Domain = Domain; }
function stWifiWorkingMode(domain,WifiMode,IPAddress,MacAddress,rssi)
{ this.domain = domain; }
var UserDevinfo;
if (curUserType == '0')
{
  UserDevinfo = new Array(new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e1","192\x2e168\x2e100\x2e10","a0\x3a11\x3a22\x3a33\x3a44\x3a01","SSID1","DHCP","Phone","Online","WIFI","3600","Galaxy\x2dA52","1","0","","",""),null);
}
else
{
  UserDevinfo = new Array(new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e1","192\x2e168\x2e100\x2e10","a0\x3a11\x3a22\x3a33\x3a44\x3a01","SSID1","DHCP","Phone","Online","WIFI","3600","Galaxy\x2dA52","1","0","","",""),null);
}
var UserDevList = new Array(
new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e1","192\x2e168\x2e100\x2e10","a0\x3a11\x3a22\x3a33\x3a44\x3a01","SSID1","DHCP","Phone","Online","WIFI","3600","Galaxy\x2dA52","1","0","","",""),
new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e2","192\x2e168\x2e100\x2e11","a0\x3a11\x3a22\x3a33\x3a44\x3a02","SSID5","DHCP","PC","Online","WIFI","1200","Living\x20Room\x20TV","1","0","","",""),
new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e3","192\x2e168\x2e100\x2e12","a0\x3a11\x3a22\x3a33\x3a44\x3a03","SSID1","DHCP","Phone","Offline","WIFI","0","iPhone","1","0","","",""),
new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e4","192\x2e168\x2e100\x2e13","a0\x3a11\x3a22\x3a33\x3a44\x3a04","LAN2","DHCP","PC","Offline","ETH","0","Desktop\x2dPC","1","0","","",""),
new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e5","192\x2e168\x2e100\x2e14","a0\x3a11\x3a22\x3a33\x3a44\x3a05","SSID6","DHCP","Pad","Offline","WIFI","0","Tablet","1","0","","",""),
new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e6","192\x2e168\x2e100\x2e15","a0\x3a11\x3a22\x3a33\x3a44\x3a06","SSID2","DHCP","Other","Offline","WIFI","0","PS5","1","0","","",""),
new USERDevice("InternetGatewayDevice\x2eLANDevice\x2e1\x2eX_HW_UserDev\x2e7","192\x2e168\x2e100\x2e10","a0\x3a11\x3a22\x3a33\x3a44\x3a01","SSID1","DHCP","Phone","Offline","WIFI","0","Galaxy\x2dA52","1","0","","",""),
null);
var WifiWorkingModes = new Array(
new stWifiWorkingMode("InternetGatewayDevice\x2eLANDevice\x2e1\x2eWLANConfiguration\x2e1\x2eAssociatedDevice\x2e1","11ax","192\x2e168\x2e100\x2e10","a0\x3a11\x3a22\x3a33\x3a44\x3a01","\x2d54"),
new stWifiWorkingMode("InternetGatewayDevice\x2eLANDevice\x2e1\x2eWLANConfiguration\x2e5\x2eAssociatedDevice\x2e1","11ac","192\x2e168\x2e100\x2e11","","-61"),
null);
''';
      final devices = HuaweiParser.parseLanDevices(asp);
      expect(devices.length, 6);
      expect(devices.map((d) => d.mac).toSet().length, 6);
      expect(devices.where((d) => d.online).length, 2);
      expect(devices.where((d) => !d.online).length, 4);

      final phone = devices.firstWhere((d) => d.mac == 'A0:11:22:33:44:01');
      expect(phone.online, isTrue, reason: 'Online copy must win over the Offline duplicate');
      expect(phone.hostName, 'Galaxy-A52');
      expect(phone.ip, '192.168.100.10');
      expect(phone.rssi, -54);
      expect(phone.wifiMode, '11ax');
      expect(phone.kind, ConnectionKind.wifi24);

      final tv = devices.firstWhere((d) => d.mac == 'A0:11:22:33:44:02');
      expect(tv.hostName, 'Living Room TV');
      expect(tv.rssi, -61, reason: 'matched by IP when MAC is missing');
      expect(tv.kind, ConnectionKind.wifi5);

      expect(devices.firstWhere((d) => d.mac == 'A0:11:22:33:44:04').kind, ConnectionKind.lan);
      expect(devices.firstWhere((d) => d.mac == 'A0:11:22:33:44:05').kind, ConnectionKind.wifi5);
      expect(devices.firstWhere((d) => d.mac == 'A0:11:22:33:44:06').kind, ConnectionKind.wifi24);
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
