/// A browser for the tests of what opens one.
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher_platform_interface/link.dart';
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

/// The phone's browser: what it was asked to open, and whether it did.
class FakeBrowser extends UrlLauncherPlatform {
  /// Stands in for the phone's own until the test is over.
  factory FakeBrowser.install() {
    final real = UrlLauncherPlatform.instance;
    addTearDown(() => UrlLauncherPlatform.instance = real);
    final browser = FakeBrowser._();
    UrlLauncherPlatform.instance = browser;
    return browser;
  }

  FakeBrowser._();

  final List<(String, PreferredLaunchMode)> opened = [];
  bool Function() answer = () => true;

  @override
  LinkDelegate? get linkDelegate => null;

  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add((url, options.mode));
    return answer();
  }
}
