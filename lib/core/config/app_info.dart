/// App & developer metadata. Edit social URLs here; empty links are hidden in AboutScreen.
class AppInfo {
  AppInfo._();

  static const appName = 'Router Control';
  static const githubOwner = 'BelalMahmoued10';
  static const githubRepo = 'Router-Control';

  static const developerNameAr = 'بلال محمود';
  static const developerNameEn = 'Belal Mahmoud';

  static const githubUrl = 'https://github.com/BelalMahmoued10';
  static const repoUrl = 'https://github.com/$githubOwner/$githubRepo';
  static const releasesUrl = '$repoUrl/releases';
  static const issuesUrl = '$repoUrl/issues';
  static const latestReleaseApi = 'https://api.github.com/repos/$githubOwner/$githubRepo/releases/latest';

  // Optional social links — leave empty to hide the button in AboutScreen.
  static const facebookUrl = 'https://www.facebook.com/share/1Cg6yH4swM/';
  static const linkedinUrl = '';
  static const telegramUrl = 'https://t.me/BANMESSI21';
}
