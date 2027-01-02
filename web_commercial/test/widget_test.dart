// アプリ全体の基本動作・東北地域タブ・直近週末計算を確認するテスト
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:weekend_outing_web/main.dart';
import 'package:weekend_outing_web/models/outing_spot.dart';
import 'package:weekend_outing_web/screens/home_screen.dart';
import 'package:weekend_outing_web/services/app_locale_service.dart';
import 'package:weekend_outing_web/services/gemini_service.dart';
import 'package:weekend_outing_web/services/location_service.dart';
import 'package:weekend_outing_web/services/monetization_service.dart';
import 'package:weekend_outing_web/services/sync_service.dart';
import 'package:weekend_outing_web/services/weather_service.dart';
import 'package:weekend_outing_web/utils/shift_jis_encoder.dart';
import 'package:weekend_outing_web/widgets/safe_chips.dart';
import 'package:weekend_outing_web/widgets/visited_memory_widgets.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('週末お出かけナビ商用版のホーム画面・初期空地域タブ・7大ジャンル・PR広告枠が表示されるかテスト',
      (WidgetTester tester) async {
    await tester.pumpWidget(const WeekendOutingApp());
    await tester.pumpAndSettle();

    // アプリタイトルとGoogle Places主軸の常設ジャンルが表示されていることを確認
    expect(find.text('おでかけナビ'), findsOneWidget);
    // 初期状態（GPS未取得・保存なし）では「現在地」のとなりに東北6県タブが勝手に表示されないことを確認
    expect(find.text('宮城県'), findsNothing);
    expect(find.text('山形県'), findsNothing);
    expect(find.text('岩手県'), findsNothing);
    expect(find.text('地元グルメ・食事処'), findsWidgets);
    expect(find.text('観光地・名所'), findsWidgets);
    expect(find.text('大きな公園'), findsWidgets);
    expect(find.text('屋内スポット'), findsWidgets);
    expect(find.text('小さな公園'), findsWidgets);
    expect(find.text('ジャンル追加'), findsOneWidget);
    // 初期表示から温泉・神社仏閣は除外されていることを確認（「ジャンル追加」から再ON可能）
    expect(find.text('温泉・日帰り銭湯'), findsNothing);
    expect(find.text('神社仏閣'), findsNothing);

    // 現在地ボタン（左端）と検索範囲（標準5km）と地域変更ボタン（右端）が表示されていることを確認
    expect(find.text('現在地'), findsOneWidget);
    expect(find.text('📏 範囲: 5km'), findsOneWidget);
    expect(find.text('地域変更'), findsOneWidget);

    // 期間限定イベントのスクレイピングを終了し、Google検索ショートカットへ移行していることを確認
    expect(find.text('期間限定イベント'), findsNothing);
    expect(find.text('Googleで東京都のイベント検索'), findsOneWidget);

    // 課金UI無効時は下部広告バナーの「広告非表示」ボタンが非表示で、アプリ情報ボタンが表示されることを確認
    expect(find.text('広告非表示'), findsNothing);
    expect(find.byTooltip('ℹ️ アプリ情報・規約'), findsOneWidget);

    // 狭いスマホ画面でも見切れない検索残り回数バー＆回復ボタンが表示されることを確認
    expect(find.text('🔍 本日の検索 残り10回'), findsOneWidget);
    expect(find.text('✨ +5回回復'), findsOneWidget);

    // 商用版ではセキュリティ対策とアップデート余白のため、夫婦の好みAIナビ（Gemini）は無効化されていることを確認
    expect(find.text('夫婦の好みAIナビ'), findsNothing);

    // 下部ナビゲーションのタブが表示されていることを確認
    expect(find.text('AI提案・検索'), findsOneWidget);
    expect(find.text('ドライブ地図'), findsOneWidget);
    expect(find.text('行きたいリスト'), findsOneWidget);
    expect(find.text('旅のしおり'), findsWidgets);
  });

  test('直近の週末（11/9月曜日に調べたら11/14土〜11/15日）の自動算出テスト', () {
    final mondayNov9 = DateTime(2026, 11, 9);
    final weekendRange = GeminiOutingService.getUpcomingWeekendRange(mondayNov9);

    expect(weekendRange.start, DateTime(2026, 11, 14));
    expect(weekendRange.end, DateTime(2026, 11, 15));
    expect(
      GeminiOutingService.formatDateRange(weekendRange),
      '11/14(土)〜11/15(日)',
    );
  });

  test('距離計算と車での所要時間推定の単体テスト', () {
    // 渋谷から横浜（約30km）の計算テスト
    const startLat = 35.658034;
    const startLng = 139.701636;
    const endLat = 35.443708;
    const endLng = 139.638026;

    final dist = LocationService.calculateDistanceKm(
      startLat: startLat,
      startLng: startLng,
      endLat: endLat,
      endLng: endLng,
    );
    expect(dist, greaterThan(20.0));
    expect(dist, lessThan(35.0));

    final driveMin = LocationService.estimateDriveMinutes(dist);
    expect(driveMin, greaterThan(25));
    expect(driveMin, lessThan(60));
  });

  test('夫婦共有用テキスト生成と合言葉保存のテスト', () async {
    const room = 'tanaka-family';
    await CoupleSyncService.saveRoomCode(room);
    final loadedRoom = await CoupleSyncService.getRoomCode();
    expect(loadedRoom, room);

    // スマホ使用者（夫 or 妻）の設定・取得テスト（ハート押下時の自動識別用）
    await CoupleSyncService.saveMyRole(PartnerPick.wife);
    final loadedRole = await CoupleSyncService.getMyRole();
    expect(loadedRole, PartnerPick.wife);

    final spots = GeminiOutingService.getInitialSpots().take(2).toList();
    final text = CoupleSyncService.exportFavoritesShareText(spots, room);
    expect(text.contains('行きたいスポット一覧'), isTrue);
    expect(text.contains(room), isTrue);
  });

  test('ファミリー・お祭り・公園優先スコアリングソートのテスト', () {
    final hotelSpot = OutingSpot(
      id: 'hotel_event',
      title: '仙台ロイヤルパークホテル ガーデンシネマナイト',
      subtitle: '芝生の上で映画を楽しむナイトタイムイベント',
      category: SpotCategory.event,
      tags: const [SpotTag.kids],
      driveMinutes: 10, // 距離的には一番近い
      distanceKm: 5.0,
      scheduleText: '11/8開催',
      parkingInfo: '駐車場あり',
      recommendPoints: const ['夜間のガーデン映画'],
      aiTip: '',
      address: '仙台市泉区寺岡',
      latitude: 38.34,
      longitude: 140.83,
      weatherText: '晴れ',
      sourceInfo: 'テスト',
      url: '',
    );

    final dinoSpot = OutingSpot(
      id: 'dino_event',
      title: '大恐竜パークみちのく公園',
      subtitle: '小学生・子どもが大興奮！恐竜アドベンチャーフェス',
      category: SpotCategory.event,
      tags: const [SpotTag.kids, SpotTag.nature],
      driveMinutes: 40, // 距離的には遠い
      distanceKm: 30.0,
      scheduleText: '11/7〜11/8開催',
      parkingInfo: '無料駐車場あり',
      recommendPoints: const ['恐竜体験フェスティバル'],
      aiTip: '',
      address: '宮城県柴田郡川崎町',
      latitude: 38.21,
      longitude: 140.67,
      weatherText: '晴れ',
      sourceInfo: 'テスト',
      url: '',
    );

    final pikachuSpot = OutingSpot(
      id: 'pikachu_event',
      title: 'ピカチュウがやってくる！ポケモンキッズフェスタ',
      subtitle: '小学生親子で参加できるクイズ＆スタンプラリー',
      category: SpotCategory.event,
      tags: const [SpotTag.kids],
      driveMinutes: 25,
      distanceKm: 15.0,
      scheduleText: '11/8開催',
      parkingInfo: '無料駐車場あり',
      recommendPoints: const ['ポケモンふれあい体験'],
      aiTip: '',
      address: '利府町',
      latitude: 38.33,
      longitude: 140.97,
      weatherText: '晴れ',
      sourceInfo: 'テスト',
      url: '',
    );

    final list = [hotelSpot, dinoSpot, pikachuSpot];
    final sorted = GeminiOutingService.sortSpotsForFamily(list);

    expect(
      sorted.first.title.contains('ピカチュウ') || sorted.first.title.contains('恐竜'),
      isTrue,
    );
    expect(sorted.last.id, 'hotel_event');
  });

  test('東北6県のいこーよ都道府県コード（JISコード）設定テスト', () {
    expect(TohokuRegion.miyagi.ikoyoPrefectureId, 4);
    expect(TohokuRegion.yamagata.ikoyoPrefectureId, 6);
    expect(TohokuRegion.iwate.ikoyoPrefectureId, 3);
    expect(TohokuRegion.fukushima.ikoyoPrefectureId, 7);
    expect(TohokuRegion.akita.ikoyoPrefectureId, 5);
    expect(TohokuRegion.aomori.ikoyoPrefectureId, 2);
  });

  test('旅のしおり・カレンダー連携・JSON復元のテスト', () {
    final osakaNagoyaPlan = TripPlan.createOsakaNagoyaStarter();
    expect(osakaNagoyaPlan.title, contains('大阪・名古屋'));
    expect(osakaNagoyaPlan.totalDays, 3);
    expect(osakaNagoyaPlan.items.any((i) => i.title.contains('ジブリパーク')), isTrue);
    expect(osakaNagoyaPlan.toShareText(), contains('Day 1'));

    final spot = GeminiOutingService.getInitialSpots().first;
    final visitedSpot = spot.copyWith(
      isVisited: true,
      visitedDate: '2026/11/08',
      visitedRating: 5,
      visitedMemory: '子どもが大喜び！',
    );
    final restored = OutingSpot.fromJson(visitedSpot.toJson());
    expect(restored.isVisited, isTrue);
    expect(restored.visitedDate, '2026/11/08');
    expect(restored.visitedRating, 5);
    expect(restored.visitedMemory, '子どもが大喜び！');
    expect(restored.toTimeTreeCopyText(), contains(spot.title));
    expect(
      restored.toGoogleCalendarUrl(DateTime(2026, 11, 14)),
      contains('calendar/render'),
    );
    expect(restored.googleSearchUrl, contains('google.com/search'));
  });

  test('旧gourmetカテゴリが食事処（dining）へ自動集約フォールバックされるテスト', () {
    final oldGourmetJson = {
      'id': 'gourmet_old_1',
      'title': 'あ・ら・伊達な道の駅',
      'subtitle': '全国人気ナンバーワンの道の駅',
      'category': 'gourmet',
      'tags': ['food', 'kids'],
      'driveMinutes': 50,
      'distanceKm': 45.0,
      'scheduleText': '9:00〜18:00',
      'parkingInfo': '無料駐車場300台',
      'recommendPoints': ['ロイズソフトクリーム'],
      'aiTip': '',
      'address': '大崎市岩出山',
      'latitude': 38.65,
      'longitude': 140.85,
    };

    final spot = OutingSpot.fromJson(oldGourmetJson);
    expect(spot.category, SpotCategory.dining);
  });

  test('商用版：検索クォータ消費(1日10回)・リワード回復(+5)・課金無効時の挙動テスト', () async {
    expect(MonetizationService.enablePremiumSubscription, isFalse);
    expect(MonetizationService.freeDailySearchLimit, 10);
    expect(MonetizationService.rewardRecoveryAmount, 5);
    expect(await MonetizationService.isPremium(), isFalse);
    expect(
      await MonetizationService.getRemainingSearches(),
      MonetizationService.freeDailySearchLimit,
    );

    // 10回まで検索成功、11回目は上限到達でfalse
    for (int i = 0; i < MonetizationService.freeDailySearchLimit; i++) {
      expect(await MonetizationService.tryConsumeSearch(), isTrue);
    }
    expect(await MonetizationService.getRemainingSearches(), 0);
    expect(await MonetizationService.tryConsumeSearch(), isFalse);

    // リワード動画視聴で+5回回復
    final recovered = await MonetizationService.grantRewardSearchBonus();
    expect(recovered, MonetizationService.rewardRecoveryAmount);
    expect(await MonetizationService.tryConsumeSearch(), isTrue);
    expect(
      await MonetizationService.getRemainingSearches(),
      MonetizationService.rewardRecoveryAmount - 1,
    );

    // 課金UI無効時はsetPremium(true)を呼んでもisPremium()はfalseのまま通常運用される
    await MonetizationService.setPremium(true);
    expect(await MonetizationService.isPremium(), isFalse);
    expect(await MonetizationService.tryConsumeSearch(), isTrue);
    expect(
      await MonetizationService.getRemainingSearches(),
      MonetizationService.rewardRecoveryAmount - 2,
    );
  });

  test('商用版：常設7ジャンル定義＆初期5ジャンル（温泉・神社仏閣除外）＆Google検索・アフィリエイトURL生成テスト', () {
    expect(SpotCategory.commercialCategories.length, 7);
    expect(SpotCategory.defaultVisibleCategories.length, 5);
    expect(
      SpotCategory.defaultVisibleCategories.contains(SpotCategory.onsen),
      isFalse,
    );
    expect(
      SpotCategory.defaultVisibleCategories.contains(SpotCategory.sightseeing),
      isFalse,
    );
    expect(SpotCategory.fromKey('dining'), SpotCategory.dining);
    expect(
      SpotCategory.commercialCategories.contains(SpotCategory.event),
      isFalse,
    );
    expect(
      SpotCategory.commercialCategories.contains(SpotCategory.gourmet),
      isFalse,
    );

    expect(
      AffiliateLinkBuilder.buildGoogleEventSearchUrl(areaName: '宮城県'),
      contains('https://www.google.com/search?q='),
    );
    expect(
      AffiliateLinkBuilder.buildJalanUrl('松島 温泉'),
      contains('jalan.net'),
    );
    expect(
      ShiftJisEncoder.encodeUriComponent('秋保温泉'),
      '%8F%48%95%DB%89%B7%90%F2',
    );
    expect(
      AffiliateLinkBuilder.buildJalanUrl('秋保温泉'),
      contains('%258F%2548%2595%25DB%2589%25B7%2590%25F2'),
    );
    expect(
      AffiliateLinkBuilder.normalizeTravelKeyword('宮城・仙台・泉エリア 家族 温泉'),
      '仙台 温泉',
    );
    expect(
      AffiliateLinkBuilder.normalizeTravelKeyword(
          '宮城県柴田郡川崎町小野 国営みちのく杜の湖畔公園'),
      '宮城県 川崎町',
    );
    expect(
      AffiliateLinkBuilder.normalizeTravelKeyword('秋保温泉'),
      '秋保温泉',
    );
    expect(
      AffiliateLinkBuilder.buildAsoviewUrl('仙台 水族館'),
      contains('ck.jp.ap.valuecommerce.com/servlet/referral?sid=3792540&pid=892774195'),
    );
    expect(
      AffiliateLinkBuilder.buildRakutenTravelUrl('秋保温泉'),
      contains('travel.rakuten.co.jp'),
    );
    expect(
      AffiliateLinkBuilder.buildAmazonGoodsUrl('レジャーシート'),
      contains('amazon.co.jp'),
    );
  });

  test('全国47都道府県カスタム地域定義と最寄り都道府県判定（nearestTo）のテスト', () {
    expect(TohokuRegion.values.length, 47);
    expect(TohokuRegion.defaultTohokuRegions.length, 6);
    expect(TohokuRegion.allAreaGroups.length, 7);

    expect(TohokuRegion.fromKey('tokyo'), TohokuRegion.tokyo);
    expect(TohokuRegion.fromKey('unknown_key'), isNull);

    // 東京駅付近 -> 東京都
    expect(TohokuRegion.nearestTo(35.6812, 139.7671), TohokuRegion.tokyo);
    // 仙台市中心部 -> 宮城県
    expect(TohokuRegion.nearestTo(38.2682, 140.8694), TohokuRegion.miyagi);
    // 大阪市付近 -> 大阪府
    expect(TohokuRegion.nearestTo(34.6937, 135.5023), TohokuRegion.osaka);

    // 日本国内座標判定（isInJapan）
    expect(TohokuRegion.isInJapan(35.6812, 139.7671), isTrue); // 東京
    expect(TohokuRegion.isInJapan(43.0642, 141.3469), isTrue); // 北海道
    expect(TohokuRegion.isInJapan(26.2124, 127.6809), isTrue); // 沖縄
    expect(TohokuRegion.isInJapan(40.7128, -74.0060), isFalse); // ニューヨーク
    expect(TohokuRegion.isInJapan(51.5074, -0.1278), isFalse); // ロンドン
  });

  test('夫婦お気に入りの安全マージ同期（片方の上書きで相手が消えない＆2人とも昇格）テスト', () {
    final samples = GeminiOutingService.getInitialSpots();
    final spotA = samples[0].copyWith(isFavorite: true, pickedBy: PartnerPick.husband);
    final spotB = samples[1].copyWith(isFavorite: true, pickedBy: PartnerPick.wife);
    final spotCHusband = samples[2].copyWith(isFavorite: true, pickedBy: PartnerPick.husband);
    final spotCWife = samples[2].copyWith(isFavorite: true, pickedBy: PartnerPick.wife);

    // 1. 夫(ローカル)がAとCを持ち、妻(クラウド)がBとCだけを上書きした状態でもAが消えず、Cはbothになる
    final merged = CoupleSyncService.mergeSpotsForTesting(
      localSpots: [spotA, spotCHusband],
      localUpdated: {spotA.id: 1000, spotCHusband.id: 1000},
      cloudSpots: [spotB, spotCWife],
      cloudTimestamp: 2000,
      cloudUpdated: {spotB.id: 2000, spotCWife.id: 2000},
    );

    expect(merged.length, 3);
    expect(merged.any((s) => s.id == spotA.id), isTrue);
    expect(merged.any((s) => s.id == spotB.id), isTrue);
    final mergedC = merged.firstWhere((s) => s.id == spotCHusband.id);
    expect(mergedC.pickedBy, PartnerPick.both);

    // 2. 相手が明示的にspotAを削除（削除ログ時刻 > ローカル更新時刻）したときは削除される
    final mergedAfterDelete = CoupleSyncService.mergeSpotsForTesting(
      localSpots: [spotA],
      localUpdated: {spotA.id: 1000},
      cloudSpots: [spotB],
      cloudTimestamp: 3000,
      cloudUpdated: {spotB.id: 2000},
      cloudDeleted: {spotA.id: 3000},
    );
    expect(mergedAfterDelete.any((s) => s.id == spotA.id), isFalse);
    expect(mergedAfterDelete.any((s) => s.id == spotB.id), isTrue);
  });

  test('PartnerPickのindex後方互換（husband=0, wife=1, both=2）確認テスト', () {
    expect(PartnerPick.husband.index, 0);
    expect(PartnerPick.wife.index, 1);
    expect(PartnerPick.both.index, 2);
  });

  testWidgets('SafeChip群が文字切れせず完全ラベル表示＆タップ応答できるテスト',
      (WidgetTester tester) async {
    bool selected = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    SafeChoiceChip(
                      avatar: const Text('🎪'),
                      label: const Text('期間限定イベント'),
                      selected: selected,
                      onSelected: (v) => setState(() => selected = v),
                    ),
                    SafeActionChip(
                      label: const Text('🍽️ 周辺の食事処・ランチ'),
                      onPressed: () {},
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );

    expect(find.text('期間限定イベント'), findsOneWidget);
    expect(find.text('🍽️ 周辺の食事処・ランチ'), findsOneWidget);
    await tester.tap(find.text('期間限定イベント'));
    await tester.pumpAndSettle();
    expect(selected, isTrue);
  });

  test('思い出写真（visitedPhotos）のJSON保存・同期マージ・共有テキストテスト', () {
    const samplePhoto =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
    final baseSpot = GeminiOutingService.getInitialSpots().first;
    final spotWithPhoto = baseSpot.copyWith(
      isFavorite: true,
      isVisited: true,
      visitedDate: '2026/11/10',
      visitedMemory: '素敵な景色でした',
      visitedPhotos: const [samplePhoto],
    );

    final restoredFromJson = OutingSpot.fromJson(spotWithPhoto.toJson());
    expect(restoredFromJson.visitedPhotos, [samplePhoto]);

    final restoredFromSync = OutingSpot.fromJson(spotWithPhoto.toSyncJson());
    expect(restoredFromSync.visitedPhotos, [samplePhoto]);

    // クラウド側が写真未対応フォーマット等で空写真配列を送ってきた場合でもローカル写真を保護
    final merged = CoupleSyncService.mergeSpotsForTesting(
      localSpots: [spotWithPhoto],
      localUpdated: {spotWithPhoto.id: 1000},
      cloudSpots: [
        baseSpot.copyWith(isFavorite: true, isVisited: true, visitedPhotos: const []),
      ],
      cloudTimestamp: 2000,
      cloudUpdated: {spotWithPhoto.id: 2000},
    );
    expect(merged.first.visitedPhotos, [samplePhoto]);

    final shareText = CoupleSyncService.exportFavoritesShareText([spotWithPhoto], 'test-room');
    expect(shareText.contains('思い出写真: 1枚'), isTrue);
  });

  testWidgets('VisitedMemoryBoxと写真添付スタンプ編集ダイアログの表示・保存テスト',
      (WidgetTester tester) async {
    const samplePhoto =
        'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';
    final spot = GeminiOutingService.getInitialSpots().first.copyWith(
      isFavorite: true,
      isVisited: true,
      visitedDate: '2026/11/10',
      visitedMemory: '楽しかった！',
      visitedPhotos: const [samplePhoto],
    );
    OutingSpot? savedSpot;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) {
              return VisitedMemoryBox(
                spot: spot,
                onEditTap: () {
                  showVisitedStampEditorDialog(
                    context: context,
                    spot: spot,
                    onSave: (updated) => savedSpot = updated,
                  );
                },
              );
            },
          ),
        ),
      ),
    );

    expect(find.textContaining('楽しかった！'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await tester.tap(find.text('編集'));
    await tester.pumpAndSettle();

    expect(find.textContaining('思い出写真'), findsOneWidget);
    expect(find.text('アルバムから追加'), findsOneWidget);

    await tester.tap(find.text('保存する'));
    await tester.pumpAndSettle();

    expect(savedSpot, isNotNull);
    expect(savedSpot!.visitedPhotos, [samplePhoto]);
  });

  test('RegionTabManager: 自動エリア・手動固定の結合・重複除去・v1移行テスト', () {
    final tohoku = TohokuRegion.regionsByGroup('東北');
    final kanto = TohokuRegion.regionsByGroup('関東');

    // 自動(東北) + 手動(沖縄, 宮城県=東北と重複) -> 重複なしで東北のあとに沖縄が並ぶ
    final merged = RegionTabManager.mergeVisibleRegions(
      autoRegions: tohoku,
      manualRegions: const [TohokuRegion.okinawa, TohokuRegion.miyagi],
      autoEnabled: true,
    );
    expect(merged.length, tohoku.length + 1);
    expect(merged.last, TohokuRegion.okinawa);

    // GPSで別地方(関東)へ移動しても手動固定(沖縄)はそのまま残る
    final moved = RegionTabManager.mergeVisibleRegions(
      autoRegions: kanto,
      manualRegions: const [TohokuRegion.okinawa],
      autoEnabled: true,
    );
    expect(moved.contains(TohokuRegion.tokyo), isTrue);
    expect(moved.contains(TohokuRegion.miyagi), isFalse);
    expect(moved.contains(TohokuRegion.okinawa), isTrue);

    // 自動追従OFF時は手動のみ表示される
    final manualOnly = RegionTabManager.mergeVisibleRegions(
      autoRegions: kanto,
      manualRegions: const [TohokuRegion.okinawa],
      autoEnabled: false,
    );
    expect(manualOnly, const [TohokuRegion.okinawa]);

    // 旧v1保存が単一地方セット(東北6県)なら自動枠へ移行
    final migratedAuto = RegionTabManager.migrateLegacyRegions(tohoku);
    expect(migratedAuto.autoRegions.length, tohoku.length);
    expect(migratedAuto.manualRegions, isEmpty);

    // 旧v1保存がカスタム複数選択(宮城+沖縄)なら手動枠へ移行
    final migratedManual = RegionTabManager.migrateLegacyRegions(
      const [TohokuRegion.miyagi, TohokuRegion.okinawa],
    );
    expect(migratedManual.autoRegions, isEmpty);
    expect(
      migratedManual.manualRegions,
      const [TohokuRegion.miyagi, TohokuRegion.okinawa],
    );
  });

  test('距離優先クエリが地名を含まない純粋なカテゴリ検索語になっているかテスト', () {
    for (final cat in [null, ...SpotCategory.values]) {
      final q = GeminiOutingService.buildPureDistanceQueryForTesting(cat);
      expect(q.trim().isNotEmpty, isTrue);
      expect(q.contains('エリア'), isFalse);
      expect(q.contains('仙台'), isFalse);
      expect(q.contains('東京'), isFalse);
    }
    final defaultQ = GeminiOutingService.buildPureDistanceQueryForTesting(null);
    expect(defaultQ.contains('ランチ'), isFalse);
  });

  test('現在地選択中に他地域（神奈川・みなとみらい・広島等）を検索した際の地域判定テスト', () {
    expect(
      GeminiOutingService.detectQueryRegionForTesting('神奈川'),
      TohokuRegion.kanagawa,
    );
    expect(
      GeminiOutingService.detectQueryRegionForTesting('みなとみらい'),
      TohokuRegion.kanagawa,
    );
    expect(
      GeminiOutingService.detectQueryRegionForTesting('東京都'),
      TohokuRegion.tokyo,
    );
    expect(
      GeminiOutingService.detectQueryRegionForTesting('京都'),
      TohokuRegion.kyoto,
    );
    expect(
      GeminiOutingService.detectQueryRegionForTesting('広島'),
      TohokuRegion.hiroshima,
    );
    expect(
      GeminiOutingService.detectQueryRegionForTesting('山寺'),
      TohokuRegion.yamagata,
    );
    expect(
      GeminiOutingService.detectQueryRegionForTesting('ラーメン'),
      isNull,
    );
  });

  test('現在地ONのまま他県や複合ワード・純粋ワードを検索した際の検索プラン解決テスト', () {
    const sendaiLat = 38.2682;
    const sendaiLng = 140.8694;

    final kanagawaPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '神奈川',
      targetCategory: SpotCategory.tourism,
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
    );
    expect(kanagawaPlan.queryRegion, TohokuRegion.kanagawa);
    expect(kanagawaPlan.isMapSearch, isFalse);
    expect(kanagawaPlan.areaName, '神奈川県');
    expect(kanagawaPlan.specificKeyword, isEmpty);
    expect(
      kanagawaPlan.queries.any((q) => q.contains('神奈川県')),
      isTrue,
    );

    final kanagawaRamenPlan =
        GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '神奈川 ラーメン',
      targetCategory: SpotCategory.dining,
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
    );
    expect(kanagawaRamenPlan.queryRegion, TohokuRegion.kanagawa);
    expect(kanagawaRamenPlan.isMapSearch, isFalse);
    expect(
      kanagawaRamenPlan.queries.any((q) => q.contains('神奈川県 ラーメン')),
      isTrue,
    );

    final nearbyRamenPlan =
        GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: 'ラーメン',
      targetCategory: SpotCategory.dining,
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
    );
    expect(nearbyRamenPlan.queryRegion, isNull);
    expect(nearbyRamenPlan.isMapSearch, isTrue);
  });

  testWidgets('検索窓の×クリアボタンでは検索回数を消費せず入力クリアだけ行われるテスト',
      (WidgetTester tester) async {
    await tester.pumpWidget(const WeekendOutingApp());
    await tester.pumpAndSettle();

    expect(find.text('🔍 本日の検索 残り10回'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, '神奈川');
    await tester.pump();
    expect(find.byTooltip('クリア'), findsOneWidget);

    await tester.tap(find.byTooltip('クリア'));
    await tester.pumpAndSettle();

    expect(find.byTooltip('クリア'), findsNothing);
    expect(find.text('🔍 本日の検索 残り10回'), findsOneWidget);
  });

  test('現在地検索（すべて・単一ジャンル）の取得上限20件＆複数距離クエリ展開テスト', () {
    const sendaiLat = 38.2682;
    const sendaiLng = 140.8694;

    // 1. 「現在地」＋「すべて」：3ジャンル各20件（計60件枠）を取得
    final allPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '',
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
    );
    expect(allPlan.isMapSearch, isTrue);
    expect(allPlan.queries.length, 3);
    expect(allPlan.maxResultCounts, equals([20, 20, 20]));

    // 2. 「現在地」＋単一ジャンル：補完的な純粋距離クエリ2本×20件（地名を含まない）
    for (final cat in [
      SpotCategory.park,
      SpotCategory.tourism,
      SpotCategory.dining,
    ]) {
      final catPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
        query: '',
        targetCategory: cat,
        searchCenterLat: sendaiLat,
        searchCenterLng: sendaiLng,
      );
      expect(catPlan.isMapSearch, isTrue);
      expect(catPlan.queries.length, 2);
      expect(catPlan.maxResultCounts, equals([20, 20]));
      expect(catPlan.queries.every((q) => !q.contains('仙台') && !q.contains('宮城')), isTrue);
    }
  });

  test('検索範囲設定（デフォルト5km・5段階）とNearby Search併用プランの検証テスト', () {
    expect(GeminiOutingService.defaultSearchRadiusKm, 5);
    expect(GeminiOutingService.searchRadiusOptionsKm, equals([1, 3, 5, 10, 30]));

    const sendaiLat = 38.2682;
    const sendaiLng = 140.8694;

    // 1. 「現在地」＋「食事処」（半径3km）：Nearby Search + Text Search の2本、各20件、公式Table Aタイプ完備
    final diningPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '',
      targetCategory: SpotCategory.dining,
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
      searchRadiusKm: 3,
    );
    expect(diningPlan.isMapSearch, isTrue);
    expect(diningPlan.biasRadiusMeters, 3000.0);
    expect(diningPlan.hasNearbySearch, isTrue);
    expect(diningPlan.maxResultCounts, equals([20, 20]));
    final diningTypes = diningPlan.nearbyTypeGroups.expand((g) => g).toList();
    expect(
      diningTypes,
      containsAll([
        'restaurant',
        'ramen_restaurant',
        'japanese_restaurant',
        'cafe',
        'bakery',
        'pastry_shop',
      ]),
    );

    // 2. 「現在地」＋「すべて」（デフォルト5km）：3ジャンルすべて Nearby Search、各20件
    final allPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '',
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
    );
    expect(allPlan.biasRadiusMeters, 5000.0);
    expect(allPlan.hasNearbySearch, isTrue);
    expect(allPlan.nearbyTypeGroups.length, 3);
    expect(allPlan.maxResultCounts, equals([20, 20, 20]));
  });

  test('具体的な料理名（焼肉・ラーメン・寿司等）検索時は飲食店全般ワードを混ぜず直接検索するテスト', () {
    const sendaiLat = 38.2682;
    const sendaiLng = 140.8694;

    // 1. 現在地／地図検索 ＋「焼肉」（dining指定 / null指定）
    for (final cat in [SpotCategory.dining, null]) {
      final yakinikuMapPlan =
          GeminiOutingService.resolvePlacesSearchPlanForTesting(
        query: '焼肉',
        targetCategory: cat,
        searchCenterLat: sendaiLat,
        searchCenterLng: sendaiLng,
      );
      expect(yakinikuMapPlan.queries, equals(['焼肉']));
      expect(yakinikuMapPlan.hasNearbySearch, isFalse);
      expect(
        yakinikuMapPlan.queries.every(
          (q) =>
              !q.contains('そば') &&
              !q.contains('カフェ') &&
              !q.contains('道の駅') &&
              !q.contains('周辺'),
        ),
        isTrue,
      );
    }

    // 2. 地域タブ選択中 ＋「焼肉」
    final yakinikuRegionPlan =
        GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '焼肉',
      selectedRegion: TohokuRegion.miyagi,
      targetCategory: SpotCategory.dining,
    );
    expect(yakinikuRegionPlan.isMapSearch, isFalse);
    expect(yakinikuRegionPlan.queries, equals(['宮城県 焼肉']));

    // 3. 他県 ＋ 料理名（「神奈川 ラーメン」）
    final kanagawaRamenPlan =
        GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '神奈川 ラーメン',
      targetCategory: SpotCategory.dining,
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
    );
    expect(kanagawaRamenPlan.queries, equals(['神奈川県 ラーメン']));

    // 4. 都市名 ＋ 料理名（「仙台 焼肉」）
    final sendaiYakinikuPlan =
        GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '仙台 焼肉',
      targetCategory: SpotCategory.dining,
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
    );
    expect(sendaiYakinikuPlan.queryRegion, TohokuRegion.miyagi);
    expect(sendaiYakinikuPlan.queries, equals(['宮城県 仙台 焼肉']));

    // 5. 広義ワード・施設名 ＋ 食事処は従来どおり周辺ランチ全般を展開
    final genbikeiDiningPlan =
        GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '厳美渓',
      targetCategory: SpotCategory.dining,
      selectedRegion: TohokuRegion.iwate,
    );
    expect(genbikeiDiningPlan.queries.length, greaterThanOrEqualTo(2));
    expect(
      genbikeiDiningPlan.queries.any((q) => q.contains('周辺 ランチ')),
      isTrue,
    );

    final genbikeiLunchPlan =
        GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '厳美渓 ランチ',
      targetCategory: SpotCategory.dining,
      selectedRegion: TohokuRegion.iwate,
    );
    expect(genbikeiLunchPlan.queries.length, greaterThanOrEqualTo(2));
    expect(
      genbikeiLunchPlan.queries.any((q) => q.contains('そば') && q.contains('定食')),
      isTrue,
    );
  });

  test('ドライブ地図検索バーから遠方スポット（厳美渓 だんご等）を検索した際にカメラ移動判定がtrueになるテスト', () {
    const sendaiLat = 38.2682;
    const sendaiLng = 140.8694;
    const genbikeiLat = 38.9438;
    const genbikeiLng = 141.0507;

    // 1. 仙台中心 ＋「厳美渓 だんご」 -> 遠方・別地域なのでtrue
    expect(
      GeminiOutingService.shouldMoveMapCameraForQuery(
        query: '厳美渓 だんご',
        hasAnchorCenterSpot: false,
        currentCenterLat: sendaiLat,
        currentCenterLng: sendaiLng,
        firstSpotLat: genbikeiLat,
        firstSpotLng: genbikeiLng,
        searchRadiusKm: 10,
      ),
      isTrue,
    );

    // 2. 仙台中心 ＋「焼肉」（結果が仙台市内の半径5km以内） -> false（近場検索はそのまま維持）
    expect(
      GeminiOutingService.shouldMoveMapCameraForQuery(
        query: '焼肉',
        hasAnchorCenterSpot: false,
        currentCenterLat: sendaiLat,
        currentCenterLng: sendaiLng,
        firstSpotLat: 38.27,
        firstSpotLng: 140.87,
        searchRadiusKm: 5,
      ),
      isFalse,
    );

    // 3. クエリ空（チップ押下のみ） -> false
    expect(
      GeminiOutingService.shouldMoveMapCameraForQuery(
        query: '',
        hasAnchorCenterSpot: false,
        currentCenterLat: sendaiLat,
        currentCenterLng: sendaiLng,
        firstSpotLat: genbikeiLat,
        firstSpotLng: genbikeiLng,
        searchRadiusKm: 5,
      ),
      isFalse,
    );

    // 4. スポット詳細から「周辺を探す」（基準スポット指定） -> false
    expect(
      GeminiOutingService.shouldMoveMapCameraForQuery(
        query: '厳美渓 だんご',
        hasAnchorCenterSpot: true,
        currentCenterLat: sendaiLat,
        currentCenterLng: sendaiLng,
        firstSpotLat: genbikeiLat,
        firstSpotLng: genbikeiLng,
        searchRadiusKm: 5,
      ),
      isFalse,
    );

    // 5. 「厳美渓 だんご」の検索プランは岩手県へ解除され直接クエリになる
    final genbikeiDangoPlan =
        GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '厳美渓 だんご',
      searchCenterLat: sendaiLat,
      searchCenterLng: sendaiLng,
    );
    expect(genbikeiDangoPlan.queryRegion, TohokuRegion.iwate);
    expect(genbikeiDangoPlan.queries, equals(['岩手県 厳美渓 だんご']));
  });

  test('遠方キーワード検索（厳美渓）時に自宅寄りの無関係スポットより一致スポットが先頭に来るテスト', () {
    final base = GeminiOutingService.getInitialSpots().first;
    final kidsLand = base.copyWith(
      id: 'kids_land',
      title: 'キッズランド モーリー',
      subtitle: '室内遊び場',
      address: '岩手県一関市',
      distanceKm: 55.0,
      latitude: 38.88,
      longitude: 141.13,
    );
    final tenkoBridge = base.copyWith(
      id: 'tenko_bridge',
      title: '天工橋',
      subtitle: '渓谷の橋',
      address: '岩手県一関市厳美町',
      distanceKm: 64.2,
      latitude: 38.9445,
      longitude: 141.0510,
    );
    final genbikei = base.copyWith(
      id: 'genbikei',
      title: '厳美渓',
      subtitle: '景勝地',
      address: '岩手県一関市厳美町',
      distanceKm: 64.0,
      latitude: 38.9438,
      longitude: 141.0507,
    );

    final sorted = GeminiOutingService.sortSpotsForKeywordSearch(
      [kidsLand, tenkoBridge, genbikei],
      specificKeyword: '厳美渓',
    );
    expect(sorted.map((s) => s.title).toList(), equals(['厳美渓', '天工橋', 'キッズランド モーリー']));
  });

  testWidgets('モーダル表示中はGoogleマップのジェスチャーが無効化され、閉じると復帰する',
      (WidgetTester tester) async {
    expect(
      HomeScreen.resolveMapWebGestureHandling(isCurrentRoute: true),
      equals(WebGestureHandling.auto),
    );
    expect(
      HomeScreen.resolveMapWebGestureHandling(isCurrentRoute: false),
      equals(WebGestureHandling.none),
    );

    final handlingHistory = <WebGestureHandling>[];
    BuildContext? pageContext;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            pageContext = context;
            final isCurrent = ModalRoute.of(context)?.isCurrent ?? true;
            handlingHistory.add(
              HomeScreen.resolveMapWebGestureHandling(
                isCurrentRoute: isCurrent,
              ),
            );
            return const Scaffold(body: SizedBox.shrink());
          },
        ),
      ),
    );

    expect(handlingHistory.last, equals(WebGestureHandling.auto));

    showModalBottomSheet<void>(
      context: pageContext!,
      builder: (_) => const SizedBox(height: 120),
    );
    await tester.pumpAndSettle();
    expect(handlingHistory.last, equals(WebGestureHandling.none));

    Navigator.of(pageContext!).pop();
    await tester.pumpAndSettle();
    expect(handlingHistory.last, equals(WebGestureHandling.auto));
  });

  test('訪日客モード判定・観光庁ランキング順ジャンル・英語アフィリエイトURL生成テスト', () {
    // 1. URLパラメータ > 保存済み > 端末言語の優先順位
    expect(
      AppLocaleService.resolveInitialMode(
        currentUri: Uri.parse('https://example.com/?lang=en'),
        savedModeKey: 'ja',
        platformLanguageCode: 'ja',
      ),
      equals(AppDisplayMode.inboundEnglish),
    );
    expect(
      AppLocaleService.resolveInitialMode(
        currentUri: Uri.parse('https://example.com/?lang=ja'),
        savedModeKey: 'en',
        platformLanguageCode: 'en',
      ),
      equals(AppDisplayMode.japanese),
    );
    expect(
      AppLocaleService.resolveInitialMode(
        savedModeKey: 'en',
        platformLanguageCode: 'ja',
      ),
      equals(AppDisplayMode.inboundEnglish),
    );
    expect(
      AppLocaleService.resolveInitialMode(
        platformLanguageCode: 'ja',
      ),
      equals(AppDisplayMode.japanese),
    );
    expect(
      AppLocaleService.resolveInitialMode(
        platformLanguageCode: 'zh',
      ),
      equals(AppDisplayMode.inboundEnglish),
    );

    // 2. 観光庁ランキング順の7ジャンル
    expect(
      SpotCategory.inboundCategories,
      equals([
        SpotCategory.dining,
        SpotCategory.shopping,
        SpotCategory.nightlife,
        SpotCategory.tourism,
        SpotCategory.onsen,
        SpotCategory.sightseeing,
        SpotCategory.indoor,
      ]),
    );

    // 3. 英語アフィリエイトURL生成
    expect(
      AffiliateLinkBuilder.buildKlookUrl('Tokyo Japan'),
      contains('klook.com'),
    );
    expect(
      AffiliateLinkBuilder.buildBookingUrl('Kyoto Japan'),
      contains('booking.com'),
    );
    expect(
      AffiliateLinkBuilder.buildAgodaUrl('Osaka Japan'),
      contains('agoda.com'),
    );
    expect(
      AffiliateLinkBuilder.buildJapanEsimUrl(),
      contains('airalo.com/japan-esim'),
    );
    expect(
      AffiliateLinkBuilder.buildGoogleEventSearchUrl(
        areaName: 'Tokyo',
        isEnglish: true,
      ),
      contains('Japan'),
    );

    // 4. 英語検索プランが正しく都道府県・英語クエリに解決される
    final shibuyaPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: 'Shibuya ramen',
      isEnglish: true,
    );
    expect(shibuyaPlan.queryRegion, equals(TohokuRegion.tokyo));
    expect(shibuyaPlan.queries.first.toLowerCase(), contains('ramen'));

    final kyotoPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: 'Kyoto shrine',
      isEnglish: true,
    );
    expect(kyotoPlan.queryRegion, equals(TohokuRegion.kyoto));
    expect(kyotoPlan.queries.first.toLowerCase(), contains('kyoto'));
  });

  testWidgets('JP/ENボタンでおでかけナビとOdekake Japanを切り替えられるテスト',
      (WidgetTester tester) async {
    await tester.pumpWidget(const WeekendOutingApp());
    await tester.pumpAndSettle();

    expect(find.text('おでかけナビ'), findsOneWidget);
    expect(find.text('EN'), findsOneWidget);

    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();

    expect(find.text('Odekake Japan'), findsOneWidget);
    expect(find.text('JP'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
    expect(find.text('Food & Ramen'), findsOneWidget);
    expect(find.text('Shopping & Anime'), findsOneWidget);
    expect(find.text('Ramen'), findsOneWidget);
    expect(find.text('Halal'), findsOneWidget);
    expect(find.text('Rainy Day Mode'), findsOneWidget);
    expect(find.textContaining('Highlights'), findsWidgets);
    expect(find.text('Google Maps Reviews'), findsWidgets);
    expect(find.textContaining('本日の検索 残り'), findsNothing);
    expect(find.text('雨・寒い日安心モード'), findsNothing);
    expect(find.textContaining('おすすめポイント'), findsNothing);

    await tester.tap(find.text('JP'));
    await tester.pumpAndSettle();

    expect(find.text('おでかけナビ'), findsOneWidget);
  });

  test('都道府県タブ選択時は自宅距離ではなく人気度（評価×件数）順で並ぶテスト', () {
    final base = GeminiOutingService.getInitialSpots().first;
    final suburbSpot = base.copyWith(
      id: 'suburb',
      title: '郊外の施設',
      distanceKm: 280.0,
      googleRating: 3.6,
      googleRatingCount: 15,
      latitude: 35.72,
      longitude: 139.90,
    );
    final tokyoPopular = base.copyWith(
      id: 'tokyo_popular',
      title: '東京の超人気スポット',
      distanceKm: 310.0,
      googleRating: 4.5,
      googleRatingCount: 5200,
      latitude: 35.71,
      longitude: 139.81,
    );
    final sorted = GeminiOutingService.sortSpotsForRegionTab(
      [suburbSpot, tokyoPopular],
      region: TohokuRegion.tokyo,
    );
    expect(sorted.first.title, equals('東京の超人気スポット'));
  });

  testWidgets('英語モードの地域設定モーダルが英語とTop 6 Japanプリセットで表示されるテスト',
      (WidgetTester tester) async {
    await tester.pumpWidget(const WeekendOutingApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();

    final editAreasFinder = find.text('Edit Areas');
    await tester.ensureVisible(editAreasFinder);
    await tester.pumpAndSettle();
    await tester.tap(editAreasFinder);
    await tester.pumpAndSettle();

    expect(find.textContaining('Select Favorite Areas'), findsOneWidget);
    expect(find.text('+ Top 6 Japan'), findsOneWidget);
    expect(find.text('Tokyo'), findsWidgets);
    expect(find.text('Kyoto'), findsWidgets);
    expect(find.textContaining('Save & Apply'), findsOneWidget);
    expect(find.textContaining('よく行くお出かけ地域の設定'), findsNothing);
  });

  testWidgets('英語モードのスポット詳細シート・Saved・Trip Planタブが英語化されているテスト',
      (WidgetTester tester) async {
    await tester.pumpWidget(const WeekendOutingApp());
    await tester.pumpAndSettle();

    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();

    // スポット詳細シートを開いてボタン文言を確認
    final detailBtn = find.text('Details & Share').first;
    await tester.ensureVisible(detailBtn);
    await tester.pumpAndSettle();
    await tester.tap(detailBtn);
    await tester.pumpAndSettle();

    expect(find.textContaining('Klook Tours & Tickets (PR)'), findsOneWidget);
    expect(find.text('Create 1-Day Plan'), findsWidgets);
    expect(find.text('Add to Calendar'), findsOneWidget);
    expect(find.textContaining('Visited Stamp'), findsOneWidget);
    expect(find.textContaining('公式ページを開く'), findsNothing);
    expect(find.text('1日ドライブしおり作成'), findsNothing);
    expect(find.text('TimeTree・カレンダー連携'), findsNothing);
    expect(find.text('行ったよ！スタンプ'), findsNothing);

    // シートを閉じて Saved / Trip Plan タブへ移動
    Navigator.of(tester.element(find.text('Add to Calendar'))).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Saved'));
    await tester.pumpAndSettle();
    expect(find.text('Saved Spots & Memories'), findsOneWidget);

    await tester.tap(find.text('Trip Plan'));
    await tester.pumpAndSettle();
    expect(find.text('No Trip Plans Yet'), findsOneWidget);
    expect(find.text('Create New Trip Plan'), findsOneWidget);
  });

  test('英語モードの天気ラベル翻訳・チェーン店重複排除・王道検索クエリのテスト', () {
    final clearWeather = DailyWeather(
      date: DateTime(2027, 1, 2),
      weatherCodeLabel: '快晴',
      weatherIcon: '☀️',
      maxTemp: 11,
      minTemp: 2,
      rainProbability: 0,
    );
    final partlyCloudy = DailyWeather(
      date: DateTime(2027, 1, 3),
      weatherCodeLabel: '薄曇',
      weatherIcon: '⛅',
      maxTemp: 9,
      minTemp: 1,
      rainProbability: 10,
    );
    expect(clearWeather.englishWeatherLabel, 'Clear');
    expect(partlyCloudy.englishWeatherLabel, 'Partly Cloudy');
    final cloudySunny = DailyWeather(
      date: DateTime(2027, 1, 3),
      weatherCodeLabel: 'くもり時々晴',
      weatherIcon: '⛅',
      maxTemp: 7,
      minTemp: 1,
      rainProbability: 20,
    );
    expect(cloudySunny.englishWeatherLabel, 'Cloudy / Sunny');

    // チェーン店重複排除（支店違いを1件に集約）
    OutingSpot makeSpot(String id, String title, double rating, int count) {
      return OutingSpot(
        id: id,
        title: title,
        subtitle: '',
        category: SpotCategory.dining,
        tags: const [],
        driveMinutes: 20,
        distanceKm: 5,
        scheduleText: '',
        parkingInfo: '',
        recommendPoints: const [],
        aiTip: '',
        address: 'Tokyo',
        latitude: 35.6895,
        longitude: 139.6917,
        googleRating: rating,
        googleRatingCount: count,
      );
    }

    final deduped = GeminiOutingService.deduplicateChainSpots([
      makeSpot('1', 'MO-MO-PARADISE Shinjuku-Sanchome', 4.8, 6327),
      makeSpot('2', 'Mo-Mo-Paradise Shinjuku Meijidori', 4.9, 3103),
      makeSpot('3', 'Sensō-ji', 4.6, 103400),
    ]);
    expect(deduped.length, 2);
    expect(deduped.first.id, '1');
    expect(deduped.last.title, 'Sensō-ji');

    // 英語モード All / Food & Ramen のクエリ検証
    final allPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '',
      selectedRegion: TohokuRegion.tokyo,
      isEnglish: true,
    );
    final allQueries = allPlan.queries.join(' | ');
    expect(allQueries, isNot(contains('hidden gems local experiences')));
    expect(allQueries, contains('iconic tourist attractions landmarks shrines'));

    final foodPlan = GeminiOutingService.resolvePlacesSearchPlanForTesting(
      query: '',
      selectedRegion: TohokuRegion.tokyo,
      targetCategory: SpotCategory.dining,
      isEnglish: true,
    );
    final foodQueries = foodPlan.queries.join(' | ');
    expect(foodQueries, isNot(contains('wagyu')));
    expect(foodQueries, contains('best ramen tsukemen sushi'));
  });
}
