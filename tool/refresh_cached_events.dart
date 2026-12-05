import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:weekend_outing/models/outing_spot.dart';
import 'package:weekend_outing/services/gemini_service.dart';

/// タイトル比較用の正規化キーを生成する
String _normalizeTitleKey(String title) {
  return title
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\u3000・、。!！?？「」『』()（）【】\[\]〜~\-]+'), '')
      .trim();
}

/// ライブスクレイピング結果で lib/data/cached_events_data.dart と
/// web_app/lib/data/cached_events_data.dart を最新化するメンテナンス用スクリプト
void main() {
  test(
    '主要地域のライブイベントを取得してCachedEventsDataを更新する',
    () async {
      // TestWidgetsFlutterBinding が HttpOverrides をモックに差し替えるため、必ずその後に解除する
      TestWidgetsFlutterBinding.ensureInitialized();
      HttpOverrides.global = null;

      final now = DateTime.now();
      final start = DateTime(now.year, now.month, now.day);
      final targetDateRange = DateTimeRange(
        start: start,
        end: start.add(const Duration(days: 35)),
      );

      const targetRegions = <TohokuRegion>[
        TohokuRegion.miyagi,
        TohokuRegion.yamagata,
        TohokuRegion.iwate,
        TohokuRegion.fukushima,
        TohokuRegion.akita,
        TohokuRegion.aomori,
        TohokuRegion.tokyo,
        TohokuRegion.kanagawa,
        TohokuRegion.osaka,
        TohokuRegion.aichi,
        TohokuRegion.hokkaido,
        TohokuRegion.kyoto,
        TohokuRegion.fukuoka,
      ];

      final prefNameRegex = RegExp(r'(北海道|東京都|大阪府|京都府|.{2,3}県)');
      final seenIds = <String>{};
      final seenRegionTitles = <String>{};
      final allJsonItems = <Map<String, dynamic>>[];
      final countsByRegion = <TohokuRegion, int>{};

      // 2〜3地域ずつのバッチで並列取得して負荷・タイムアウトを抑える
      const batchSize = 3;
      for (var i = 0; i < targetRegions.length; i += batchSize) {
        final batch = targetRegions.skip(i).take(batchSize).toList();
        final batchResults = await Future.wait(
          batch.map((region) async {
            final spots =
                await GeminiOutingService.fetchLiveWebEventsForCacheRefresh(
              region: region,
              targetDateRange: targetDateRange,
            );
            return (region, spots);
          }),
        );

        for (final entry in batchResults) {
          final region = entry.$1;
          final spots = entry.$2;
          var regionAdded = 0;

          for (final spot in spots) {
            final normalizedTitle = _normalizeTitleKey(spot.title);
            final regionTitleKey = '${region.label}::$normalizedTitle';
            if (seenIds.contains(spot.id) ||
                (normalizedTitle.isNotEmpty &&
                    seenRegionTitles.contains(regionTitleKey))) {
              continue;
            }
            seenIds.add(spot.id);
            if (normalizedTitle.isNotEmpty) {
              seenRegionTitles.add(regionTitleKey);
            }

            // 住所に都道府県名が含まれない場合は先頭へ補完して地域フィルタ漏れを防止
            final currentAddress = spot.address.trim();
            final fixedAddress = prefNameRegex.hasMatch(currentAddress)
                ? currentAddress
                : (currentAddress.isEmpty
                    ? region.label
                    : '${region.label} $currentAddress');

            final normalizedSpot =
                fixedAddress == spot.address ? spot : spot.copyWith(address: fixedAddress);
            allJsonItems.add(normalizedSpot.toJson());
            regionAdded++;
          }
          countsByRegion[region] = regionAdded;
          stdout.writeln('[${region.label}] $regionAdded 件取得');
        }
      }

      expect(allJsonItems, isNotEmpty, reason: 'ライブイベントが1件も取得できませんでした');

      final rawJson = const JsonEncoder.withIndent('  ')
          .convert(allJsonItems)
          .replaceAll("'''", '’’’');

      final updatedDate =
          '${now.year.toString().padLeft(4, '0')}/${now.month.toString().padLeft(2, '0')}/${now.day.toString().padLeft(2, '0')}';

      final dartSource = '''// 最新スクレイピングイベント全${allJsonItems.length}件のマスターデータ（Web版・オフライン用 / 最終更新: $updatedDate）
import 'dart:convert';
import '../models/outing_spot.dart';

class CachedEventsData {
  static List<OutingSpot>? _cachedList;

  static List<OutingSpot> getAllSpots() {
    if (_cachedList != null) return _cachedList!;
    try {
      final list = jsonDecode(_rawJson) as List<dynamic>;
      _cachedList = list
          .map((item) => OutingSpot.fromJson(item as Map<String, dynamic>))
          .toList();
      return _cachedList!;
    } catch (_) {
      return [];
    }
  }

  static const String _rawJson = r\'\'\'$rawJson\'\'\';
}
''';

      const targetPaths = <String>[
        'lib/data/cached_events_data.dart',
        'web_app/lib/data/cached_events_data.dart',
      ];
      for (final path in targetPaths) {
        final file = File(path);
        await file.writeAsString(dartSource);
        stdout.writeln('書き出し完了: $path');
      }

      stdout.writeln('=== 地域別取得件数サマリー (合計: ${allJsonItems.length} 件) ===');
      for (final region in targetRegions) {
        stdout.writeln('  ${region.label}: ${countsByRegion[region] ?? 0} 件');
      }
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
