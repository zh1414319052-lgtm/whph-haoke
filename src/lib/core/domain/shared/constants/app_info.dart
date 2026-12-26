import 'package:whph/core/domain/shared/constants/app_assets.dart';

/// Centralized app information constants.
///
/// These constants should be used throughout the application instead of hardcoded strings.
/// When updating these values, also update corresponding platform-specific files:
/// - Android: android/app/src/main/res/values/strings.xml
/// - iOS: ios/Runner/Info.plist
/// - Windows: windows/runner/app_constants.h
/// - Linux: linux/app_constants.h, linux/whph.desktop
class AppInfo {
  static const String name = "Work Hard Play Hard";
  static const String shortName = "WHPH";
  static const String zhName = "努力工作尽情玩效率管家";
  static const String version = "0.24.4-haoke.3";
  static const String buildNumber = "92";
  static const String upstreamVersion = "0.24.4";
  static const String upstreamBuildNumber = "89";
  static const String websiteUrl = "https://whph.ahmetcetinkaya.me/";
  static const String sourceCodeUrl = "https://github.com/ahmet-cetinkaya/whph";
  static const String haokeSourceCodeUrl = "https://github.com/zh1414319052-lgtm/whph-haoke";
  static const String haokeSoftwareDetailUrl = "https://www.haoke.org/software/85c992edba86fc20";
  static const String changelogUrl = "$sourceCodeUrl/blob/main/CHANGELOG.md";
  static const String logoPath = AppAssets.logo;
  static const String supportUrl = "https://ahmetcetinkaya.me/donate";
  static const String updateCheckerUrl = "https://api.github.com/repos/ahmet-cetinkaya/whph/releases/latest";
  static const String supportEmail = "contact@ahmetcetinkaya.me";
  static const String feedbackUrl = "https://github.com/ahmet-cetinkaya/whph/issues";
  static const String flatpakPackagingUrl = "$sourceCodeUrl/blob/main/docs/packaging/FLATPAK_PACKAGING.md";
  static const String haokeToolsUrl = "https://haoke.org";

  static String displayNameForLanguage(String languageCode) {
    return languageCode.trim().toLowerCase().startsWith('zh') ? zhName : name;
  }

  static String shortDisplayNameForLanguage(String languageCode) {
    return languageCode.trim().toLowerCase().startsWith('zh') ? zhName : shortName;
  }
}
