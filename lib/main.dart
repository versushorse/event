// 週末お出かけ・イベント提案Androidアプリのエントリーポイント
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';
import 'screens/home_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Web・テスト環境ではネイティブプラグイン呼び出しをスキップし、モバイル実機のみAdMobをバックグラウンド初期化する
  final isTestBinding =
      WidgetsBinding.instance.runtimeType.toString().contains('Test');
  if (!kIsWeb &&
      !isTestBinding &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS)) {
    try {
      unawaited(MobileAds.instance.initialize().then((_) {}, onError: (_) {}));
    } catch (_) {}
  }
  runApp(const WeekendOutingApp());
}

class WeekendOutingApp extends StatelessWidget {
  const WeekendOutingApp({super.key});

  /// Android標準フォントで漢字（「直」「近」「週」など）が中国語字形（中華フォント）に
  /// なるのを防ぐため、すべてのテキストスタイルに日本語ロケール（ja_JP）を適用する
  TextTheme _applyJapaneseLocale(TextTheme base) {
    const jaLocale = Locale('ja', 'JP');
    return base.copyWith(
      displayLarge: base.displayLarge?.copyWith(locale: jaLocale),
      displayMedium: base.displayMedium?.copyWith(locale: jaLocale),
      displaySmall: base.displaySmall?.copyWith(locale: jaLocale),
      headlineLarge: base.headlineLarge?.copyWith(locale: jaLocale),
      headlineMedium: base.headlineMedium?.copyWith(locale: jaLocale),
      headlineSmall: base.headlineSmall?.copyWith(locale: jaLocale),
      titleLarge: base.titleLarge?.copyWith(locale: jaLocale),
      titleMedium: base.titleMedium?.copyWith(locale: jaLocale),
      titleSmall: base.titleSmall?.copyWith(locale: jaLocale),
      bodyLarge: base.bodyLarge?.copyWith(locale: jaLocale),
      bodyMedium: base.bodyMedium?.copyWith(locale: jaLocale),
      bodySmall: base.bodySmall?.copyWith(locale: jaLocale),
      labelLarge: base.labelLarge?.copyWith(locale: jaLocale),
      labelMedium: base.labelMedium?.copyWith(locale: jaLocale),
      labelSmall: base.labelSmall?.copyWith(locale: jaLocale),
    );
  }

  @override
  Widget build(BuildContext context) {
    final baseTheme = ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFF00796B),
        brightness: Brightness.light,
      ),
    );

    return MaterialApp(
      title: 'Odekake Japan / おでかけナビ',
      debugShowCheckedModeBanner: false,
      scrollBehavior: const _AppScrollBehavior(),
      theme: baseTheme.copyWith(
        textTheme: _applyJapaneseLocale(baseTheme.textTheme),
        cardTheme: const CardThemeData(
          surfaceTintColor: Colors.white,
        ),
      ),
      builder: (context, child) {
        return DefaultTextStyle.merge(
          style: const TextStyle(locale: Locale('ja', 'JP')),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const HomeScreen(),
    );
  }
}

/// Web版でもマウスドラッグ・トラックパッドで横スクロール可能にするスクロール設定
class _AppScrollBehavior extends MaterialScrollBehavior {
  const _AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => const {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.trackpad,
        PointerDeviceKind.stylus,
      };
}
