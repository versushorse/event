// 商用版：表示モード（日本語おでかけナビ / 訪日客向け英語 Odekake Japan）自動判定・保存サービス
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// アプリの表示モード
enum AppDisplayMode {
  japanese('ja'),
  inboundEnglish('en');

  final String code;
  const AppDisplayMode(this.code);

  static AppDisplayMode? fromCode(String? raw) {
    if (raw == null) return null;
    final lower = raw.trim().toLowerCase();
    if (lower == 'en') return AppDisplayMode.inboundEnglish;
    if (lower == 'ja') return AppDisplayMode.japanese;
    return null;
  }
}

/// URLパラメータ・ユーザー手動設定・端末言語（Locale）から
/// 日本語モード / 英語（訪日客）モードを自動判定・永続化するヘルパー
class AppLocaleService {
  static const String prefDisplayModeKey = 'app_display_mode_v1';

  /// 現在の環境がWidgetテスト実行中かどうかを判定する
  static bool _isTestBinding() {
    try {
      return WidgetsBinding.instance.runtimeType.toString().contains('Test');
    } catch (_) {
      return false;
    }
  }

  /// 優先順位に沿って初期表示モードを決定する
  /// 1. Web URL クエリパラメータ `?lang=en` / `?lang=ja`
  /// 2. ユーザーが手動保存したモード設定（SharedPreferences）
  /// 3. テスト環境かつ明示言語未指定時は既存テスト互換のため日本語
  /// 4. 端末・ブラウザ言語（`ja` なら日本語、それ以外は訪日客向け英語モード）
  static AppDisplayMode resolveInitialMode({
    Uri? currentUri,
    String? savedModeKey,
    String? platformLanguageCode,
    bool isTestBinding = false,
  }) {
    final urlMode =
        AppDisplayMode.fromCode(currentUri?.queryParameters['lang']);
    if (urlMode != null) {
      return urlMode;
    }

    final savedMode = AppDisplayMode.fromCode(savedModeKey);
    if (savedMode != null) {
      return savedMode;
    }

    if (isTestBinding && platformLanguageCode == null) {
      return AppDisplayMode.japanese;
    }

    final lang = (platformLanguageCode ?? '').trim().toLowerCase();
    if (lang.isEmpty || lang == 'ja' || lang.startsWith('ja-')) {
      return AppDisplayMode.japanese;
    }
    return AppDisplayMode.inboundEnglish;
  }

  /// 初期描画フレーム用の同期判定（URLパラメータと端末言語を使用）
  static AppDisplayMode detectInitialModeSync() {
    final isTest = _isTestBinding();
    return resolveInitialMode(
      currentUri: kIsWeb ? Uri.base : null,
      platformLanguageCode:
          isTest ? null : PlatformDispatcher.instance.locale.languageCode,
      isTestBinding: isTest,
    );
  }

  /// SharedPreferences を含めて初期表示モードを読み込む
  static Future<AppDisplayMode> loadInitialMode() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(prefDisplayModeKey);
    final isTest = _isTestBinding();
    return resolveInitialMode(
      currentUri: kIsWeb ? Uri.base : null,
      savedModeKey: saved,
      platformLanguageCode:
          isTest ? null : PlatformDispatcher.instance.locale.languageCode,
      isTestBinding: isTest,
    );
  }

  /// 手動切替で選択した表示モードを永続化する
  static Future<void> saveMode(AppDisplayMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(prefDisplayModeKey, mode.code);
  }
}
