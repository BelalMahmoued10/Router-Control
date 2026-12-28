import 'package:flutter_test/flutter_test.dart';
import 'package:router_control/core/services/update_service.dart';

void main() {
  group('UpdateService.compareVersions', () {
    test('compares semver strings with or without v prefix', () {
      expect(UpdateService.compareVersions('v1.1.0', '1.0.0'), greaterThan(0));
      expect(UpdateService.compareVersions('v1.0.1', '1.0.0'), greaterThan(0));
      expect(UpdateService.compareVersions('v2.0.0', '1.9.9'), greaterThan(0));
      expect(UpdateService.compareVersions('v1.0.0', '1.0.0+1'), 0);
      expect(UpdateService.compareVersions('v0.9.5', '1.0.0'), lessThan(0));
    });
  });

  group('ReleaseInfo.fromGitHubJson', () {
    test('picks direct .apk asset URL when available', () {
      final info = ReleaseInfo.fromGitHubJson({
        'tag_name': 'v1.2.0',
        'body': 'Bug fixes',
        'html_url': 'https://github.com/BelalMahmoued10/Router-Control/releases/tag/v1.2.0',
        'assets': [
          {'name': 'checksums.txt', 'browser_download_url': 'https://example.com/checksums.txt'},
          {'name': 'router-control-v1.2.0.apk', 'browser_download_url': 'https://example.com/app.apk'},
        ],
      });
      expect(info.version, '1.2.0');
      expect(info.downloadUrl, 'https://example.com/app.apk');
    });

    test('falls back to html_url when no .apk asset exists', () {
      final info = ReleaseInfo.fromGitHubJson({
        'tag_name': 'v1.2.0',
        'body': '',
        'html_url': 'https://github.com/BelalMahmoued10/Router-Control/releases/tag/v1.2.0',
        'assets': [],
      });
      expect(info.downloadUrl, 'https://github.com/BelalMahmoued10/Router-Control/releases/tag/v1.2.0');
    });
  });
}
