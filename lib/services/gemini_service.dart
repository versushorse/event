// Gemini AI / リアルタイムWebイベントスクレイピング / Google Places API (New) 統合検索サービス
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart' show DateTimeRange;
import 'package:http/http.dart' as http;
import '../config/api_keys.local.dart';
import '../models/outing_spot.dart';
import 'location_service.dart';

/// AI検索のレスポンス結果
class AiSearchResult {
  final String aiSummaryComment;
  final List<OutingSpot> spots;
  final bool isLiveAi;

  const AiSearchResult({
    required this.aiSummaryComment,
    required this.spots,
    this.isLiveAi = false,
  });
}

class GeminiOutingService {
  /// 商用版ではセキュリティ保護とアップデート余白のためGemini API連携を無効化する
  static const bool enableGeminiAi = false;
  static String get _effectiveGeminiApiKey => '';

  /// 検索範囲の選択肢（km）とデフォルト検索範囲（km）
  static const List<int> searchRadiusOptionsKm = [1, 3, 5, 10, 30];
  static const int defaultSearchRadiusKm = 5;

  static const List<String> _weekdayNames = ['', '月', '火', '水', '木', '金', '土', '日'];

  /// 基準日（省略時は今日）から見て「直近の週末（土曜日〜日曜日）」の日付範囲を返す
  /// 例: 11/9(月)に調べたら 11/14(土)〜11/15(日) を返す
  static DateTimeRange getUpcomingWeekendRange([DateTime? baseDate]) {
    final now = baseDate ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    late final DateTime saturday;
    late final DateTime sunday;

    if (today.weekday == DateTime.sunday) {
      // 日曜日に調べた場合は、その週末（前日の土曜〜当日の日曜）を対象とする
      saturday = today.subtract(const Duration(days: 1));
      sunday = today;
    } else {
      // 月〜土曜日に調べた場合は、直近の土曜日と翌日曜日を対象とする
      final daysUntilSat = DateTime.saturday - today.weekday;
      saturday = today.add(Duration(days: daysUntilSat));
      sunday = saturday.add(const Duration(days: 1));
    }

    return DateTimeRange(start: saturday, end: sunday);
  }

  /// 直近の週末の「翌週末（来週末）」の日付範囲を返す
  static DateTimeRange getFollowingWeekendRange([DateTime? baseDate]) {
    final upcoming = getUpcomingWeekendRange(baseDate);
    return DateTimeRange(
      start: upcoming.start.add(const Duration(days: 7)),
      end: upcoming.end.add(const Duration(days: 7)),
    );
  }

  /// 日付範囲を「11/14(土)〜11/15(日)」のような表示用文字列にフォーマットする
  static String formatDateRange(DateTimeRange range) {
    final s = range.start;
    final e = range.end;
    final sw = _weekdayNames[s.weekday];
    final ew = _weekdayNames[e.weekday];
    if (s.year == e.year && s.month == e.month && s.day == e.day) {
      return '${s.month}/${s.day}($sw)';
    }
    return '${s.month}/${s.day}($sw)〜${e.month}/${e.day}($ew)';
  }

  /// 直近の週末（土曜・日曜）の日付文字列を自動生成する（例: "11/14(土)〜11/15(日)"）
  static String getThisWeekendDates([DateTime? baseDate]) {
    return formatDateRange(getUpcomingWeekendRange(baseDate));
  }

  /// オフライン時・テスト環境用の初期代表スポットデータ（特定地域への偏りを排除した東京エリアの定番スポット）
  static List<OutingSpot> getInitialSpots() {
    final weekend = getThisWeekendDates();

    return [
      // 1. 大きな公園（国営昭和記念公園）
      OutingSpot(
        id: 'park_showa_kinen',
        title: '国営昭和記念公園',
        subtitle: '広大な芝生と大型トランポリン「ふわふわドーム」・サイクリングが楽しめる国営公園',
        category: SpotCategory.park,
        tags: const [
          SpotTag.kids,
          SpotTag.nature,
          SpotTag.toddler,
        ],
        driveMinutes: 45,
        distanceKm: 32.0,
        scheduleText: '9:30〜17:00（$weekend 営業）',
        parkingInfo: '大型駐車場あり（普通車900円・立川口/西立川口/砂川口）',
        recommendPoints: const [
          '雲の海（ふわふわドーム）やこどもの森の大型木製遊具など、小学生も夢中になれる遊び場が充実',
          '全長14kmのサイクリングコースやボート遊びで1日中アクティブに過ごせる',
          '四季折々の花畑や広大な「みんなの原っぱ」でのピクニックにも最適',
        ],
        aiTip: '「こどもの森」や「雲の海」を狙う場合は、西立川口または砂川口の駐車場に停めると徒歩移動が少なくて便利です。',
        address: '東京都立川市緑町3173',
        latitude: 35.7107,
        longitude: 139.3948,
        weatherText: '☀️ 快晴（ピクニック日和）',
        sourceInfo: '国営昭和記念公園 公式 / Googleマップ高評価',
        url: 'https://www.showakinen-koen.jp/',
        isFavorite: false,
        googleRating: 4.4,
        googleRatingCount: 12800,
        googleReviews: const [
          '★5: とても広大で遊具やサイクリング、季節の花まで1日では回りきれないほど楽しめます。',
          '★5: ふわふわドームや大型遊具に子どもが大興奮でした！レジャーシート持参でのピクニックに最高です。',
        ],
      ),

      // 2. 大きな公園（お台場海浜公園）
      OutingSpot(
        id: 'park_odaiba_marine',
        title: 'お台場海浜公園',
        subtitle: 'レインボーブリッジと東京湾を一望！砂浜散策や海辺の公園遊びが楽しめるベイエリアスポット',
        category: SpotCategory.park,
        tags: const [
          SpotTag.kids,
          SpotTag.nature,
          SpotTag.freeEntry,
        ],
        driveMinutes: 20,
        distanceKm: 8.5,
        scheduleText: '終日開放（$weekend 散策可能・入場無料）',
        parkingInfo: '公園駐車場・周辺商業施設駐車場あり',
        recommendPoints: const [
          '東京湾とレインボーブリッジを望む開放的な砂浜（おだいばビーチ）で海辺の散策ができる',
          '隣接する商業施設でランチや屋内施設と組み合わせやすく家族のお出かけに便利',
          '夕暮れ〜夜景の時間帯まで景色が美しく、親子で写真撮影も楽しめる',
        ],
        aiTip: '海沿いは風が出やすいため、少し羽織れる上着があると夕方の散策も快適です。',
        address: '東京都港区台場1-4',
        latitude: 35.6295,
        longitude: 139.7764,
        weatherText: '☀️ 晴れ（ベイエリア日和）',
        sourceInfo: '海上公園なび 公式 / Googleマップ高評価',
        url: 'https://www.tptc.co.jp/park/01_02',
        isFavorite: false,
        googleRating: 4.3,
        googleRatingCount: 9600,
        googleReviews: const [
          '★5: 景色が最高で家族でのんびり海辺を歩けました。商業施設もすぐ近くで食事にも困りません。',
          '★4: 砂浜や芝生があり、都会にいながら開放感を味わえる定番スポットです。',
        ],
      ),

      // 3. 温泉・日帰り銭湯（東京ドーム天然温泉 Spa LaQua）
      OutingSpot(
        id: 'onsen_spa_laqua',
        title: '東京ドーム天然温泉 Spa LaQua（スパ ラクーア）',
        subtitle: '都心で天然温泉と多彩な露天風呂・炭酸泉・休憩ラウンジを満喫できる都市型スパ施設',
        category: SpotCategory.onsen,
        tags: const [
          SpotTag.onsen,
          SpotTag.indoor,
          SpotTag.food,
        ],
        driveMinutes: 15,
        distanceKm: 5.5,
        scheduleText: '11:00〜翌9:00（$weekend 営業 ※入館年齢制限あり）',
        parkingInfo: '東京ドームシティ駐車場あり（提携割引あり）',
        recommendPoints: const [
          '地下1,700mから湧く天然温泉と露天風呂、炭酸泉でゆったりリフレッシュできる',
          '東京ドームシティ内で遊んだ後の立ち寄りやリラックスタイムに便利',
          '館内にレストランやカフェ、広い休憩スペースも充実',
        ],
        aiTip: '休日の夕方は混み合いやすいため、午前中や夜の落ち着いた時間帯の利用がゆったり過ごせます（小学生以上入館可）。',
        address: '東京都文京区春日1-1-1 ラクーアビル5〜9F',
        latitude: 35.7075,
        longitude: 139.7536,
        weatherText: '♨️ 天然温泉・露天風呂',
        sourceInfo: 'Spa LaQua 公式 / Googleマップ高評価',
        url: 'https://www.laqua.jp/spa/',
        isFavorite: false,
        googleRating: 4.1,
        googleRatingCount: 5400,
        googleReviews: const [
          '★4: 都心の真ん中で天然温泉に入れる贅沢な空間。休憩スペースや飲食も揃っていて1日くつろげます。',
          '★5: 施設がとても綺麗でリフレッシュに最適。東京ドームシティと合わせて楽しめます。',
        ],
      ),

      // 4. 温泉・日帰り銭湯（泉天空の湯 有明ガーデン）
      OutingSpot(
        id: 'onsen_izumi_tenku_ariake',
        title: '泉天空の湯 有明ガーデン',
        subtitle: '24時間営業＆天然温泉露天風呂！有明ガーデンのショッピングや食事と楽しめる温浴施設',
        category: SpotCategory.onsen,
        tags: const [
          SpotTag.onsen,
          SpotTag.food,
          SpotTag.indoor,
        ],
        driveMinutes: 22,
        distanceKm: 10.5,
        scheduleText: '24時間営業（$weekend 営業）',
        parkingInfo: '有明ガーデン大型駐車場あり（施設利用割引あり）',
        recommendPoints: const [
          '天然温泉や炭酸泉、ジェットバス、露天風呂など多彩なお風呂が揃う広々した温浴施設',
          '有明ガーデン直結で買い物や食事、子どもの遊び場と組み合わせやすい',
          '館内レストランやリラックスラウンジもありドライブ帰りの立ち寄り湯にも快適',
        ],
        aiTip: '有明ガーデンの駐車券サービスが使えるため、館内利用や食事と組み合わせるとお得に駐車できます。',
        address: '東京都江東区有明2-1-7 有明ガーデン5F',
        latitude: 35.6352,
        longitude: 139.7932,
        weatherText: '♨️ 天然温泉・リラックス',
        sourceInfo: '泉天空の湯 有明ガーデン 公式',
        url: 'https://www.shopping-sumitomo-rd.com/ariake/spa-izumi/',
        isFavorite: false,
        googleRating: 4.0,
        googleRatingCount: 3100,
        googleReviews: const [
          '★4: 新しくて館内がとても清潔。お風呂のあとにモールで食事もできるので家族で使いやすいです。',
          '★4: 炭酸泉と露天風呂が気持ちよく、ドライブ帰りに立ち寄りやすい立地です。',
        ],
      ),

      // 5. 屋内スポット（国立科学博物館）
      OutingSpot(
        id: 'indoor_national_museum_nature_science',
        title: '国立科学博物館（上野公園）',
        subtitle: '大迫力の恐竜骨格標本や宇宙・科学体験展示が揃う！雨の日も一日楽しめる総合科学博物館',
        category: SpotCategory.indoor,
        tags: const [
          SpotTag.toddler,
          SpotTag.indoor,
        ],
        driveMinutes: 18,
        distanceKm: 5.8,
        scheduleText: '9:00〜17:00（金・土曜は延長日あり・月曜休館）',
        parkingInfo: '上野恩賜公園周辺有料駐車場多数あり',
        recommendPoints: const [
          '地球館のティラノサウルスやトリケラトプスの全身骨格標本は子どもたちに大人気',
          '参加体験型の展示「コンパス」や実験シアターなど、小学生の知的好奇心をくすぐるコーナーが豊富',
          '全天候型の屋内施設なので、雨の日や暑い日・寒い日でも快適に1日過ごせる',
        ],
        aiTip: '週末は人気展示やシアターが混雑するため、朝9時台の開館直後に入館するとスムーズに見学できます。',
        address: '東京都台東区上野公園7-20',
        latitude: 35.7163,
        longitude: 139.7765,
        weatherText: '🏛️ 屋内施設（雨や寒い日も快適）',
        sourceInfo: '国立科学博物館 公式 / Googleマップ高評価',
        url: 'https://www.kahaku.go.jp/',
        isFavorite: false,
        googleRating: 4.5,
        googleRatingCount: 15400,
        googleReviews: const [
          '★5: 恐竜の標本や動物の剥製が見ごたえ抜群！小学生以下無料なのも家族連れに嬉しいです。',
          '★5: 日本館と地球館があり見どころだらけ。雨の日のお出かけ先として鉄板の博物館です。',
        ],
      ),

      // 6. 小さな公園（井の頭恩賜公園）
      OutingSpot(
        id: 'smallpark_inokashira',
        title: '井の頭恩賜公園',
        subtitle: '池のボート遊びや木陰の遊歩道・公園カフェ散策が心地よい緑豊かな定番公園',
        category: SpotCategory.smallPark,
        tags: const [
          SpotTag.nature,
          SpotTag.kids,
          SpotTag.freeEntry,
        ],
        driveMinutes: 35,
        distanceKm: 20.0,
        scheduleText: '終日開放（園内施設は日中営業）',
        parkingInfo: '井の頭公園第一・第二駐車場あり',
        recommendPoints: const [
          '井の頭池でのスワンボート体験や水辺の散歩道が親子のお出かけにぴったり',
          '木陰のベンチや芝生エリアが多く、テイクアウトしたパンやドリンクで気軽にピクニックできる',
          '吉祥寺駅周辺でのランチやショッピングとも組み合わせやすい立地',
        ],
        aiTip: '週末の日中は駐車場が満車になりやすいため、午前中の早い時間帯か周辺コインパーキングの利用がスムーズです。',
        address: '東京都武蔵野市御殿山1-18-31',
        latitude: 35.6997,
        longitude: 139.5742,
        weatherText: '☀️ 晴れ',
        sourceInfo: '東京都西部公園緑地事務所 公式',
        url: 'https://www.kensetsu.metro.tokyo.lg.jp/jimusho/seibuk/inokashira',
        isFavorite: false,
        googleRating: 4.4,
        googleRatingCount: 11200,
        googleReviews: const [
          '★5: 池の周りの散歩がとても気持ちよく、スワンボートに子どもも大喜びでした。',
          '★4: 四季折々の自然が綺麗で家族でのんびり散策するのに最適な公園です。',
        ],
      ),

      // 7. 神社仏閣（浅草寺・仲見世通り）
      OutingSpot(
        id: 'shrine_sensoji',
        title: '浅草寺・仲見世通り',
        subtitle: '雷門の大提灯と五重塔が象徴！歴史散策と仲見世での食べ歩きを楽しめる定番名所',
        category: SpotCategory.sightseeing,
        tags: const [
          SpotTag.baby,
          SpotTag.food,
          SpotTag.freeEntry,
        ],
        driveMinutes: 20,
        distanceKm: 6.5,
        scheduleText: '本堂開堂 6:00〜17:00（境内終日参拝可）',
        parkingInfo: '雷門地下駐車場ほか周辺パーキング多数あり',
        recommendPoints: const [
          '大きな赤提灯の雷門や五重塔は子どもの社会科・歴史見学や家族写真にぴったり',
          '仲見世通りには人形焼や揚げまんじゅうなど親子で楽しめる食べ歩きグルメが充実',
          '少し歩けば隅田公園や東京スカイツリー方面への散策もセットで楽しめる',
        ],
        aiTip: '午前10時前なら仲見世通りも比較的歩きやすく、ゆったり参拝と食べ歩きを楽しめます。',
        address: '東京都台東区浅草2-3-1',
        latitude: 35.7148,
        longitude: 139.7967,
        weatherText: '☀️ 晴れ（散策日和）',
        sourceInfo: '浅草寺 公式 / Googleマップ高評価',
        url: 'https://www.senso-ji.jp/',
        isFavorite: false,
        googleRating: 4.5,
        googleRatingCount: 68000,
        googleReviews: const [
          '★5: 雷門から本堂までの賑やかな雰囲気と歴史ある建築に家族みんなワクワクしました。',
          '★4: 仲見世通りの食べ歩きが楽しく、何度訪れても飽きない定番スポットです。',
        ],
      ),

      // 8. 地元グルメ・食事処（築地場外市場）
      OutingSpot(
        id: 'dining_tsukiji_outer_market',
        title: '築地場外市場',
        subtitle: '焼きたて玉子焼きや海鮮丼など名物グルメが集結！活気ある商店街で食べ歩き＆ランチ',
        category: SpotCategory.dining,
        tags: const [
          SpotTag.food,
          SpotTag.baby,
        ],
        driveMinutes: 15,
        distanceKm: 4.2,
        scheduleText: '店舗により異なる（目安 7:00〜14:00頃が中心）',
        parkingInfo: '築地川第一駐車場など周辺駐車場あり',
        recommendPoints: const [
          '海鮮丼や寿司、焼きたての玉子焼き・コロッケなど、家族でシェアしやすいグルメが豊富',
          '朝〜昼にかけて特に賑わい、市場ならではの活気を感じながら散策できる',
          '銀座・浜離宮恩賜庭園エリアも近く、食後の散策コースにも組み込みやすい',
        ],
        aiTip: '午後になると閉まるお店が多いため、午前10時〜12時頃の訪問が一番お店選びを楽しめます。',
        address: '東京都中央区築地4丁目・6丁目周辺',
        latitude: 35.6655,
        longitude: 139.7707,
        weatherText: '☀️ お出かけ日和',
        sourceInfo: '築地場外市場 公式 / Googleマップ高評価',
        url: 'https://www.tsukiji.or.jp/',
        isFavorite: false,
        googleRating: 4.3,
        googleRatingCount: 24500,
        googleReviews: const [
          '★5: 玉子焼きや新鮮な海鮮グルメの食べ歩きがとても楽しく、家族でお腹いっぱいになりました。',
          '★4: 午前中に行くとお店がたくさん開いていて活気があり、歩くだけでも楽しいです。',
        ],
      ),

      // 9. 観光地・名所（東京スカイツリータウン・東京ソラマチ）
      OutingSpot(
        id: 'tourism_tokyo_skytree',
        title: '東京スカイツリータウン・東京ソラマチ',
        subtitle: '関東一円を見渡す展望デッキ＆すみだ水族館・プラネタリウムが揃う全天候型観光拠点',
        category: SpotCategory.tourism,
        tags: const [
          SpotTag.indoor,
          SpotTag.food,
          SpotTag.toddler,
        ],
        driveMinutes: 22,
        distanceKm: 8.0,
        scheduleText: '10:00〜21:00（展望台・店舗により異なる）',
        parkingInfo: '東京スカイツリータウン駐車場完備（約950台）',
        recommendPoints: const [
          '地上350m・450mの展望台からのパノラマビューは小学生の記憶に残る絶景体験',
          '館内のすみだ水族館やプラネタリウム、キャラクターショップなど家族向け施設が充実',
          '駐車場や飲食店が多く、雨の日のお出かけ先としても非常に快適',
        ],
        aiTip: '展望デッキや水族館は事前にWebで日時指定チケットを確認しておくと当日の入場がスムーズです。',
        address: '東京都墨田区押上1-1-2',
        latitude: 35.7101,
        longitude: 139.8107,
        weatherText: '☀️ 絶景・屋内でも安心',
        sourceInfo: '東京スカイツリー 公式 / Googleマップ高評価',
        url: 'https://www.tokyo-skytree.jp/',
        isFavorite: false,
        googleRating: 4.5,
        googleRatingCount: 72000,
        googleReviews: const [
          '★5: 展望台からの眺めが圧巻で、ソラマチ内の水族館や食事と合わせて1日中楽しめました。',
          '★4: 屋内施設が充実しているので天気を気にせず家族で出かけられるのが魅力です。',
        ],
      ),
    ];
  }

  /// メイン検索エントリ：地域・期間・ジャンル・地図中心座標に応じて最適なリアルタイム検索を実行
  static Future<AiSearchResult> searchWithAi({
    required String query,
    required String departureArea,
    int maxDriveMinutes = 120,
    required List<OutingSpot> currentSpots,
    double? userLat,
    double? userLng,
    SpotCategory? targetCategory,
    Set<SpotCategory>? targetCategories,
    TohokuRegion selectedRegion = TohokuRegion.tokyo,
    DateTimeRange? targetDateRange,
    double? searchCenterLat,
    double? searchCenterLng,
    String? mapCenterLabel,
    int searchRadiusKm = defaultSearchRadiusKm,
    bool isEnglish = false,
  }) async {
    final apiKey = _effectiveGeminiApiKey;
    final mapsKey = AppApiKeys.googleMapsApiKey.trim();
    final cleanQuery = query.replaceAll(RegExp(r'[🎪🍠🍽️📸🏃♨️🏛️🌳⛩️🍔👶👦☔✨📍🚗🍎⛰️🌾🍒🍑]'), '').trim();

    final effectiveDateRange = targetDateRange ?? getUpcomingWeekendRange();
    final dateRangeText = formatDateRange(effectiveDateRange);

    // クエリやターゲットカテゴリから検索ジャンル（単一または複数）を判定
    final effectiveCategories = <SpotCategory>{...?targetCategories};
    if (targetCategory != null) {
      effectiveCategories.add(targetCategory);
    }
    if (effectiveCategories.isEmpty) {
      final inferred = _resolveSearchGenre(cleanQuery, null);
      if (inferred != null) {
        effectiveCategories.add(inferred);
      }
    }
    final SpotCategory? singleCategory =
        effectiveCategories.length == 1 ? effectiveCategories.first : null;

    // フリーワードに全国の都道府県名や主要観光地が含まれているか判定（含まれていれば現在地縛りを解除）
    final queryRegion = _detectQueryRegion(cleanQuery);
    final externalArea = queryRegion != null
        ? _ExternalAreaTarget(
            queryRegion.label,
            queryRegion.centerLat,
            queryRegion.centerLng,
          )
        : null;
    final double? effectiveSearchCenterLat =
        queryRegion != null ? null : searchCenterLat;
    final double? effectiveSearchCenterLng =
        queryRegion != null ? null : searchCenterLng;
    final String? effectiveMapCenterLabel =
        queryRegion != null ? null : mapCenterLabel;
    final TohokuRegion effectiveSelectedRegion = queryRegion ?? selectedRegion;
    final isMapAreaSearch =
        effectiveSearchCenterLat != null && effectiveSearchCenterLng != null;
    final areaDisplayLabel = isMapAreaSearch
        ? (effectiveMapCenterLabel ??
            _guessPrefectureOrCityName(
              effectiveSearchCenterLat,
              effectiveSearchCenterLng,
            ))
        : (externalArea?.prefName ?? effectiveSelectedRegion.label);

    // =========================================================================
    // 商用版メイン検索エンジン：
    // 他社Webサイトのスクレイピングを廃止し、Google Places API (New) ＋ Gemini AI
    // による公式APIベースの安心・安定検索を実行します。
    // =========================================================================
    if (mapsKey.isNotEmpty) {
      try {
        final placesResult = await _callGooglePlacesLiveSearch(
          mapsApiKey: mapsKey,
          query: cleanQuery,
          selectedRegion: effectiveSelectedRegion,
          externalArea: externalArea,
          targetDateRange: effectiveDateRange,
          userLat: userLat,
          userLng: userLng,
          searchCenterLat: effectiveSearchCenterLat,
          searchCenterLng: effectiveSearchCenterLng,
          mapCenterLabel: effectiveMapCenterLabel,
          targetCategory: singleCategory,
          targetCategories: effectiveCategories,
          searchRadiusKm: searchRadiusKm,
          isEnglish: isEnglish,
        );
        if (placesResult != null && placesResult.spots.isNotEmpty) {
          final finalSpots = placesResult.spots;

          if (apiKey.isNotEmpty) {
            final genreLabel = effectiveCategories.isNotEmpty
                ? effectiveCategories.map((c) => c.label).join('・')
                : '$areaDisplayLabelのお出かけ・ファミリースポット';
            final aiEnhanced = await _enhanceSpotsWithGeminiAi(
              apiKey: apiKey,
              query: cleanQuery.isEmpty ? genreLabel : cleanQuery,
              areaLabel: areaDisplayLabel,
              dateRangeLabel: dateRangeText,
              spots: finalSpots,
            );
            if (aiEnhanced != null) {
              return aiEnhanced;
            }
          }
          return AiSearchResult(
            aiSummaryComment: placesResult.aiSummaryComment,
            spots: finalSpots,
            isLiveAi: true,
          );
        }
      } catch (_) {}
    }

    // フォールバック（オフライン時・APIキー未設定時）
    return _fallbackCategorySearch(
      query: cleanQuery,
      areaLabel: areaDisplayLabel,
      targetCategory: singleCategory,
      targetCategories: effectiveCategories,
      userLat: userLat,
      userLng: userLng,
    );
  }

  /// 料理名・飲食店ジャンルなど、そのままGoogle Placesへ渡すべき具体的な食キーワード
  /// （「ランチ」「食事」「ご飯」「グルメ」など広義の語は含めず、場所周辺の食事全般検索を壊さない）
  static const List<String> _specificFoodKeywords = [
    '焼肉', '焼き肉', 'ホルモン', 'しゃぶしゃぶ', 'すき焼き', 'ステーキ', 'ハンバーグ',
    'とんかつ', 'トンカツ', '唐揚げ', 'からあげ', '焼き鳥', 'やきとり', '牛タン', 'ジンギスカン',
    'ラーメン', 'らーめん', 'つけ麺', 'まぜそば', '油そば', 'そば', '蕎麦', 'うどん', 'パスタ',
    'ピザ', 'イタリアン', 'フレンチ', '中華', '餃子', 'ぎょうざ', 'カレー', 'オムライス',
    '洋食', '和食', '天ぷら', 'うなぎ', '鰻', '寿司', 'すし', '回転寿司', '海鮮', '海鮮丼', '刺身',
    'カフェ', '喫茶店', 'コーヒー', 'パン', 'ベーカリー', 'パンケーキ', 'スイーツ', 'ケーキ',
    'ジェラート', 'アイス', 'ソフトクリーム', 'クレープ', 'ドーナツ', '和菓子', '団子', 'だんご',
    'ハンバーガー', 'ファミレス', 'バイキング', 'ビュッフェ', '食べ放題', '居酒屋',
    'お好み焼き', 'もんじゃ', 'たこ焼き', '韓国料理', 'タイ料理', '定食', '食堂', '弁当',
    '牛丼', '親子丼', 'かつ丼', 'カツ丼', 'サンドイッチ', 'おいも',
    // 訪日客向け英語グルメ・食事条件キーワード
    'ramen', 'sushi', 'wagyu', 'yakiniku', 'izakaya', 'matcha', 'tempura',
    'udon', 'soba', 'tonkatsu', 'curry', 'cafe', 'coffee', 'halal',
    'vegetarian', 'vegan', 'street food', 'seafood', 'bakery', 'dessert',
  ];

  /// 具体的な料理名・飲食店ジャンルを含むキーワードか判定する
  static bool _isSpecificFoodKeyword(String keyword) {
    if (keyword.isEmpty) return false;
    final lower = keyword.toLowerCase();
    return _specificFoodKeywords.any((w) => lower.contains(w.toLowerCase()));
  }

  /// クエリ文字列と選択カテゴリから検索ジャンルを判定
  static SpotCategory? _resolveSearchGenre(String cleanQuery, SpotCategory? explicitCategory) {
    if (explicitCategory != null) return explicitCategory;
    if (cleanQuery.isEmpty) return null;

    if (cleanQuery.contains('温泉') ||
        cleanQuery.contains('銭湯') ||
        cleanQuery.contains('サウナ') ||
        cleanQuery.contains('露天風呂') ||
        cleanQuery.contains('日帰り') ||
        cleanQuery.contains('スーパー銭湯') ||
        cleanQuery.contains('スパ') ||
        cleanQuery.contains('共同浴場') ||
        cleanQuery.contains('竜泉寺') ||
        cleanQuery.contains('スパメッツァ')) {
      return SpotCategory.onsen;
    }
    if (cleanQuery.contains('小さな公園') ||
        cleanQuery.contains('小さい公園') ||
        cleanQuery.contains('近所の公園') ||
        cleanQuery.contains('近くの公園') ||
        cleanQuery.contains('児童公園')) {
      return SpotCategory.smallPark;
    }
    if (cleanQuery.contains('大きな公園') ||
        cleanQuery.contains('大型公園') ||
        cleanQuery.contains('アスレチック') ||
        cleanQuery.contains('思いっきり') ||
        cleanQuery.contains('おもいっきり') ||
        cleanQuery.contains('遊具')) {
      return SpotCategory.park;
    }
    if (cleanQuery.contains('屋内') ||
        cleanQuery.contains('室内') ||
        cleanQuery.contains('雨') ||
        cleanQuery.contains('科学館') ||
        cleanQuery.contains('博物館') ||
        cleanQuery.contains('水族館') ||
        cleanQuery.contains('天文台') ||
        cleanQuery.contains('美術館')) {
      return SpotCategory.indoor;
    }
    if (cleanQuery.contains('観光地') ||
        cleanQuery.contains('名所') ||
        cleanQuery.contains('展望') ||
        cleanQuery.contains('絶景') ||
        cleanQuery.contains('城') ||
        cleanQuery.contains('渓谷') ||
        cleanQuery.contains('滝')) {
      return SpotCategory.tourism;
    }
    if (cleanQuery.contains('神社') ||
        cleanQuery.contains('仏閣') ||
        cleanQuery.contains('寺') ||
        cleanQuery.contains('御朱印') ||
        cleanQuery.contains('参拝') ||
        cleanQuery.contains('八幡宮') ||
        cleanQuery.contains('東照宮') ||
        cleanQuery.contains('稲荷') ||
        cleanQuery.toLowerCase().contains('shrine') ||
        cleanQuery.toLowerCase().contains('temple')) {
      return SpotCategory.sightseeing;
    }
    if (cleanQuery.toLowerCase().contains('shopping') ||
        cleanQuery.toLowerCase().contains('anime') ||
        cleanQuery.toLowerCase().contains('tax-free') ||
        cleanQuery.toLowerCase().contains('souvenir') ||
        cleanQuery.contains('ショッピング') ||
        cleanQuery.contains('アニメ') ||
        cleanQuery.contains('お土産')) {
      return SpotCategory.shopping;
    }
    if (cleanQuery.toLowerCase().contains('nightlife') ||
        cleanQuery.toLowerCase().contains('izakaya') ||
        cleanQuery.toLowerCase().contains('bar') ||
        cleanQuery.contains('繁華街') ||
        cleanQuery.contains('ナイトライフ') ||
        cleanQuery.contains('横丁')) {
      return SpotCategory.nightlife;
    }
    if (cleanQuery.contains('食事') ||
        cleanQuery.contains('ランチ') ||
        cleanQuery.contains('ご飯') ||
        cleanQuery.contains('ごはん') ||
        cleanQuery.contains('定食') ||
        cleanQuery.contains('レストラン') ||
        cleanQuery.contains('食堂') ||
        cleanQuery.contains('ラーメン') ||
        cleanQuery.contains('そば') ||
        cleanQuery.contains('蕎麦') ||
        cleanQuery.contains('うどん') ||
        cleanQuery.contains('カフェ') ||
        cleanQuery.contains('海鮮') ||
        cleanQuery.contains('肉') ||
        cleanQuery.contains('名物料理') ||
        _isSpecificFoodKeyword(cleanQuery)) {
      return SpotCategory.dining;
    }
    if (cleanQuery.contains('グルメ') ||
        cleanQuery.contains('おいも') ||
        cleanQuery.contains('パン') ||
        cleanQuery.contains('コーヒー') ||
        cleanQuery.contains('芋煮') ||
        cleanQuery.contains('キッチンカー')) {
      return SpotCategory.dining;
    }
    if (cleanQuery.contains('マルシェ') ||
        cleanQuery.contains('万博') ||
        cleanQuery.contains('道の駅') ||
        cleanQuery.contains('朝市') ||
        cleanQuery.contains('マーケット')) {
      return SpotCategory.tourism;
    }
    if (cleanQuery.contains('期間限定') ||
        cleanQuery.contains('イベント') ||
        cleanQuery.contains('催し') ||
        cleanQuery.contains('スタンプラリー') ||
        cleanQuery.contains('特別展') ||
        cleanQuery.contains('ライトアップ') ||
        cleanQuery.contains('フェス') ||
        cleanQuery.contains('まつり') ||
        cleanQuery.contains('祭り')) {
      return SpotCategory.tourism;
    }
    return null;
  }

  static const Map<TohokuRegion, List<String>> _regionKeywordMap = {
    TohokuRegion.miyagi: [
      '仙台', '松島', '秋保', '作並', '鳴子', '石巻', '気仙沼', '定義', '塩竈', '多賀城', '白石', '女川', '南三陸',
      'sendai', 'matsushima',
    ],
    TohokuRegion.yamagata: [
      '山寺', '立石寺', '天童', '東根', '上山', 'かみのやま', '米沢', '鶴岡', '酒田', '銀山', '寒河江', '尾花沢', '加茂水族館', '羽黒山', '蔵王温泉',
    ],
    TohokuRegion.iwate: [
      '盛岡', '平泉', '中尊寺', '一関', '花巻', '北上', '厳美渓', '猊鼻渓', '龍泉洞', '浄土ヶ浜', '小岩井',
    ],
    TohokuRegion.fukushima: [
      '郡山', '会津', '大内宿', '鶴ヶ城', 'いわき', '猪苗代', '裏磐梯', '五色沼', '飯坂', 'ハワイアンズ',
    ],
    TohokuRegion.akita: [
      '横手', '角館', '田沢湖', '男鹿', '乳頭温泉', '十文字',
    ],
    TohokuRegion.aomori: [
      '弘前', '八戸', '十和田', '奥入瀬', '浅虫', '恐山',
    ],
    TohokuRegion.hokkaido: ['札幌', '函館', '小樽', '旭川', '富良野', 'sapporo', 'hakodate', 'otaru', 'niseko'],
    TohokuRegion.ibaraki: ['水戸', 'つくば', '大洗', 'ひたちなか', '笠間'],
    TohokuRegion.tochigi: ['宇都宮', '那須', '日光', '鬼怒川', '佐野', '益子', 'nikko'],
    TohokuRegion.gunma: ['高崎', '前橋', '草津', '伊香保', 'みなかみ'],
    TohokuRegion.saitama: ['さいたま', '川越', '秩父', '長瀞', '越谷'],
    TohokuRegion.chiba: ['幕張', '浦安', '舞浜', '成田', '木更津', '房総', '銚子', 'ディズニー', 'narita'],
    TohokuRegion.tokyo: ['東京駅', '新宿', '渋谷', 'お台場', '浅草', '上野', '池袋', '立川', '八王子', '品川', '秋葉原', '高尾山', 'shibuya', 'shinjuku', 'asakusa', 'akihabara', 'ginza', 'ueno', 'harajuku', 'roppongi', 'odaiba'],
    TohokuRegion.kanagawa: ['横浜', '鎌倉', '箱根', '江ノ島', '江の島', '湘南', '横須賀', '川崎', '小田原', 'みなとみらい', 'yokohama', 'kamakura', 'hakone'],
    TohokuRegion.niigata: ['長岡', '越後湯沢', '苗場', '村上', '佐渡', '上越'],
    TohokuRegion.toyama: ['黒部', '立山'],
    TohokuRegion.ishikawa: ['金沢', '加賀', '能登', 'kanazawa'],
    TohokuRegion.fukui: ['東尋坊'],
    TohokuRegion.yamanashi: ['甲府', '河口湖', '富士急', '八ヶ岳', '清里'],
    TohokuRegion.nagano: ['松本', '上高地', '諏訪', '白馬', '善光寺', '軽井沢'],
    TohokuRegion.gifu: ['飛騨', '高山', '白川郷'],
    TohokuRegion.shizuoka: ['熱海', '伊豆', '浜松', '御殿場', '富士宮'],
    TohokuRegion.aichi: ['名古屋', 'ジブリパーク', 'レゴランド', '犬山', '岡崎', 'nagoya'],
    TohokuRegion.mie: ['伊勢'],
    TohokuRegion.shiga: ['琵琶湖'],
    TohokuRegion.kyoto: ['嵐山', '祇園', '宇治', 'gion', 'arashiyama'],
    TohokuRegion.osaka: ['梅田', '難波', 'なんば', 'USJ', 'ユニバ', 'dotonbori', 'namba', 'umeda'],
    TohokuRegion.hyogo: ['神戸', '有馬', '姫路', '淡路島', 'kobe', 'himeji'],
    TohokuRegion.wakayama: ['白浜'],
    TohokuRegion.tottori: ['鳥取砂丘'],
    TohokuRegion.shimane: ['出雲'],
    TohokuRegion.okayama: ['倉敷'],
    TohokuRegion.hiroshima: ['宮島', '厳島', 'miyajima'],
    TohokuRegion.kagawa: ['高松'],
    TohokuRegion.ehime: ['道後', '松山'],
    TohokuRegion.fukuoka: ['博多', '天神', '太宰府', '糸島', 'hakata', 'tenjin'],
    TohokuRegion.nagasaki: ['ハウステンボス', 'nagasaki'],
    TohokuRegion.kumamoto: ['阿蘇'],
    TohokuRegion.oita: ['別府', '由布院', '湯布院'],
    TohokuRegion.miyazaki: ['高千穂'],
    TohokuRegion.kagoshima: ['桜島'],
    TohokuRegion.okinawa: ['那覇', '美ら海', '恩納村', '石垣島', '宮古島', 'naha', 'ishigaki'],
  };

  /// テスト用：検索クエリから全国47都道府県を判定する
  static TohokuRegion? detectQueryRegionForTesting(String query) =>
      _detectQueryRegion(query);

  /// ドライブ地図の検索バーから別エリア・遠方スポットを検索した際に、
  /// 地図カメラを検索結果側へ自動移動すべきか判定する
  static bool shouldMoveMapCameraForQuery({
    required String query,
    required bool hasAnchorCenterSpot,
    required double currentCenterLat,
    required double currentCenterLng,
    required double? firstSpotLat,
    required double? firstSpotLng,
    required int searchRadiusKm,
  }) {
    if (hasAnchorCenterSpot) return false;
    final clean = query.trim();
    if (clean.isEmpty || firstSpotLat == null || firstSpotLng == null) {
      return false;
    }
    if (_detectQueryRegion(clean) != null) return true;
    final distKm = LocationService.calculateDistanceKm(
      startLat: currentCenterLat,
      startLng: currentCenterLng,
      endLat: firstSpotLat,
      endLng: firstSpotLng,
    );
    return distKm > searchRadiusKm;
  }

  /// キーワード検索時（遠方ランドマーク等）に、入力語に一致するスポットを最優先にし、
  /// その基準スポットに近い順で並べる（自宅から近い別スポットが先頭に来るのを防ぐ）
  static List<OutingSpot> sortSpotsForKeywordSearch(
    List<OutingSpot> spots, {
    required String specificKeyword,
  }) {
    if (spots.length <= 1 || specificKeyword.trim().isEmpty) {
      return List<OutingSpot>.from(spots);
    }
    final normalizedFull = specificKeyword.trim().toLowerCase();
    final tokens = normalizedFull
        .split(RegExp(r'[\s　]+'))
        .where((t) => t.isNotEmpty)
        .toList();

    int matchRank(OutingSpot s) {
      final title = s.title.trim().toLowerCase();
      if (title == normalizedFull) return 0; // 完全一致（例: 「厳美渓」）
      if (title.contains(normalizedFull)) return 1; // 全文部分一致
      if (tokens.length > 1 && tokens.every((t) => title.contains(t))) {
        return 1; // 全トークン一致
      }
      if (tokens.any((t) => title.contains(t))) return 2; // いずれかのトークン一致
      final sub = '${s.subtitle} ${s.address}'.toLowerCase();
      if (tokens.any((t) => sub.contains(t))) return 3; // 住所・説明文一致
      return 4;
    }

    final ranked = List<OutingSpot>.from(spots);
    ranked.sort((a, b) {
      final ra = matchRank(a);
      final rb = matchRank(b);
      if (ra != rb) return ra.compareTo(rb);
      return a.distanceKm.compareTo(b.distanceKm);
    });

    final bestAnchor = matchRank(ranked.first) <= 2 ? ranked.first : null;
    if (bestAnchor == null) {
      return ranked;
    }

    ranked.sort((a, b) {
      final ra = matchRank(a);
      final rb = matchRank(b);
      if (ra != rb && (ra <= 2 || rb <= 2)) {
        return ra.compareTo(rb);
      }
      final da = LocationService.calculateDistanceKm(
        startLat: bestAnchor.latitude,
        startLng: bestAnchor.longitude,
        endLat: a.latitude,
        endLng: a.longitude,
      );
      final db = LocationService.calculateDistanceKm(
        startLat: bestAnchor.latitude,
        startLng: bestAnchor.longitude,
        endLat: b.latitude,
        endLng: b.longitude,
      );
      return da.compareTo(db);
    });
    return ranked;
  }

  /// フリーワード内に全国47都道府県名や主要観光地が含まれているか判定
  static TohokuRegion? _detectQueryRegion(String query) {
    if (query.isEmpty) return null;
    final lowerQuery = query.toLowerCase();

    // 1. フル都道府県名（例: 「東京都」を「京都」より先に判定）
    for (final region in TohokuRegion.values) {
      if (query.contains(region.label)) {
        return region;
      }
    }

    // 2. 主要観光地・都市名キーワード（英語小文字にも対応）
    for (final entry in _regionKeywordMap.entries) {
      for (final kw in entry.value) {
        if (query.contains(kw) || lowerQuery.contains(kw.toLowerCase())) {
          return entry.key;
        }
      }
    }

    // 3. 短縮都道府県名・英語都道府県名（末尾の 都/府/県 を除いた名称。tokyo が kyoto より先に並ぶ）
    for (final region in TohokuRegion.values) {
      final shortName = region.label.replaceFirst(RegExp(r'(都|府|県)$'), '');
      if (shortName.isNotEmpty && query.contains(shortName)) {
        return region;
      }
      if (lowerQuery.contains(region.englishLabel.toLowerCase())) {
        return region;
      }
    }
    return null;
  }

  /// フリーワード内に他県名や主要観光地名が含まれている場合、その都道府県を優先する
  static TohokuRegion _resolveEffectiveTohokuRegion(
    String query,
    TohokuRegion selectedRegion,
  ) {
    return _detectQueryRegion(query) ?? selectedRegion;
  }

  /// 小学生連れファミリー、お祭り・フェス、公園・体験を最優先するための適性スコア算出
  static int _calculateFamilyEventScore(OutingSpot spot) {
    int score = 0;
    final text =
        '${spot.title} ${spot.subtitle} ${spot.recommendPoints.join(" ")} ${spot.parkingInfo} ${spot.address}'
            .toLowerCase();

    // 0. 子どもとお出かけ専門「いこーよ」の情報は最優先ブースト（+150点！）
    if (spot.sourceInfo.contains('いこーよ') || spot.id.startsWith('ikoyo_')) {
      score += 150;
    }

    // 1. 子ども・小学生・キャラクター・体験・遊び（最優先: +120点）
    const kidsWords = [
      'ポケモン', 'ピカチュウ', '恐竜', 'ダイナソー', 'アンパンマン', 'アニメ', 'キャラクター',
      '小学生', '子ども', 'こども', 'キッズ', '親子', 'ファミリー',
      'アスレチック', '体験', 'ワークショップ', '工作', 'クラフト', 'スタンプラリー',
      'クイズ', 'おしごと', '実験', 'サイエンス', 'プラネタリウム', '水族館', '動物', 'ふれあい',
      '遊具', 'トランポリン', 'すべり台', 'スライダー'
    ];
    for (final w in kidsWords) {
      if (text.contains(w.toLowerCase())) {
        score += 120;
        break;
      }
    }

    // 2. お祭り・フェス・マルシェ・収穫祭（高得点: +100点）
    const festivalWords = [
      '祭り', 'まつり', 'フェス', 'フェスティバル', 'マルシェ', '収穫祭', 'マーケット',
      '市', 'フリマ', 'バザー', '縁日', '花火', '物産展', 'フェア', '味覚', 'キャンペーン'
    ];
    for (final w in festivalWords) {
      if (text.contains(w.toLowerCase())) {
        score += 100;
        break;
      }
    }

    // 3. 公園・広場・自然（高得点: +80点）
    const parkWords = [
      '公園', '広場', '国営', '県民の森', '森林', '自然公園', '芝生', '緑地',
      'キャンプ', 'アウトドア', '湖畔'
    ];
    for (final w in parkWords) {
      if (text.contains(w.toLowerCase())) {
        score += 80;
        break;
      }
    }

    // 4. 無料駐車場・入場無料（便利度加点: +30点）
    if (spot.tags.contains(SpotTag.freeParking) || text.contains('無料駐車場')) {
      score += 30;
    }
    if (spot.tags.contains(SpotTag.freeEntry) ||
        text.contains('無料') ||
        text.contains('入場無料')) {
      score += 30;
    }

    // 5. ホテル催事・夜間・大人向け・アフタヌーンティー（減点: -150点）
    const adultWords = [
      'ホテル', 'ロイヤルパーク', 'アフタヌーンティー', 'シネマナイト', 'ナイトタイム',
      'ディナー', 'バー', '宿泊', 'ブライダル', '結婚式', '大人'
    ];
    for (final w in adultWords) {
      if (text.contains(w.toLowerCase())) {
        score -= 150;
        break;
      }
    }

    return score;
  }

  /// ファミリー適性スコアと所要時間によるスポット比較（スコア高優先 → 近い順）
  static int _compareSpotsForFamily(
    OutingSpot a,
    OutingSpot b, {
    double? centerLat,
    double? centerLng,
  }) {
    final scoreA = _calculateFamilyEventScore(a);
    final scoreB = _calculateFamilyEventScore(b);

    // スコア差がある場合はスコアが高い方を優先
    if (scoreA != scoreB) {
      return scoreB.compareTo(scoreA);
    }

    // スコアが同等の場合は距離・所要時間が近い順
    if (centerLat != null && centerLng != null) {
      final da = LocationService.calculateDistanceKm(
        startLat: centerLat,
        startLng: centerLng,
        endLat: a.latitude,
        endLng: a.longitude,
      );
      final db = LocationService.calculateDistanceKm(
        startLat: centerLat,
        startLng: centerLng,
        endLat: b.latitude,
        endLng: b.longitude,
      );
      return da.compareTo(db);
    }
    return a.driveMinutes.compareTo(b.driveMinutes);
  }

  /// スポット一覧をファミリー向け適性スコア順（お祭り・フェス・子ども向け優先）にソートする
  static List<OutingSpot> sortSpotsForFamily(
    List<OutingSpot> spots, {
    double? centerLat,
    double? centerLng,
  }) {
    final copy = List<OutingSpot>.from(spots);
    copy.sort((a, b) => _compareSpotsForFamily(
          a,
          b,
          centerLat: centerLat,
          centerLng: centerLng,
        ));
    return copy;
  }

  /// 英語モードで同一ブランド・チェーン店の重複を人気上位1店舗に整理する
  static List<OutingSpot> deduplicateChainSpots(List<OutingSpot> spots) {
    final seen = <String>{};
    final result = <OutingSpot>[];
    final stopWords = <String>{
      'shinjuku',
      'shibuya',
      'ginza',
      'roppongi',
      'asakusa',
      'harajuku',
      'ikebukuro',
      'akihabara',
      'ueno',
      'tokyo',
      'osaka',
      'kyoto',
      'yokohama',
      'nagoya',
      'fukuoka',
      'sapporo',
      'sendai',
      'meijidori',
      'sanchome',
      'chome',
      'honten',
      'main',
      'branch',
      'flagship',
      'store',
      'shop',
      'restaurant',
      'japan',
      'building',
      'bldg',
      'peace',
      'east',
      'west',
      'north',
      'south',
      'station',
      'area',
      'the',
      'and',
    };

    String brandKey(String title) {
      final cleaned = title
          .toLowerCase()
          .replaceAll(RegExp(r'\([^)]*\)'), ' ')
          .replaceAll(RegExp(r'[^a-z0-9\s\u3040-\u30ff\u4e00-\u9fff]'), ' ')
          .replaceAll(RegExp(r'\b\d+\b'), ' ')
          .trim();
      final tokens = cleaned
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty && !stopWords.contains(t))
          .toList();
      if (tokens.isEmpty) {
        return title.toLowerCase().trim();
      }
      // 先頭2トークン程度をブランド識別キーにする（例: "mo mo paradise"）
      return tokens.take(3).join(' ');
    }

    for (final s in spots) {
      final key = brandKey(s.title);
      if (seen.add(key)) {
        result.add(s);
      }
    }
    return result;
  }

  /// 都道府県タブ選択時は自宅からの距離ではなく「人気度（評価×レビュー件数）降順→県中心近い順」で並べる
  static List<OutingSpot> sortSpotsForRegionTab(
    List<OutingSpot> spots, {
    required TohokuRegion region,
  }) {
    double popularityScore(OutingSpot s) {
      final rating = s.googleRating ?? 0.0;
      final count = s.googleRatingCount ?? 0;
      return rating * math.log(count + 1);
    }

    final copy = List<OutingSpot>.from(spots);
    copy.sort((a, b) {
      final scoreCompare = popularityScore(b).compareTo(popularityScore(a));
      if (scoreCompare != 0) return scoreCompare;
      final da = LocationService.calculateDistanceKm(
        startLat: region.centerLat,
        startLng: region.centerLng,
        endLat: a.latitude,
        endLng: a.longitude,
      );
      final db = LocationService.calculateDistanceKm(
        startLat: region.centerLat,
        startLng: region.centerLng,
        endLat: b.latitude,
        endLng: b.longitude,
      );
      return da.compareTo(db);
    });
    return copy;
  }

  /// 座標からおおよその県名・エリア名を返す
  static String _guessPrefectureOrCityName(double lat, double lng) {
    if (!TohokuRegion.isInJapan(lat, lng)) {
      return '地図表示エリア周辺';
    }
    return '${TohokuRegion.nearestTo(lat, lng).label}エリア';
  }

  /// 検索クエリから全国都道府県名やジャンル定型語を除いた固有キーワードを取り出す
  static String _stripAreaAndGenreWords(String query) {
    var s = query;
    // 1. フル都道府県名（例: 「神奈川県」「東京都」）を先に除去して「県」等の残存を防止
    for (final region in TohokuRegion.values) {
      s = s.replaceAll(region.label, ' ');
    }
    // 2. 短縮都道府県名（例: 「神奈川」「東京」「北海道」）を除去
    for (final region in TohokuRegion.values) {
      final shortName = region.label.replaceFirst(RegExp(r'(都|府|県)$'), '');
      if (shortName.isNotEmpty) {
        s = s.replaceAll(shortName, ' ');
      }
      s = s.replaceAll(
        RegExp('\\b${RegExp.escape(region.englishLabel)}\\b',
            caseSensitive: false),
        ' ',
      );
    }
    // 3. ジャンル定型語を除去
    const words = [
      '期間限定イベント', '期間限定', 'イベント', 'グルメ・マルシェ', 'グルメ', 'マルシェ',
      '地元グルメ・食事処', '地元グルメ', '食事処', '観光地・名所', '観光地', '名所',
      '大きな公園（小学生）', '大きな公園', '小さな公園', '公園', '温泉・日帰り銭湯', '温泉', '銭湯',
      '屋内スポット', '屋内', '神社仏閣', '神社', '仏閣', '寺院',
      'ショッピング・アニメ', 'ショッピング', '繁華街・ナイトライフ', 'ナイトライフ',
    ];
    for (final w in words) {
      s = s.replaceAll(w, ' ');
    }
    return s.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// ジャンル単体ごとの Google Places API 検索クエリ群を生成する
  static List<String> _buildCategorySearchQueries(
    SpotCategory? category, {
    required String specificKeyword,
    required String queryPrefix,
    required String rawQuery,
    bool isEnglish = false,
  }) {
    if (isEnglish) {
      final prefix = specificKeyword.isNotEmpty ? specificKeyword : queryPrefix;
      switch (category) {
        case SpotCategory.dining:
        case SpotCategory.gourmet:
          return [
            '$prefix best ramen tsukemen sushi',
            '$prefix izakaya japanese restaurant local food market',
          ];
        case SpotCategory.shopping:
          return [
            '$prefix shopping anime souvenirs tax free',
            '$prefix department store electronics gifts',
          ];
        case SpotCategory.nightlife:
          return [
            '$prefix nightlife izakaya bar street food downtown',
            '$prefix night view shopping street alley',
          ];
        case SpotCategory.tourism:
          return [
            '$prefix scenic spot viewpoint castle garden',
            '$prefix nature landmark sightseeing attraction',
          ];
        case SpotCategory.onsen:
          return [
            '$prefix onsen hot spring public bath sento',
            '$prefix rotenburo spa sauna day use onsen',
          ];
        case SpotCategory.sightseeing:
          return [
            '$prefix shrine temple historic landmark',
            '$prefix shinto shrine buddhist temple torii',
          ];
        case SpotCategory.indoor:
          return [
            '$prefix museum aquarium art gallery indoor',
            '$prefix cultural experience workshop rainy day',
          ];
        case SpotCategory.park:
        case SpotCategory.smallPark:
          return ['$prefix park garden walking trail'];
        default:
          if (rawQuery.isNotEmpty) {
            return ['$rawQuery Japan sightseeing'];
          }
          return [
            '$prefix iconic tourist attractions landmarks shrines',
            '$prefix famous sightseeing shopping ramen sushi',
          ];
      }
    }
    switch (category) {
      case SpotCategory.event:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 週末イベント まつり', '$specificKeyword 周辺 マルシェ 催し物 フェスティバル']
            : [
                '$queryPrefix 週末イベント まつり 催し物 フェスティバル',
                '$queryPrefix マルシェ フリーマーケット クラフト市 収穫祭',
              ];

      case SpotCategory.onsen:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 温泉 日帰り入浴 露天風呂', '$specificKeyword 周辺 スーパー銭湯 銭湯 足湯']
            : [
                '$queryPrefix 日帰り温泉 温泉 露天風呂 源泉',
                '$queryPrefix スーパー銭湯 銭湯 サウナ スパ 共同浴場',
              ];

      case SpotCategory.indoor:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 科学館 博物館 水族館 記念館', '$specificKeyword 周辺 屋内 遊び場 美術館 体験施設']
            : [
                '$queryPrefix 科学館 博物館 水族館 天文台 美術館',
                '$queryPrefix 屋内遊び場 児童館 体験施設 こども館',
              ];

      case SpotCategory.park:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 大型公園 アスレチック 総合公園', '$specificKeyword 周辺 運動公園 自然公園 広場']
            : [
                '$queryPrefix 大型公園 総合公園 国営公園 県立公園 運動公園',
                '$queryPrefix フィールドアスレチック 冒険広場 大型遊具 森林公園',
              ];

      case SpotCategory.smallPark:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 公園 緑地 広場', '$specificKeyword 周辺 児童公園 親水公園']
            : [
                '$queryPrefix 公園 緑地 親水公園 芝生広場',
                '$queryPrefix 児童公園 近隣公園 街区公園',
              ];

      case SpotCategory.tourism:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 観光スポット 名所 展望台', '$specificKeyword 周辺 観光地 絶景 史跡 散策 道の駅']
            : [
                '$queryPrefix 観光スポット 名所 観光地 展望台 城跡',
                '$queryPrefix 渓谷 滝 絶景 ドライブスポット 観光名所 道の駅',
              ];

      case SpotCategory.sightseeing:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 神社 寺院 仏閣', '$specificKeyword 周辺 八幡宮 東照宮 観音']
            : [
                '$queryPrefix 神社 八幡宮 東照宮 稲荷神社 神宮',
                '$queryPrefix 寺院 仏閣 観音 不動尊 大社',
              ];

      case SpotCategory.shopping:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 ショッピング モール お土産 アニメ', '$specificKeyword 周辺 百貨店 家電量販店 雑貨']
            : [
                '$queryPrefix ショッピング モール お土産 アニメ',
                '$queryPrefix 百貨店 家電量販店 雑貨 免税',
              ];

      case SpotCategory.nightlife:
        return specificKeyword.isNotEmpty
            ? ['$specificKeyword 周辺 繁華街 居酒屋 横丁 食べ歩き', '$specificKeyword 周辺 夜景 ナイトスポット 屋台']
            : [
                '$queryPrefix 繁華街 居酒屋 横丁 食べ歩き',
                '$queryPrefix 夜景 ナイトスポット 屋台',
              ];

      case SpotCategory.dining:
      case SpotCategory.gourmet:
        return specificKeyword.isNotEmpty
            ? [
                '$specificKeyword 周辺 ランチ 美味しい 食事処',
                '$specificKeyword 周辺 名物 そば 定食 食堂 カフェ レストラン',
                '$specificKeyword 周辺 道の駅 ご当地グルメ 食べ歩き',
              ]
            : [
                '$queryPrefix ご当地グルメ 名物ランチ 食堂 定食屋',
                '$queryPrefix 人気ランチ 子連れ 美味しい レストラン',
                '$queryPrefix 道の駅 食堂 ドライブイン 名物料理',
              ];

      default:
        // フリーワード検索または「すべて」
        if (rawQuery.isNotEmpty) {
          return [
            '$rawQuery 周辺 観光 お出かけ スポット',
            '$rawQuery 周辺 公園 屋内施設 名所',
          ];
        }
        return [
          '$queryPrefix 大型公園 科学館 水族館 遊び場',
          '$queryPrefix 観光スポット 名所 展望台 道の駅',
        ];
    }
  }

  /// テスト用：Nearby Search (New) の公式Table A対象タイプ一覧を返す
  static List<String> buildNearbyIncludedTypesForTesting(
    SpotCategory? category,
  ) =>
      _buildNearbyIncludedTypes(category);

  /// Google Places API (New) searchNearby 用の公式Table Aタイプマッピング
  static List<String> _buildNearbyIncludedTypes(SpotCategory? category) {
    switch (category) {
      case SpotCategory.dining:
      case SpotCategory.gourmet:
        return const [
          'restaurant',
          'ramen_restaurant',
          'japanese_restaurant',
          'cafe',
          'bakery',
          'pastry_shop',
          'cake_shop',
        ];
      case SpotCategory.park:
        return const [
          'national_park',
          'state_park',
          'city_park',
          'park',
          'botanical_garden',
          'zoo',
        ];
      case SpotCategory.smallPark:
        return const [
          'playground',
          'park',
          'city_park',
          'garden',
        ];
      case SpotCategory.tourism:
        return const [
          'tourist_attraction',
          'observation_deck',
          'historical_landmark',
          'monument',
          'visitor_center',
          'rest_stop',
          'botanical_garden',
          'zoo',
        ];
      case SpotCategory.indoor:
        return const [
          'museum',
          'art_museum',
          'history_museum',
          'aquarium',
          'indoor_playground',
          'shopping_mall',
          'amusement_center',
          'bowling_alley',
        ];
      case SpotCategory.onsen:
        return const [
          'public_bath',
          'spa',
          'sauna',
          'japanese_inn',
        ];
      case SpotCategory.sightseeing:
        return const [
          'shinto_shrine',
          'buddhist_temple',
        ];
      case SpotCategory.shopping:
        return const [
          'shopping_mall',
          'department_store',
          'gift_shop',
          'book_store',
          'electronics_store',
        ];
      case SpotCategory.nightlife:
        return const [
          'bar',
          'pub',
          'night_club',
          'restaurant',
          'tourist_attraction',
        ];
      default:
        return const ['tourist_attraction', 'park', 'museum'];
    }
  }

  /// rankPreference: "DISTANCE" 時に地名を含めない純粋カテゴリ検索語リストを返す
  static List<String> _buildPureDistanceQueries(SpotCategory? category) {
    switch (category) {
      case SpotCategory.dining:
      case SpotCategory.gourmet:
        return const [
          'ランチ 食事処 レストラン 食堂 カフェ',
          'ご当地グルメ 名物料理 定食 ラーメン 道の駅',
        ];
      case SpotCategory.tourism:
        return const [
          '観光スポット 名所 展望台 道の駅',
          '絶景 史跡 城跡 景勝地 ドライブスポット',
        ];
      case SpotCategory.park:
        return const [
          '大型公園 総合公園 運動公園 広場',
          '森林公園 フィールドアスレチック 大型遊具 自然公園',
        ];
      case SpotCategory.smallPark:
        return const [
          '公園 児童公園 緑地 広場',
          '近隣公園 親水公園 芝生広場 遊具',
        ];
      case SpotCategory.indoor:
        return const [
          '科学館 博物館 水族館 美術館 屋内遊び場',
          'プラネタリウム 児童館 体験施設 記念館 ショッピングモール',
        ];
      case SpotCategory.onsen:
        return const [
          '日帰り温泉 温泉 スーパー銭湯 銭湯',
          '露天風呂 サウナ スパ 共同浴場 足湯',
        ];
      case SpotCategory.sightseeing:
        return const [
          '神社 寺院 仏閣',
          '八幡宮 稲荷神社 東照宮 観音 大社',
        ];
      case SpotCategory.shopping:
        return const [
          'ショッピング モール お土産 アニメ',
          '百貨店 家電量販店 雑貨',
        ];
      case SpotCategory.nightlife:
        return const [
          '繁華街 居酒屋 横丁 食べ歩き',
          '夜景 ナイトスポット 屋台',
        ];
      default:
        return const ['観光スポット 大きな公園 屋内遊び場 博物館'];
    }
  }

  /// rankPreference: "DISTANCE" 時に地名を含めない純粋カテゴリ検索語を返す
  static String buildPureDistanceQueryForTesting(SpotCategory? category) =>
      _buildPureDistanceQuery(category);

  static String _buildPureDistanceQuery(SpotCategory? category) =>
      _buildPureDistanceQueries(category).first;

  /// テスト用：Google Places 検索時の地域判定・検索クエリ組み立て結果を返す
  static ({
    TohokuRegion? queryRegion,
    bool isMapSearch,
    String areaName,
    String specificKeyword,
    List<String> queries,
    List<int> maxResultCounts,
    double biasRadiusMeters,
    bool hasNearbySearch,
    List<List<String>> nearbyTypeGroups,
  }) resolvePlacesSearchPlanForTesting({
    required String query,
    TohokuRegion selectedRegion = TohokuRegion.tokyo,
    double? searchCenterLat,
    double? searchCenterLng,
    String? mapCenterLabel,
    SpotCategory? targetCategory,
    Set<SpotCategory>? targetCategories,
    int searchRadiusKm = defaultSearchRadiusKm,
    bool isEnglish = false,
  }) {
    final plan = _resolvePlacesSearchPlan(
      query: query,
      selectedRegion: selectedRegion,
      searchCenterLat: searchCenterLat,
      searchCenterLng: searchCenterLng,
      mapCenterLabel: mapCenterLabel,
      targetCategory: targetCategory,
      targetCategories: targetCategories,
      searchRadiusKm: searchRadiusKm,
      isEnglish: isEnglish,
    );
    return (
      queryRegion: plan.queryRegion,
      isMapSearch: plan.isMapSearch,
      areaName: plan.areaName,
      specificKeyword: plan.specificKeyword,
      queries: plan.queryTasks
          .map(
            (t) => t.textQuery.isNotEmpty
                ? t.textQuery
                : 'nearby:${t.nearbyTypes!.join(',')}',
          )
          .toList(),
      maxResultCounts: plan.queryTasks.map((t) => t.maxResultCount).toList(),
      biasRadiusMeters: plan.biasRadiusMeters,
      hasNearbySearch: plan.queryTasks.any((t) => t.nearbyTypes != null),
      nearbyTypeGroups: plan.queryTasks
          .where((t) => t.nearbyTypes != null)
          .map((t) => t.nearbyTypes!)
          .toList(),
    );
  }

  /// Google Places API (New) の検索プラン（地域判定・現在地縛り解除・クエリ一覧）を解決する
  static ({
    TohokuRegion? queryRegion,
    _ExternalAreaTarget? externalArea,
    bool isMapSearch,
    double? effectiveSearchCenterLat,
    double? effectiveSearchCenterLng,
    TohokuRegion effectiveSelectedRegion,
    Set<SpotCategory> effectiveCategories,
    String areaName,
    String specificKeyword,
    bool isSpecificFoodQuery,
    double biasLat,
    double biasLng,
    int effectiveRadiusKm,
    double biasRadiusMeters,
    bool applyLocationBias,
    List<({
      SpotCategory? category,
      String textQuery,
      List<String>? nearbyTypes,
      bool rankByDistance,
      int maxResultCount,
    })> queryTasks,
  }) _resolvePlacesSearchPlan({
    required String query,
    required TohokuRegion selectedRegion,
    _ExternalAreaTarget? externalArea,
    double? searchCenterLat,
    double? searchCenterLng,
    String? mapCenterLabel,
    SpotCategory? targetCategory,
    Set<SpotCategory>? targetCategories,
    int searchRadiusKm = defaultSearchRadiusKm,
    bool isEnglish = false,
  }) {
    final cleanQuery = query
        .replaceAll(RegExp(r'[🎪🍠🍽️🍜🛍️🏮📸🏃♨️🏛️🌳⛩️🍔👶👦☔✨📍🚗🍎⛰️🌾🍒🍑]'), '')
        .trim();
    final queryRegion = _detectQueryRegion(cleanQuery);
    final resolvedExternalArea = externalArea ??
        (queryRegion != null
            ? _ExternalAreaTarget(
                isEnglish ? queryRegion.englishLabel : queryRegion.label,
                queryRegion.centerLat,
                queryRegion.centerLng,
              )
            : null);

    // 明示的な都道府県・観光地がクエリにある場合は「現在地／地図中心」縛りを解除
    final double? effectiveSearchCenterLat =
        resolvedExternalArea != null ? null : searchCenterLat;
    final double? effectiveSearchCenterLng =
        resolvedExternalArea != null ? null : searchCenterLng;
    final String? effectiveMapCenterLabel =
        resolvedExternalArea != null ? null : mapCenterLabel;

    final effectiveCategories = <SpotCategory>{...?targetCategories};
    if (targetCategory != null) {
      effectiveCategories.add(targetCategory);
    }

    final effectiveRegion =
        _resolveEffectiveTohokuRegion(cleanQuery, queryRegion ?? selectedRegion);
    final isMapSearch =
        effectiveSearchCenterLat != null && effectiveSearchCenterLng != null;

    final double biasLat = isMapSearch
        ? effectiveSearchCenterLat
        : (resolvedExternalArea?.defaultLat ?? effectiveRegion.centerLat);
    final double biasLng = isMapSearch
        ? effectiveSearchCenterLng
        : (resolvedExternalArea?.defaultLng ?? effectiveRegion.centerLng);

    final String areaName = isMapSearch
        ? (effectiveMapCenterLabel ??
            _guessPrefectureOrCityName(
              effectiveSearchCenterLat,
              effectiveSearchCenterLng,
            ).replaceAll('エリア', ''))
        : (resolvedExternalArea?.prefName ??
            (isEnglish ? effectiveRegion.englishLabel : effectiveRegion.label));

    final specificKeyword = _stripAreaAndGenreWords(cleanQuery);
    final isSpecificFoodQuery = _isSpecificFoodKeyword(specificKeyword);
    final String scopedKeyword = (resolvedExternalArea != null &&
            specificKeyword.isNotEmpty &&
            !specificKeyword.contains(areaName))
        ? '$areaName $specificKeyword'
        : specificKeyword;
    final queryPrefix =
        specificKeyword.isNotEmpty ? '$areaName $specificKeyword' : areaName;

    final int effectiveRadiusKm = searchRadiusKm.clamp(1, 50);
    final double biasRadiusMeters = isMapSearch
        ? effectiveRadiusKm * 1000.0
        : ((effectiveCategories.length == 1 &&
                effectiveCategories.first == SpotCategory.smallPark)
            ? 25000.0
            : 48000.0);

    // 現在地検索・地図周辺検索かつ具体キーワードなし時は、Nearby Search と純粋距離 Text Search を併用し、
    // 指定半径内の実在店舗・施設を距離順に漏れなく取得（リクエスト総数は従来と同等でコスト増なし）
    final useDistanceFirst = isMapSearch &&
        specificKeyword.isEmpty &&
        resolvedExternalArea == null;
    final queryTasks = <({
      SpotCategory? category,
      String textQuery,
      List<String>? nearbyTypes,
      bool rankByDistance,
      int maxResultCount,
    })>[];
    void addCategoryQueries(SpotCategory? cat) {
      if (isSpecificFoodQuery &&
          (cat == null ||
              cat == SpotCategory.dining ||
              cat == SpotCategory.gourmet)) {
        // 料理名・飲食店ジャンル指定時（「焼肉」「ラーメン」「寿司」など）は
        // 汎用ワード（そば・定食・カフェ・道の駅等）を連結せず、指定語を直接検索する
        final directQuery = isMapSearch
            ? specificKeyword
            : (scopedKeyword.contains(areaName)
                ? scopedKeyword
                : '$areaName $scopedKeyword');
        queryTasks.add((
          category: SpotCategory.dining,
          textQuery: directQuery,
          nearbyTypes: null,
          rankByDistance: isMapSearch,
          maxResultCount: 20,
        ));
        return;
      }
      if (useDistanceFirst) {
        if (cat == null) {
          for (final c in const [
            SpotCategory.tourism,
            SpotCategory.park,
            SpotCategory.indoor,
          ]) {
            queryTasks.add((
              category: c,
              textQuery: '',
              nearbyTypes: _buildNearbyIncludedTypes(c),
              rankByDistance: true,
              maxResultCount: 20,
            ));
          }
          return;
        }
        // 1本目：Nearby Search（公式Table Aタイプ指定＋厳密な範囲制限＋距離順）
        queryTasks.add((
          category: cat,
          textQuery: '',
          nearbyTypes: _buildNearbyIncludedTypes(cat),
          rankByDistance: true,
          maxResultCount: 20,
        ));
        // 2本目：補完用の純粋距離 Text Search
        queryTasks.add((
          category: cat,
          textQuery: _buildPureDistanceQuery(cat),
          nearbyTypes: null,
          rankByDistance: true,
          maxResultCount: 20,
        ));
        return;
      }
      final rawQueries = _buildCategorySearchQueries(
        cat,
        specificKeyword: scopedKeyword,
        queryPrefix: queryPrefix,
        rawQuery: cleanQuery,
        isEnglish: isEnglish,
      );
      for (final q in rawQueries) {
        queryTasks.add((
          category: cat,
          textQuery: q,
          nearbyTypes: null,
          rankByDistance: false,
          maxResultCount: 20,
        ));
      }
    }

    if (effectiveCategories.isEmpty) {
      addCategoryQueries(null);
    } else {
      for (final cat in effectiveCategories) {
        addCategoryQueries(cat);
      }
    }

    return (
      queryRegion: queryRegion,
      externalArea: resolvedExternalArea,
      isMapSearch: isMapSearch,
      effectiveSearchCenterLat: effectiveSearchCenterLat,
      effectiveSearchCenterLng: effectiveSearchCenterLng,
      effectiveSelectedRegion: effectiveRegion,
      effectiveCategories: effectiveCategories,
      areaName: areaName,
      specificKeyword: specificKeyword,
      isSpecificFoodQuery: isSpecificFoodQuery,
      biasLat: biasLat,
      biasLng: biasLng,
      effectiveRadiusKm: effectiveRadiusKm,
      biasRadiusMeters: biasRadiusMeters,
      applyLocationBias:
          isMapSearch || specificKeyword.isEmpty || isSpecificFoodQuery,
      queryTasks: queryTasks,
    );
  }

  static const String _placesFieldMask =
      'places.id,places.displayName,places.formattedAddress,places.location,places.rating,places.userRatingCount,places.editorialSummary,places.parkingOptions,places.goodForChildren,places.regularOpeningHours.weekdayDescriptions,places.reviews,places.types,places.websiteUri,places.googleMapsUri';

  /// Places API (New) の Text Search / Nearby Search タスク群を並列実行する
  /// HTTP 400 / 403 / 429 発生時はガードレールに従い自動リトライせず hadApiError を立てる
  static Future<({
    List<(SpotCategory?, Map<String, dynamic>)> entries,
    bool hadApiError,
  })> _executePlacesTasks({
    required String mapsApiKey,
    required List<({
      SpotCategory? category,
      String textQuery,
      List<String>? nearbyTypes,
      bool rankByDistance,
      int maxResultCount,
    })> queryTasks,
    required double biasLat,
    required double biasLng,
    required double radiusMeters,
    required bool applyLocationBias,
    bool isEnglish = false,
  }) async {
    final textUri = Uri.parse('https://places.googleapis.com/v1/places:searchText');
    final nearbyUri = Uri.parse('https://places.googleapis.com/v1/places:searchNearby');
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'X-Goog-Api-Key': mapsApiKey,
      'X-Goog-FieldMask': _placesFieldMask,
      'X-Goog-Maps-Solution-ID': 'gmp_git_agentskills_v1',
    };

    final responses = await Future.wait(
      queryTasks.map((task) {
        final isNearby = task.nearbyTypes != null && task.nearbyTypes!.isNotEmpty;
        final uri = isNearby ? nearbyUri : textUri;
        final reqBody = isNearby
            ? <String, dynamic>{
                'includedTypes': task.nearbyTypes,
                'languageCode': isEnglish ? 'en' : 'ja',
                'maxResultCount': task.maxResultCount,
                'rankPreference': task.rankByDistance ? 'DISTANCE' : 'POPULARITY',
                'locationRestriction': {
                  'circle': {
                    'center': {'latitude': biasLat, 'longitude': biasLng},
                    'radius': radiusMeters.clamp(1.0, 50000.0),
                  },
                },
              }
            : <String, dynamic>{
                'textQuery': task.textQuery,
                'languageCode': isEnglish ? 'en' : 'ja',
                'maxResultCount': task.maxResultCount,
                if (task.rankByDistance) 'rankPreference': 'DISTANCE',
                if (applyLocationBias)
                  'locationBias': {
                    'circle': {
                      'center': {'latitude': biasLat, 'longitude': biasLng},
                      'radius': radiusMeters.clamp(1.0, 50000.0),
                    },
                  },
              };
        return http
            .post(uri, headers: headers, body: jsonEncode(reqBody))
            .timeout(const Duration(seconds: 8))
            .catchError((_) => http.Response('', 500));
      }),
    );

    final entries = <(SpotCategory?, Map<String, dynamic>)>[];
    var hadApiError = false;
    for (var i = 0; i < responses.length; i++) {
      final response = responses[i];
      final sourceCat = queryTasks[i].category;
      if (response.statusCode == 400 ||
          response.statusCode == 403 ||
          response.statusCode == 429) {
        hadApiError = true;
        continue;
      }
      if (response.statusCode == 200 && response.bodyBytes.isNotEmpty) {
        final decoded =
            jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, dynamic>;
        final items = decoded['places'] as List<dynamic>? ?? [];
        for (final item in items) {
          if (item is Map<String, dynamic>) {
            entries.add((sourceCat, item));
          }
        }
      }
    }
    return (entries: entries, hadApiError: hadApiError);
  }

  // ===========================================================================
  // 2. Google Places API (New) による純粋な常設スポット大量検索エンジン
  //    イベントに引っ張られず、地域タブ・フリーワード・地図中心周辺のスポットを多数取得！
  // ===========================================================================
  static Future<AiSearchResult?> _callGooglePlacesLiveSearch({
    required String mapsApiKey,
    required String query,
    required TohokuRegion selectedRegion,
    _ExternalAreaTarget? externalArea,
    required DateTimeRange targetDateRange,
    double? userLat,
    double? userLng,
    double? searchCenterLat,
    double? searchCenterLng,
    String? mapCenterLabel,
    SpotCategory? targetCategory,
    Set<SpotCategory>? targetCategories,
    int searchRadiusKm = defaultSearchRadiusKm,
    bool isEnglish = false,
  }) async {
    final startLat = userLat ?? 38.3866;
    final startLng = userLng ?? 140.8712;

    final plan = _resolvePlacesSearchPlan(
      query: query,
      selectedRegion: selectedRegion,
      externalArea: externalArea,
      searchCenterLat: searchCenterLat,
      searchCenterLng: searchCenterLng,
      mapCenterLabel: mapCenterLabel,
      targetCategory: targetCategory,
      targetCategories: targetCategories,
      searchRadiusKm: searchRadiusKm,
      isEnglish: isEnglish,
    );
    final effectiveCategories = plan.effectiveCategories;
    final effectiveRegion = plan.effectiveSelectedRegion;
    final resolvedExternalArea = plan.externalArea;
    final isMapSearch = plan.isMapSearch;
    final specificKeyword = plan.specificKeyword;
    final queryTasks = plan.queryTasks;

    final firstRun = await _executePlacesTasks(
      mapsApiKey: mapsApiKey,
      queryTasks: queryTasks,
      biasLat: plan.biasLat,
      biasLng: plan.biasLng,
      radiusMeters: plan.biasRadiusMeters,
      applyLocationBias: plan.applyLocationBias,
      isEnglish: isEnglish,
    );
    final hadApiError = firstRun.hadApiError;
    final dateRangeText = formatDateRange(targetDateRange);
    final liveSpots = <OutingSpot>[];
    final seenPlaceIds = <String>{};

    void appendEntries(List<(SpotCategory?, Map<String, dynamic>)> placeEntries) {
      for (final entry in placeEntries) {
      final sourceCat = entry.$1;
      final raw = entry.$2;

      final id = raw['id'] as String? ?? 'place_${liveSpots.length}';
      if (seenPlaceIds.contains(id)) continue;
      seenPlaceIds.add(id);

      final displayNameMap = raw['displayName'] as Map<String, dynamic>?;
      final rawTitle = displayNameMap?['text'] as String? ?? '';
      if (rawTitle.isEmpty) continue;

      // ノイズ除去：単なる駐車場・葬儀場・墓地・オフィス等を除外
      if (rawTitle.endsWith('駐車場') ||
          rawTitle.contains('コインパーキング') ||
          rawTitle.contains('葬祭') ||
          rawTitle.contains('斎場') ||
          rawTitle.contains('霊園') ||
          rawTitle.contains('墓地') ||
          rawTitle.contains('管理事務所')) {
        continue;
      }

      final rawTypesPre = raw['types'] as List<dynamic>? ?? [];
      final placeTypesPre = rawTypesPre.map((e) => e.toString()).toList();
      // ツアー会社・旅行代理店オフィスを観光スポット結果から除外
      if (placeTypesPre.contains('travel_agency') ||
          placeTypesPre.contains('tour_agency')) {
        continue;
      }
      if (isEnglish) {
        final lowerTitle = rawTitle.toLowerCase();
        final isTourOperator = RegExp(
          r'\b(food\s*tours?|walking\s*tours?|tour\s*operator|tours?\s+japan|localized\s+tours?)\b',
        ).hasMatch(lowerTitle);
        if (isTourOperator || lowerTitle == 'tokyo localized') {
          continue;
        }
      }

      final locMap = raw['location'] as Map<String, dynamic>?;
      final lat = (locMap?['latitude'] as num?)?.toDouble();
      final lng = (locMap?['longitude'] as num?)?.toDouble();
      if (lat == null || lng == null) continue;

      final distKm = LocationService.calculateDistanceKm(
        startLat: startLat,
        startLng: startLng,
        endLat: lat,
        endLng: lng,
      );
      final driveMin = LocationService.estimateDriveMinutes(distKm);
      final rating = (raw['rating'] as num?)?.toDouble();
      final ratingCount = (raw['userRatingCount'] as num?)?.toInt() ?? 0;

      final ratingBadge = rating != null
          ? (isEnglish
              ? ' ★${rating.toStringAsFixed(1)} ($ratingCount reviews)'
              : ' ★${rating.toStringAsFixed(1)} ($ratingCount件)')
          : '';
      final rawAddress = (raw['formattedAddress'] as String? ?? '')
          .replaceFirst(RegExp(r'^日本、〒\d{3}-\d{4}\s*'), '')
          .replaceFirst('日本、', '');

      // 地域タブ指定時（かつ具体的な地名・目的地キーワードや他県を指定していない時）のみ、他県の無関係なスポットが混ざらないようチェック
      if (!isMapSearch &&
          resolvedExternalArea == null &&
          specificKeyword.isEmpty &&
          rawAddress.isNotEmpty) {
        final rawLower = rawAddress.toLowerCase();
        final hasOtherPref = TohokuRegion.values.any((r) {
          if (r == effectiveRegion) return false;
          if (rawAddress.contains(r.label)) return true;
          final enName = r.englishLabel.toLowerCase();
          return rawLower.contains(', $enName') || rawLower.contains(' $enName ');
        });
        if (hasOtherPref) continue;
      }

      final editorialMap = raw['editorialSummary'] as Map<String, dynamic>?;
      final editorial = editorialMap?['text'] as String?;

      final reviewsRaw = raw['reviews'] as List<dynamic>? ?? [];
      final reviewTexts = <String>[];
      final preferredReviews = <String>[];
      final fallbackReviews = <String>[];
      for (final rev in reviewsRaw) {
        if (rev is Map<String, dynamic>) {
          final textMap = rev['text'] as Map<String, dynamic>?;
          final t = textMap?['text'] as String?;
          final revRating = (rev['rating'] as num?)?.toInt();
          if (t != null && t.trim().isNotEmpty) {
            final cleanRev = t.replaceAll('\n', ' ').trim();
            reviewTexts.add(cleanRev);
            final shortRev = cleanRev.length > 95
                ? '${cleanRev.substring(0, 95)}...'
                : cleanRev;
            final starPrefix = revRating != null ? '★$revRating: ' : '💬 ';
            final formatted = '$starPrefix$shortRev';
            if (revRating == null || revRating >= 3) {
              preferredReviews.add(formatted);
            } else {
              fallbackReviews.add(formatted);
            }
          }
        }
      }
      final formattedGoogleReviews = <String>[
        ...preferredReviews,
        ...fallbackReviews,
      ].take(4).toList();

      // 駐車場オプション解析
      final parkingMap = raw['parkingOptions'] as Map<String, dynamic>?;
      String parkingLabel = isEnglish ? 'Parking available' : '専用駐車場・周辺駐車場あり';
      bool hasFreeParking = false;
      if (parkingMap != null) {
        final freeLot = parkingMap['freeParkingLot'] == true;
        final paidLot = parkingMap['paidParkingLot'] == true;
        if (freeLot) {
          parkingLabel = isEnglish
              ? 'Free parking'
              : '無料駐車場あり（Googleマップ確認済み）';
          hasFreeParking = true;
        } else if (paidLot) {
          parkingLabel = isEnglish
              ? 'Paid parking'
              : '有料駐車場あり（Googleマップ確認済み）';
        }
      }

      // 営業時間解析
      final hoursMap = raw['regularOpeningHours'] as Map<String, dynamic>?;
      final weekdayList = hoursMap?['weekdayDescriptions'] as List<dynamic>?;
      String scheduleLabel =
          isEnglish ? 'Open (check Google Maps)' : '$dateRangeText 営業';
      if (weekdayList != null && weekdayList.isNotEmpty) {
        final sat = weekdayList.firstWhere(
          (e) =>
              e.toString().contains('土曜日') ||
              e.toString().toLowerCase().contains('saturday'),
          orElse: () => '',
        );
        if (sat.toString().isNotEmpty) {
          scheduleLabel = isEnglish
              ? sat.toString().replaceFirst(
                    RegExp(r'^Saturday:\s*', caseSensitive: false),
                    'Weekend: ',
                  )
              : sat.toString().replaceAll('土曜日: ', '週末営業: ');
        }
      }

      // カテゴリとタグの決定
      final rawTypes = raw['types'] as List<dynamic>? ?? [];
      final placeTypes = rawTypes.map((e) => e.toString()).toList();
      final guessedCategory = _guessSpotCategory(
        rawTitle,
        editorial ?? '',
        placeTypes: placeTypes,
      );
      final SpotCategory category;
      if (effectiveCategories.length == 1) {
        category = effectiveCategories.first;
      } else if (effectiveCategories.length > 1) {
        category = effectiveCategories.contains(guessedCategory)
            ? guessedCategory
            : (sourceCat ?? effectiveCategories.first);
      } else {
        category = guessedCategory;
      }

      // おすすめポイント（Googleマップのレビューとは分離し、スポット自体の魅力・特徴・設備を表示）
      final points = <String>[];
      if (editorial != null && editorial.isNotEmpty) {
        points.add(editorial);
      } else {
        points.add(
          isEnglish
              ? '${category.localizedIcon(isEnglish: true)} Popular ${category.localizedLabel(isEnglish: true)} spot in Japan'
              : '${category.icon} ${category.label}として週末のお出かけに人気のスポット',
        );
      }
      points.add(
        isEnglish
            ? '📍 Area: $rawAddress'
            : '📍 エリア: $rawAddress（$parkingLabel）',
      );
      if (raw['goodForChildren'] == true) {
        points.add(
          isEnglish
              ? '✨ Great for families and groups'
              : '✨ 子ども連れやグループでも楽しみやすいスポット',
        );
      } else {
        points.add(
          isEnglish
              ? '🕒 $scheduleLabel'
              : '🕒 $scheduleLabel ｜ 周辺の観光やグルメ巡りにも好アクセス',
        );
      }

      // アドバイス抽出
      String tipText = isEnglish
          ? 'Great stop to pair with nearby food and sightseeing.'
          : 'お出かけやイベント帰りの立ち寄りスポットとしてもおすすめです。';
      for (final rText in reviewTexts) {
        if (rText.contains('駐車') ||
            rText.contains('混') ||
            rText.contains('広') ||
            rText.contains('子') ||
            rText.contains('湯') ||
            rText.contains('遊具')) {
          final snippet =
              rText.length > 80 ? '${rText.substring(0, 80)}...' : rText;
          tipText = 'ドライブメモ：「$snippet」';
          break;
        }
      }

      final titleAndDesc = '$rawTitle ${editorial ?? ''}';
      final tags = <SpotTag>{};
      if (hasFreeParking) tags.add(SpotTag.freeParking);
      if (titleAndDesc.contains('アスレチック') ||
          titleAndDesc.contains('遊具')) {
        tags.add(SpotTag.kids);
      }
      if (category == SpotCategory.park) {
        tags.add(SpotTag.kids);
        tags.add(SpotTag.nature);
      } else if (category == SpotCategory.onsen) {
        tags.add(SpotTag.onsen);
        tags.add(SpotTag.nature);
      } else if (category == SpotCategory.indoor) {
        tags.add(SpotTag.indoor);
        if (_isCommercialIndoorFacility(titleAndDesc)) {
          tags.add(SpotTag.baby);
        } else {
          tags.add(SpotTag.toddler);
        }
      } else if (category == SpotCategory.smallPark) {
        tags.add(SpotTag.nature);
        tags.add(SpotTag.freeEntry);
      } else if (category == SpotCategory.tourism) {
        tags.add(SpotTag.nature);
        tags.add(SpotTag.baby);
      } else if (category == SpotCategory.sightseeing) {
        tags.add(SpotTag.baby);
      } else if (category == SpotCategory.dining ||
          category == SpotCategory.gourmet) {
        tags.add(SpotTag.food);
        tags.add(SpotTag.baby);
      }

      final websiteUri = raw['websiteUri'] as String?;
      final mapsUri = raw['googleMapsUri'] as String?;
      final spotUrl = websiteUri ?? mapsUri ?? '';

      liveSpots.add(
        OutingSpot(
          id: 'google_place_$id',
          title: rawTitle,
          subtitle: editorial ??
              (isEnglish
                  ? 'Google rating$ratingBadge · Popular ${category.localizedLabel(isEnglish: true)} spot'
                  : 'Google評価$ratingBadge！${category.label}の人気スポット'),
          category: category,
          tags: tags.toList(),
          driveMinutes: driveMin,
          distanceKm: distKm,
          scheduleText: scheduleLabel,
          parkingInfo: parkingLabel,
          recommendPoints: points,
          aiTip: tipText,
          address: rawAddress,
          latitude: lat,
          longitude: lng,
          weatherText: isEnglish
              ? (category == SpotCategory.indoor
                  ? '🏛️ Indoor spot (rainy-day friendly)'
                  : (category == SpotCategory.onsen
                      ? '♨️ Onsen & bathhouse'
                      : '☀️ Sightseeing spot'))
              : (category == SpotCategory.indoor
                  ? '🏛️ 屋内施設（雨や寒い日も快適）'
                  : (category == SpotCategory.onsen
                      ? '♨️ 温泉・日帰り入浴（立ち寄り湯に最適）'
                      : '☀️ お出かけスポット')),
          sourceInfo: isEnglish
              ? 'Google Places Live Search$ratingBadge'
              : 'Google Places リアルタイム検索$ratingBadge',
          url: spotUrl,
          googleRating: rating,
          googleRatingCount: ratingCount > 0 ? ratingCount : null,
          googleReviews: formattedGoogleReviews,
        ),
      );
    }
    }

    appendEntries(firstRun.entries);

    var filteredSpots = liveSpots;
    bool usedFarKeywordFallback = false;
    int? expandedFallbackKm;
    if (isMapSearch) {
      final centerLat = plan.effectiveSearchCenterLat!;
      final centerLng = plan.effectiveSearchCenterLng!;
      if (specificKeyword.isEmpty) {
        final withinSelected = liveSpots.where((s) {
          final distFromMapCenter = LocationService.calculateDistanceKm(
            startLat: centerLat,
            startLng: centerLng,
            endLat: s.latitude,
            endLng: s.longitude,
          );
          return distFromMapCenter <= plan.effectiveRadiusKm;
        }).toList();

        if (withinSelected.length >= 3) {
          filteredSpots = withinSelected;
        } else {
          final expandedKm = plan.effectiveRadiusKm < 10 ? 15 : 30;
          var expandedList = liveSpots.where((s) {
            final d = LocationService.calculateDistanceKm(
              startLat: centerLat,
              startLng: centerLng,
              endLat: s.latitude,
              endLng: s.longitude,
            );
            return d <= expandedKm;
          }).toList();

          if (expandedList.length < 3 &&
              !hadApiError &&
              plan.effectiveRadiusKm < 30) {
            final extraRun = await _executePlacesTasks(
              mapsApiKey: mapsApiKey,
              queryTasks: queryTasks,
              biasLat: plan.biasLat,
              biasLng: plan.biasLng,
              radiusMeters: expandedKm * 1000.0,
              applyLocationBias: plan.applyLocationBias,
              isEnglish: isEnglish,
            );
            appendEntries(extraRun.entries);
            expandedList = liveSpots.where((s) {
              final d = LocationService.calculateDistanceKm(
                startLat: centerLat,
                startLng: centerLng,
                endLat: s.latitude,
                endLng: s.longitude,
              );
              return d <= expandedKm;
            }).toList();
          }

          if (expandedList.isNotEmpty) {
            filteredSpots = expandedList;
            expandedFallbackKm = expandedKm;
          } else {
            filteredSpots = withinSelected;
          }
        }
      } else {
        final nearbySpots = liveSpots.where((s) {
          final distFromMapCenter = LocationService.calculateDistanceKm(
            startLat: centerLat,
            startLng: centerLng,
            endLat: s.latitude,
            endLng: s.longitude,
          );
          return distFromMapCenter <= 45.0;
        }).toList();
        if (nearbySpots.isNotEmpty) {
          filteredSpots = nearbySpots;
        } else {
          usedFarKeywordFallback = true;
        }
      }
    }

    if (filteredSpots.isEmpty) return null;

    // 同一施設の重複ゲートのみ集約（別施設を誤って消さない）
    final aggregatedSpots = _deduplicateAndAggregateSpots(filteredSpots);

    // 地図中心検索なら地図中心から近い順、キーワード検索時は一致スポット優先＆その周辺近い順
    if (isMapSearch && !usedFarKeywordFallback) {
      final centerLat = plan.effectiveSearchCenterLat!;
      final centerLng = plan.effectiveSearchCenterLng!;
      aggregatedSpots.sort((a, b) {
        final da = LocationService.calculateDistanceKm(
          startLat: centerLat,
          startLng: centerLng,
          endLat: a.latitude,
          endLng: a.longitude,
        );
        final db = LocationService.calculateDistanceKm(
          startLat: centerLat,
          startLng: centerLng,
          endLat: b.latitude,
          endLng: b.longitude,
        );
        return da.compareTo(db);
      });
    } else if (specificKeyword.isNotEmpty) {
      final sorted = sortSpotsForKeywordSearch(
        aggregatedSpots,
        specificKeyword: specificKeyword,
      );
      aggregatedSpots
        ..clear()
        ..addAll(sorted);
    } else {
      final sorted = sortSpotsForRegionTab(
        aggregatedSpots,
        region: effectiveRegion,
      );
      final deduped = (isEnglish && specificKeyword.isEmpty)
          ? deduplicateChainSpots(sorted)
          : sorted;
      aggregatedSpots
        ..clear()
        ..addAll(deduped);
    }

    final genreLabel = isEnglish
        ? (plan.isSpecificFoodQuery
            ? '"$query"'
            : (effectiveCategories.isNotEmpty
                ? effectiveCategories
                    .map((c) => c.localizedLabel(isEnglish: true))
                    .join(', ')
                : (query.isEmpty ? 'recommended' : '"$query"')))
        : (plan.isSpecificFoodQuery
            ? '「$query」'
            : (effectiveCategories.isNotEmpty
                ? effectiveCategories.map((c) => c.label).join('・')
                : (query.isEmpty ? 'おすすめスポット' : '「$query」')));
    return AiSearchResult(
      aiSummaryComment: isEnglish
          ? (usedFarKeywordFallback
              ? '📍 Found ${aggregatedSpots.length} $genreLabel spots near "$query"!'
              : (expandedFallbackKm != null
                  ? '📍 Expanded radius to ${expandedFallbackKm}km and found ${aggregatedSpots.length} $genreLabel spots!'
                  : (isMapSearch
                      ? '🗺️ Found ${aggregatedSpots.length} $genreLabel spots on this map (within ${plan.effectiveRadiusKm}km)!'
                      : '📍 Found ${aggregatedSpots.length} $genreLabel spots in ${plan.areaName}!')))
          : (usedFarKeywordFallback
              ? '📍 【「$query」周辺】の【$genreLabel】を ${aggregatedSpots.length}件 取得しました！'
              : (expandedFallbackKm != null
                  ? '📍 指定の半径${plan.effectiveRadiusKm}km圏内はスポットが少なかったため、周辺 ${expandedFallbackKm}km まで広げて【$genreLabel】を ${aggregatedSpots.length}件 取得しました！'
                  : (isMapSearch
                      ? '🗺️ 地図の表示エリア（${plan.areaName}・半径${plan.effectiveRadiusKm}km以内）にある【$genreLabel】を ${aggregatedSpots.length}件 取得しました！ピンをタップして「❤️」で登録できます。'
                      : '📍 【${plan.areaName}】の【$genreLabel】を ${aggregatedSpots.length}件 取得しました！'))),
      spots: aggregatedSpots,
      isLiveAi: true,
    );
  }

  /// Gemini AI に実際の検索結果リストを渡し、固定事例バイアスのない要約コメントを生成する
  static Future<AiSearchResult?> _enhanceSpotsWithGeminiAi({
    required String apiKey,
    required String query,
    required String areaLabel,
    required String dateRangeLabel,
    required List<OutingSpot> spots,
  }) async {
    try {
      final spotSummaries = spots
          .take(6)
          .map((s) => '・${s.title}（${s.category.label}、${s.address}）')
          .join('\n');
      final prompt = '''
あなたは小学生の子どもがいる夫婦向けの週末お出かけAIナビゲーターです。
対象エリア「$areaLabel」（対象期間: $dateRangeLabel）で以下のスポット・イベントが見つかりました：
$spotSummaries

検索ジャンル・要望: 「$query」
上記リストに実際に含まれているスポット・イベントだけをもとに、小学生の子どもとのお出かけや立ち寄りドライブにおすすめの理由を70〜100文字程度で魅力的に要約してください。
※上記リストに無いイベント名（過去の事例など）は絶対に出さないでください。要約文のみを出力してください。
''';

      // Gemini 3.5/3.6/3.8 では廃止された temperature パラメータを含めず公式仕様に準拠して呼び出す
      final targetModels = [
        'gemini-3.5-flash-lite',
        'gemini-3.8-flash',
        'gemini-2.5-flash',
      ];
      for (final model in targetModels) {
        try {
          final uri = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
          );
          final response = await http.post(
            uri,
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'contents': [
                {
                  'parts': [
                    {'text': prompt}
                  ]
                }
              ],
              'generationConfig': {
                'maxOutputTokens': 200,
              },
            }),
          ).timeout(const Duration(seconds: 4));

          if (response.statusCode == 200) {
            final jsonResponse = jsonDecode(utf8.decode(response.bodyBytes));
            if (jsonResponse is Map<String, dynamic>) {
              final candidates = jsonResponse['candidates'] as List<dynamic>?;
              if (candidates != null && candidates.isNotEmpty) {
                final content = (candidates.first as Map<String, dynamic>)['content']
                    as Map<String, dynamic>?;
                final parts = content?['parts'] as List<dynamic>?;
                if (parts != null && parts.isNotEmpty) {
                  final text = (parts.first as Map<String, dynamic>)['text'] as String?;
                  if (text != null && text.trim().isNotEmpty) {
                    return AiSearchResult(
                      aiSummaryComment:
                          '🤖 【おでかけナビ（$areaLabel / ${spots.length}件ヒット）】\n${text.trim()}',
                      spots: spots,
                      isLiveAi: true,
                    );
                  }
                }
              }
            }
          }
        } catch (_) {}
      }
    } catch (_) {}
    return null;
  }

  /// 夫婦のお気に入り履歴をもとに、Gemini 3.5 Flash-Lite が好みを分析＆おすすめ提案を生成
  static Future<CouplePreferenceAiInsight> generatePersonalizedInsight({
    required List<OutingSpot> favorites,
    required TohokuRegion currentRegion,
    required List<OutingSpot> currentSpots,
    required DateTimeRange dateRange,
  }) async {
    // favorites が空の場合はガイド文を返す
    if (favorites.isEmpty) {
      return CouplePreferenceAiInsight(
        preferenceSummary: 'お気に入り未登録',
        recommendationText:
            '気になるスポットの「❤️」を押すと、AIがおふたりの好み（自然・公園・食事等）を自動分析し、${currentRegion.label}のおすすめ巡り方を提案します！',
        favoriteKeywords: const ['ハートを付けて好みを学習'],
        analyzedAt: DateTime.now(),
      );
    }

    final apiKey = _effectiveGeminiApiKey;
    if (apiKey.isEmpty || apiKey == 'YOUR_GEMINI_API_KEY') {
      return _generateLocalPreferenceInsight(favorites, currentRegion);
    }

    final dateLabel = formatDateRange(dateRange);
    final favListText = favorites
        .take(10)
        .map((s) {
          final note = s.coupleNote.isNotEmpty ? '（メモ: ${s.coupleNote}）' : '';
          final pick = s.pickedBy?.label ?? '2人とも';
          return '・${s.title} [${s.category.label}] 担当: $pick $note';
        })
        .join('\n');

    final candidateListText = currentSpots
        .where((s) => !favorites.any((f) => f.id == s.id))
        .take(6)
        .map((s) => '・${s.title} [${s.category.label}]（${s.address}）')
        .join('\n');

    final prompt = '''
あなたは小学生連れファミリー向けのお出かけコンシェルジュAIです。
あるご夫婦が「行きたい！」とハートを付けたスポット履歴はこちらです：
$favListText

現在、ご夫婦は【${currentRegion.label}】の週末（$dateLabel）のお出かけを調べています。
現地で訪問可能なスポット候補例:
$candidateListText

【依頼】
ご夫婦のお気に入り履歴から好みや傾向を分析し、${currentRegion.label}での週末の過ごし方やイチオシ候補を提案してください。
必ず以下のJSONフォーマットのみを出力してください（Markdownの```json等のコードブロックは不要）：
{
  "summary": "ご夫婦の好み傾向（20〜30文字程度。例：名物グルメと自然の温泉が大好きなご夫婦）",
  "keywords": ["温泉好き", "ご当地グルメ", "のんびり散策"],
  "recommendation": "このご夫婦の好みに合わせた、${currentRegion.label}でのおすすめスポットや週末ドライブの巡り方アドバイス（100〜140文字程度。親しみやすい丁寧な日本語）"
}
''';

    final targetModels = [
      'gemini-3.5-flash-lite',
      'gemini-3.8-flash',
      'gemini-2.5-flash',
    ];

    for (final model in targetModels) {
      try {
        final uri = Uri.parse(
          'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
        );
        final response = await http.post(
          uri,
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'contents': [
              {
                'parts': [
                  {'text': prompt}
                ]
              }
            ],
            'generationConfig': {
              'responseMimeType': 'application/json',
              'maxOutputTokens': 300,
            },
          }),
        ).timeout(const Duration(seconds: 5));

        if (response.statusCode == 200) {
          final jsonResponse = jsonDecode(utf8.decode(response.bodyBytes));
          final candidates = jsonResponse['candidates'] as List<dynamic>?;
          if (candidates != null && candidates.isNotEmpty) {
            final content = (candidates.first as Map<String, dynamic>)['content']
                as Map<String, dynamic>?;
            final parts = content?['parts'] as List<dynamic>?;
            if (parts != null && parts.isNotEmpty) {
              final rawText =
                  (parts.first as Map<String, dynamic>)['text'] as String?;
              if (rawText != null) {
                try {
                  final cleaned = rawText
                      .replaceAll('```json', '')
                      .replaceAll('```', '')
                      .trim();
                  final parsed = jsonDecode(cleaned) as Map<String, dynamic>;
                  final summary =
                      parsed['summary'] as String? ?? '夫婦のお気に入り分析';
                  final rawKw = parsed['keywords'] as List<dynamic>? ?? [];
                  final keywords = rawKw.map((k) => k.toString()).toList();
                  final rec = parsed['recommendation'] as String? ?? '';
                  if (rec.isNotEmpty) {
                    return CouplePreferenceAiInsight(
                      preferenceSummary: summary,
                      recommendationText: rec,
                      favoriteKeywords:
                          keywords.isEmpty ? ['夫婦のイチオシ'] : keywords,
                      analyzedAt: DateTime.now(),
                    );
                  }
                } catch (_) {}
              }
            }
          }
        }
      } catch (_) {}
    }

    // 万が一AI通信が失敗した場合のオフライン推論フォールバック
    return _generateLocalPreferenceInsight(favorites, currentRegion);
  }

  /// オフライン・安全フォールバック用の夫婦傾向分析
  static CouplePreferenceAiInsight _generateLocalPreferenceInsight(
    List<OutingSpot> favorites,
    TohokuRegion currentRegion,
  ) {
    final catCounts = <SpotCategory, int>{};
    for (final spot in favorites) {
      catCounts[spot.category] = (catCounts[spot.category] ?? 0) + 1;
    }
    final topCat = catCounts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final mainCatLabel =
        topCat.isNotEmpty ? topCat.first.key.label : 'お出かけ';

    final keywords = <String>[];
    if (favorites.any((s) => s.category == SpotCategory.onsen)) {
      keywords.add('♨️ 温泉好き');
    }
    if (favorites.any((s) =>
        s.category == SpotCategory.dining ||
        s.category == SpotCategory.gourmet)) {
      keywords.add('🍽️ グルメ好き');
    }
    if (favorites.any((s) =>
        s.category == SpotCategory.park ||
        s.category == SpotCategory.smallPark)) {
      keywords.add('🌳 公園・自然派');
    }
    if (favorites.any((s) => s.category == SpotCategory.sightseeing)) {
      keywords.add('⛩️ 歴史・散策');
    }
    if (keywords.isEmpty) keywords.add('🚗 ドライブ好き');

    final favTitles = favorites.take(2).map((s) => s.title).join('や');
    return CouplePreferenceAiInsight(
      preferenceSummary: '$mainCatLabelを中心としたお出かけ好き',
      recommendationText:
          '「$favTitles」をお気に入りに選ばれたおふたりには、${currentRegion.label}でも立ち寄りドライブやご当地グルメ・スポットを巡るコースがぴったりです！',
      favoriteKeywords: keywords,
      analyzedAt: DateTime.now(),
    );
  }

  /// フォールバック検索（オフライン・テスト環境用）
  static AiSearchResult _fallbackCategorySearch({
    required String query,
    required String areaLabel,
    SpotCategory? targetCategory,
    Set<SpotCategory>? targetCategories,
    double? userLat,
    double? userLng,
  }) {
    final startLat = userLat ?? 38.3866;
    final startLng = userLng ?? 140.8712;

    final effectiveCategories = <SpotCategory>{...?targetCategories};
    if (targetCategory != null) {
      effectiveCategories.add(targetCategory);
    }

    var spots = getInitialSpots().map((s) {
      final distKm = LocationService.calculateDistanceKm(
        startLat: startLat,
        startLng: startLng,
        endLat: s.latitude,
        endLng: s.longitude,
      );
      final driveMin = LocationService.estimateDriveMinutes(distKm);
      return s.copyWith(distanceKm: distKm, driveMinutes: driveMin);
    }).toList();

    if (effectiveCategories.isNotEmpty) {
      spots = spots
          .where((s) => effectiveCategories.contains(s.category))
          .toList();
    }

    spots.sort((a, b) => a.distanceKm.compareTo(b.distanceKm));

    final label = effectiveCategories.isNotEmpty
        ? effectiveCategories.map((c) => c.label).join('・')
        : 'おすすめスポット';
    return AiSearchResult(
      aiSummaryComment: '📍 【$areaLabel】の【$label】を表示しています。',
      spots: spots,
      isLiveAi: true,
    );
  }

  static const List<String> _commercialIndoorKeywords = [
    'モール',
    'イオン',
    'アウトレット',
    'ショッピング',
    '百貨店',
    'デパート',
    'アリオ',
    'ララガーデン',
    'パルコ',
    'エスパル',
    'セルバ',
    'タピオ',
    'ロフト',
    'プラザ',
    '商業施設',
    '映画',
    'シネマ',
    'ボウリング',
    'ラウンドワン',
    'アミューズメント',
    'キッズパーク',
    '遊び場',
  ];

  static bool _isCommercialIndoorFacility(String text) {
    return _commercialIndoorKeywords.any(text.contains);
  }

  /// タイトル・説明文・Google Places types からカテゴリを推定
  static SpotCategory _guessSpotCategory(
    String title,
    String desc, {
    List<String> placeTypes = const [],
  }) {
    final t = '$title $desc';

    // 1. Google Places API の公式 types による高精度判定
    if (placeTypes.isNotEmpty) {
      const onsenTypes = {'spa', 'hot_spring', 'public_bath', 'sauna'};
      const sightseeingTypes = {
        'shrine',
        'buddhist_temple',
        'hindu_temple',
        'place_of_worship',
      };
      const indoorTypes = {
        'shopping_mall',
        'department_store',
        'museum',
        'aquarium',
        'art_gallery',
        'movie_theater',
        'bowling_alley',
        'amusement_center',
      };
      const diningTypes = {
        'restaurant',
        'cafe',
        'bakery',
        'meal_takeaway',
        'meal_delivery',
        'bar',
        'pub',
        'coffee_shop',
        'tea_house',
        'ice_cream_shop',
        'dessert_shop',
        'confectionery',
        'food_court',
        'diner',
        'bistro',
        'izakaya',
        'sandwich_shop',
        'donut_shop',
        'bagel_shop',
        'steak_house',
        'noodle_shop',
      };
      const parkTypes = {
        'park',
        'playground',
        'amusement_park',
        'zoo',
        'campground',
        'national_park',
        'state_park',
      };

      if (placeTypes.any(onsenTypes.contains)) {
        return SpotCategory.onsen;
      }
      if (placeTypes.any(sightseeingTypes.contains)) {
        return SpotCategory.sightseeing;
      }
      final titleLower = title.toLowerCase();
      if (placeTypes.contains('observation_deck') ||
          title.contains('展望') ||
          title.contains('タワー') ||
          titleLower.contains('observation') ||
          titleLower.contains('observatory')) {
        return SpotCategory.tourism;
      }
      if (placeTypes.any(indoorTypes.contains)) {
        return SpotCategory.indoor;
      }
      if (placeTypes.any(
          (pt) => diningTypes.contains(pt) || pt.endsWith('_restaurant'))) {
        return SpotCategory.dining;
      }
      if (placeTypes.any(parkTypes.contains)) {
        return SpotCategory.park;
      }
    }

    // 2. タイトル・説明文の日本語キーワードによる判定
    if (t.contains('温泉') ||
        t.contains('銭湯') ||
        t.contains('サウナ') ||
        t.contains('露天風呂') ||
        t.contains('湯') ||
        t.contains('スパ') ||
        t.contains('竜泉寺')) {
      return SpotCategory.onsen;
    }
    if (t.contains('神社') ||
        t.contains('寺') ||
        t.contains('八幡宮') ||
        t.contains('東照宮') ||
        t.contains('定義') ||
        t.contains('院') ||
        t.contains('観音') ||
        t.contains('不動')) {
      return SpotCategory.sightseeing;
    }
    if (t.contains('科学館') ||
        t.contains('博物館') ||
        t.contains('水族館') ||
        t.contains('天文台') ||
        t.contains('美術館') ||
        t.contains('屋内') ||
        t.contains('児童館') ||
        _isCommercialIndoorFacility(t)) {
      return SpotCategory.indoor;
    }
    const diningKeywords = [
      '食堂', '定食', 'ランチ', 'レストラン', 'ラーメン', 'そば', '蕎麦',
      'うどん', 'カフェ', '食事処', 'ごはん', '御食事', 'グルメ', '朝市', '市場',
      '寿司', '鮨', '海鮮', '焼肉', '牛たん', '牛タン', 'ステーキ', 'ハンバーグ',
      'カレー', 'とんかつ', '餃子', '中華', 'イタリアン', 'ピザ', 'パスタ',
      'フレンチ', '和食', '洋食', '居酒屋', 'ベーカリー', 'パン', 'スイーツ',
      'ケーキ', 'ジェラート', 'アイス', '甘味', '茶屋', '菓', 'フードコート',
      'ビュッフェ', 'バイキング', '食べ放題',
      'キッチン', 'ビストロ', 'ダイナー', 'グリル', 'バル', '珈琲', 'コーヒー',
      '喫茶', 'ロースタリー', '麺', 'つけ麺', '焼き鳥', '焼鳥', '天ぷら',
      'うなぎ', '鰻', '丼', 'お好み焼き', 'もんじゃ', 'たこ焼き', 'しゃぶしゃぶ',
      'すき焼き', 'もつ鍋', 'ホルモン', 'パティスリー', 'ドーナツ', 'クレープ',
      '和菓子', '洋菓子', '弁当', '惣菜', 'おにぎり', '回転寿司', 'ファミレス',
      '韓国料理', 'タイ料理', 'インド料理', '中華料理', '料理店', '酒場', '酒処',
      '割烹', '料亭', '小料理', '鉄板焼', '串カツ', '串揚げ', 'おでん',
      '牡蠣', 'かき小屋', '炉端',
    ];
    if (diningKeywords.any(t.contains)) {
      return SpotCategory.dining;
    }
    if (t.contains('マルシェ') ||
        t.contains('道の駅') ||
        t.contains('直売所')) {
      return SpotCategory.tourism;
    }
    if (t.contains('展望') ||
        t.contains('城') ||
        t.contains('渓谷') ||
        t.contains('滝') ||
        t.contains('名所') ||
        t.contains('観光') ||
        t.contains('お釜') ||
        t.contains('松島') ||
        t.contains('鍾乳洞')) {
      return SpotCategory.tourism;
    }
    if (t.contains('特別展') ||
        t.contains('スタンプラリー') ||
        t.contains('ライトアップ') ||
        t.contains('イベント')) {
      return SpotCategory.tourism;
    }
    const parkKeywords = [
      '公園', 'アスレチック', '広場', '森', '緑地', '牧場',
      'キャンプ', 'グリーン', 'ガーデン', 'ランド', 'パーク', 'ハイランド',
    ];
    if (parkKeywords.any(t.contains)) {
      return SpotCategory.park;
    }
    return SpotCategory.tourism;
  }


  static String _normalizeTitle(String s) {
    return s
        .replaceAll(RegExp(r'【.*?】'), '')
        .replaceAll(RegExp(r'[\s　「」『』♪！!・ー―-｜|〜~（）()\[\]]'), '')
        .toLowerCase();
  }

  // ===========================================================================
  // 3. 同一施設・同一イベントのシンプルな名寄せ（別施設を誤って統合しない安全設計）
  // ===========================================================================
  static List<OutingSpot> _deduplicateAndAggregateSpots(List<OutingSpot> spots) {
    final result = <OutingSpot>[];
    for (final spot in spots) {
      final dupIdx = _findDuplicateSpotIndex(result, spot);
      if (dupIdx != -1) {
        result[dupIdx] = _mergeDuplicateSpots(result[dupIdx], spot);
      } else {
        result.add(spot);
      }
    }
    return result;
  }

  static int _findDuplicateSpotIndex(List<OutingSpot> existingList, OutingSpot candidate) {
    final candCore = _extractCoreSpotName(candidate.title);
    final candNorm = _normalizeTitle(candidate.title);

    for (var i = 0; i < existingList.length; i++) {
      final ex = existingList[i];
      final exCore = _extractCoreSpotName(ex.title);
      final exNorm = _normalizeTitle(ex.title);

      // 1. 正規化タイトルまたはコア名称が完全一致する場合のみ重複とみなす
      if (candNorm.isNotEmpty && (candCore == exCore || candNorm == exNorm)) {
        return i;
      }

      // 2. 座標がごく至近（半径180m以内）で、かつ先頭5文字以上が一致する場合（同じ公園の「東門」と「西門」など）
      final distBetweenKm = LocationService.calculateDistanceKm(
        startLat: ex.latitude,
        startLng: ex.longitude,
        endLat: candidate.latitude,
        endLng: candidate.longitude,
      );
      if (distBetweenKm < 0.18 &&
          candCore.length >= 5 &&
          exCore.length >= 5 &&
          candCore.substring(0, 5) == exCore.substring(0, 5)) {
        return i;
      }
    }
    return -1;
  }

  static String _extractCoreSpotName(String rawTitle) {
    var s = rawTitle;
    s = s.replaceAll(RegExp(r'【.*?】'), '');
    s = s.replaceAll(RegExp(r'｜.*$'), '');
    s = s.replaceAll(RegExp(r'\|.*$'), '');
    s = s.replaceAll(RegExp(r'\d{4}年?\d{1,2}月\d{1,2}日.*$'), '');
    s = s.replaceAll(RegExp(r'\d{1,2}月\d{1,2}日.*$'), '');
    s = s.replaceAll(
      RegExp(r'(\s+|　+)(東門|西門|北門|南門|正門|第一駐車場|第二駐車場).*$'),
      '',
    );
    return _normalizeTitle(s);
  }

  static OutingSpot _mergeDuplicateSpots(OutingSpot primary, OutingSpot secondary) {
    final primaryIsNewsHeadline = primary.title.contains('｜') || primary.title.length > 38;
    final secondaryIsNewsHeadline = secondary.title.contains('｜') || secondary.title.length > 38;
    final bestTitle = (primaryIsNewsHeadline && !secondaryIsNewsHeadline)
        ? secondary.title
        : primary.title;

    final mergedPoints = <String>[...primary.recommendPoints];
    for (final p in secondary.recommendPoints) {
      if (mergedPoints.length >= 4) break;
      final isDupPoint = mergedPoints.any(
        (ep) =>
            _normalizeTitle(ep).contains(_normalizeTitle(p)) ||
            _normalizeTitle(p).contains(_normalizeTitle(ep)),
      );
      if (!isDupPoint) {
        mergedPoints.add(p);
      }
    }

    final mergedTags = <SpotTag>{...primary.tags, ...secondary.tags}.toList();

    String mergedSource = primary.sourceInfo;
    final secSourceShort = secondary.sourceInfo.split(' ').first;
    if (!mergedSource.contains(secSourceShort)) {
      mergedSource = '$mergedSource / $secSourceShort';
    }

    final bestUrl = primary.url.isNotEmpty ? primary.url : secondary.url;

    return primary.copyWith(
      title: bestTitle,
      tags: mergedTags,
      recommendPoints: mergedPoints,
      sourceInfo: mergedSource,
      url: bestUrl,
      isFavorite: primary.isFavorite || secondary.isFavorite,
    );
  }

  /// 選んだスポットを軸に、「食事 ⇄ 観光地・公園・屋内スポット」の連動で1日ドライブコースしおりを自動生成
  static TripPlan buildDayDrivePlanFromSpot({
    required OutingSpot mainSpot,
    required List<OutingSpot> regionalSpots,
    bool isEnglish = false,
  }) {
    final isDiningMain = mainSpot.category == SpotCategory.dining ||
        mainSpot.category == SpotCategory.gourmet;

    final candidatesWithDist = <MapEntry<OutingSpot, double>>[];
    for (final candidate in regionalSpots) {
      if (candidate.id == mainSpot.id) continue;
      final dist = LocationService.calculateDistanceKm(
        startLat: mainSpot.latitude,
        startLng: mainSpot.longitude,
        endLat: candidate.latitude,
        endLng: candidate.longitude,
      );
      candidatesWithDist.add(MapEntry(candidate, dist));
    }
    candidatesWithDist.sort((a, b) => a.value.compareTo(b.value));

    MapEntry<OutingSpot, double>? nearestLunchEntry;
    final activityEntries = <MapEntry<OutingSpot, double>>[];
    for (final entry in candidatesWithDist) {
      final cat = entry.key.category;
      if (cat == SpotCategory.dining || cat == SpotCategory.gourmet) {
        nearestLunchEntry ??= entry;
      } else if (cat == SpotCategory.tourism ||
          cat == SpotCategory.park ||
          cat == SpotCategory.indoor ||
          cat == SpotCategory.smallPark) {
        if (activityEntries.length < 2) {
          activityEntries.add(entry);
        }
      }
    }

    final nearestLunch = nearestLunchEntry?.key;
    final minLunchDist = nearestLunchEntry?.value ?? 0.0;
    final firstActivityEntry =
        activityEntries.isNotEmpty ? activityEntries[0] : null;
    final secondActivityEntry =
        activityEntries.length > 1 ? activityEntries[1] : null;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final List<TripScheduleItem> items;
    if (isEnglish) {
      items = isDiningMain
          ? <TripScheduleItem>[
              TripScheduleItem(
                id: 'drive_${nowMs}_1',
                dayNumber: 1,
                timeText: '09:30',
                title: firstActivityEntry != null
                    ? 'Depart for ${firstActivityEntry.key.title} (${firstActivityEntry.key.transitOrWalkLabel})'
                    : 'Depart for ${mainSpot.title} area (${mainSpot.transitOrWalkLabel})',
                type: TripItemType.train,
                location: firstActivityEntry?.key.address ?? mainSpot.address,
                memo: 'Morning sightseeing before lunch',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_2',
                dayNumber: 1,
                timeText: '10:30',
                title: firstActivityEntry != null
                    ? 'Explore ${firstActivityEntry.key.title}'
                    : 'Stroll around ${mainSpot.title}',
                type: TripItemType.sightseeing,
                location:
                    firstActivityEntry?.key.address ?? mainSpot.address,
                memo: firstActivityEntry != null
                    ? '${firstActivityEntry.key.subtitle} (~${firstActivityEntry.value.toStringAsFixed(1)} km away)'
                    : 'Explore nearby sights before lunch!',
                url: firstActivityEntry?.key.url ?? '',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_3',
                dayNumber: 1,
                timeText: '12:30',
                title: 'Lunch: ${mainSpot.title}',
                type: TripItemType.food,
                location: mainSpot.address,
                memo: mainSpot.recommendPoints.isNotEmpty
                    ? mainSpot.recommendPoints.first
                    : mainSpot.subtitle,
                url: mainSpot.url,
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_4',
                dayNumber: 1,
                timeText: '14:30',
                title: secondActivityEntry != null
                    ? 'Afternoon stop: ${secondActivityEntry.key.title}'
                    : 'Explore nearby sights & shops',
                type: TripItemType.sightseeing,
                location:
                    secondActivityEntry?.key.address ?? mainSpot.address,
                memo: secondActivityEntry != null
                    ? '${secondActivityEntry.key.subtitle} (~${secondActivityEntry.value.toStringAsFixed(1)} km away)'
                    : 'Relax and explore nearby attractions.',
                url: secondActivityEntry?.key.url ?? '',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_5',
                dayNumber: 1,
                timeText: '16:30',
                title: 'Souvenirs & Return to Hotel',
                type: TripItemType.train,
                location: 'Return transit',
                memo: 'Grab souvenirs on the way back!',
              ),
            ]
          : <TripScheduleItem>[
              TripScheduleItem(
                id: 'drive_${nowMs}_1',
                dayNumber: 1,
                timeText: '09:30',
                title: 'Depart for ${mainSpot.title} (${mainSpot.transitOrWalkLabel})',
                type: TripItemType.train,
                location: mainSpot.address,
                memo: 'Head out via transit or walk',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_2',
                dayNumber: 1,
                timeText: '10:30',
                title: 'Explore ${mainSpot.title}',
                type: TripItemType.sightseeing,
                location: mainSpot.address,
                memo: mainSpot.recommendPoints.isNotEmpty
                    ? mainSpot.recommendPoints.first
                    : mainSpot.subtitle,
                url: mainSpot.url,
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_3',
                dayNumber: 1,
                timeText: '12:30',
                title: nearestLunch != null
                    ? 'Lunch: ${nearestLunch.title}'
                    : 'Local Lunch near ${mainSpot.title}',
                type: TripItemType.food,
                location: nearestLunch?.address ?? mainSpot.address,
                memo: nearestLunch != null
                    ? '${nearestLunch.subtitle} (~${minLunchDist.toStringAsFixed(1)} km from main spot)'
                    : 'Enjoy local food nearby!',
                url: nearestLunch?.url ?? '',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_4',
                dayNumber: 1,
                timeText: '14:30',
                title: firstActivityEntry != null
                    ? 'Afternoon stop: ${firstActivityEntry.key.title}'
                    : 'Explore nearby parks & sights',
                type: TripItemType.sightseeing,
                location:
                    firstActivityEntry?.key.address ?? mainSpot.address,
                memo: firstActivityEntry != null
                    ? '${firstActivityEntry.key.subtitle} (~${firstActivityEntry.value.toStringAsFixed(1)} km away)'
                    : 'Check out nearby sightseeing spots or cafes.',
                url: firstActivityEntry?.key.url ?? '',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_5',
                dayNumber: 1,
                timeText: '16:30',
                title: 'Souvenirs & Return to Hotel',
                type: TripItemType.train,
                location: 'Return transit',
                memo: 'Have a great evening!',
              ),
            ];
    } else {
      items = isDiningMain
          ? <TripScheduleItem>[
              TripScheduleItem(
                id: 'drive_${nowMs}_1',
                dayNumber: 1,
                timeText: '09:30',
                title: firstActivityEntry != null
                    ? '自宅を出発 ➔ ${firstActivityEntry.key.title}へ（${firstActivityEntry.key.driveTimeLabel}）'
                    : '自宅を出発 ➔ ${mainSpot.title}周辺へ（${mainSpot.driveTimeLabel}）',
                type: TripItemType.car,
                location: firstActivityEntry?.key.address ?? mainSpot.address,
                memo:
                    '駐車場: ${firstActivityEntry?.key.parkingInfo ?? mainSpot.parkingInfo}',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_2',
                dayNumber: 1,
                timeText: '10:30',
                title: firstActivityEntry != null
                    ? '午前の遊び・観光：${firstActivityEntry.key.title}'
                    : '${mainSpot.address}周辺の観光地・公園で散策',
                type: TripItemType.sightseeing,
                location:
                    firstActivityEntry?.key.address ?? '${mainSpot.address}周辺',
                memo: firstActivityEntry != null
                    ? '${firstActivityEntry.key.subtitle}（ランチ候補から約${firstActivityEntry.value.toStringAsFixed(1)}km）'
                    : 'ランチ前に周辺の観光地や公園・屋内スポットを楽しもう🚗',
                url: firstActivityEntry?.key.url ?? '',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_3',
                dayNumber: 1,
                timeText: '12:30',
                title: 'ランチ：${mainSpot.title}',
                type: TripItemType.food,
                location: mainSpot.address,
                memo: mainSpot.recommendPoints.isNotEmpty
                    ? mainSpot.recommendPoints.first
                    : mainSpot.subtitle,
                url: mainSpot.url,
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_4',
                dayNumber: 1,
                timeText: '14:30',
                title: secondActivityEntry != null
                    ? '午後の立ち寄り：${secondActivityEntry.key.title}'
                    : '${mainSpot.address}周辺の公園・屋内スポットへ立ち寄り',
                type: TripItemType.sightseeing,
                location:
                    secondActivityEntry?.key.address ?? '${mainSpot.address}周辺',
                memo: secondActivityEntry != null
                    ? '${secondActivityEntry.key.subtitle}（食後の立ち寄りに約${secondActivityEntry.value.toStringAsFixed(1)}km）'
                    : '食後は近くの公園や屋内スポット・観光名所でリフレッシュ🌳',
                url: secondActivityEntry?.key.url ?? '',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_5',
                dayNumber: 1,
                timeText: '16:30',
                title: 'お土産を買って帰路へ ➔ 自宅着',
                type: TripItemType.car,
                location: '帰路ドライブ',
                memo: '安全運転で帰宅🏠',
              ),
            ]
          : <TripScheduleItem>[
              TripScheduleItem(
                id: 'drive_${nowMs}_1',
                dayNumber: 1,
                timeText: '09:30',
                title: '自宅を出発 ➔ ${mainSpot.title}へ（${mainSpot.driveTimeLabel}）',
                type: TripItemType.car,
                location: mainSpot.address,
                memo: '駐車場: ${mainSpot.parkingInfo}',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_2',
                dayNumber: 1,
                timeText: '10:30',
                title: '${mainSpot.title} を家族で満喫！',
                type: TripItemType.sightseeing,
                location: mainSpot.address,
                memo: mainSpot.recommendPoints.isNotEmpty
                    ? mainSpot.recommendPoints.first
                    : mainSpot.subtitle,
                url: mainSpot.url,
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_3',
                dayNumber: 1,
                timeText: '12:30',
                title: nearestLunch != null
                    ? 'ランチ：${nearestLunch.title}'
                    : '${mainSpot.address}周辺のご当地グルメ・食事処でランチ',
                type: TripItemType.food,
                location: nearestLunch?.address ?? '${mainSpot.address}周辺',
                memo: nearestLunch != null
                    ? '${nearestLunch.subtitle}（メイン会場から約${minLunchDist.toStringAsFixed(1)}km）'
                    : '名物グルメや道の駅で楽しいお昼ごはん🍽️',
                url: nearestLunch?.url ?? '',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_4',
                dayNumber: 1,
                timeText: '14:30',
                title: firstActivityEntry != null
                    ? '午後の立ち寄り：${firstActivityEntry.key.title}'
                    : '${mainSpot.address}周辺の公園・観光スポットへ立ち寄り',
                type: TripItemType.sightseeing,
                location:
                    firstActivityEntry?.key.address ?? '${mainSpot.address}周辺',
                memo: firstActivityEntry != null
                    ? '${firstActivityEntry.key.subtitle}（会場から約${firstActivityEntry.value.toStringAsFixed(1)}km）'
                    : 'ランチ後は周辺の公園・屋内スポットや観光名所へ立ち寄り🚗',
                url: firstActivityEntry?.key.url ?? '',
              ),
              TripScheduleItem(
                id: 'drive_${nowMs}_5',
                dayNumber: 1,
                timeText: '16:30',
                title: 'お土産を買って帰路へ ➔ 自宅着',
                type: TripItemType.car,
                location: '帰路ドライブ',
                memo: '安全運転で帰宅🏠',
              ),
            ];
    }

    return TripPlan(
      id: 'trip_drive_$nowMs',
      title: isEnglish
          ? '📍 ${mainSpot.title} 1-Day Plan'
          : '🚗 ${mainSpot.title} 1日満喫コース',
      subtitle: isEnglish
          ? 'Sample 1-day itinerary with nearby food & sightseeing'
          : '移動時間・周辺ランチ・立ち寄りスポットつきの1日モデルスケジュール',
      totalDays: 1,
      items: items,
      updatedAtMs: nowMs,
    );
  }

  /// Gemini AI を使って、大阪・名古屋旅行など自由な行き先・日数の旅のしおりを自動生成（案A）
  static Future<TripPlan> generateCustomTripPlanWithAi({
    required String destinationAndTheme,
    required int totalDays,
    bool isEnglish = false,
  }) async {
    final cleanTheme = destinationAndTheme.trim().isEmpty
        ? (isEnglish ? 'Tokyo & Kyoto Trip' : '大阪・名古屋 家族旅行')
        : destinationAndTheme.trim();
    final days = totalDays.clamp(1, 5);
    final apiKey = _effectiveGeminiApiKey;

    if (apiKey.isNotEmpty && apiKey != 'YOUR_GEMINI_API_KEY') {
      final prompt = isEnglish
          ? '''
You are a Japan travel planner AI for international visitors.
Create a realistic, enjoyable day-by-day itinerary in English based on the following request:

- Destination & Theme: $cleanTheme
- Duration: $days days (Day 1 to Day $days)

Output ONLY valid JSON (no markdown code blocks):
{
  "title": "Trip title with emoji (e.g. 🗼 Tokyo & Kyoto 3-Day Plan)",
  "subtitle": "Short catchy summary",
  "items": [
    {
      "dayNumber": 1,
      "timeText": "09:30",
      "title": "Activity title",
      "type": "shinkansen or flight, train, car, sightseeing, food, hotel, shopping",
      "location": "Place or station name",
      "memo": "Helpful tip for travelers"
    }
  ]
}
'''
          : '''
あなたは小学生の子どもがいるご夫婦・家族向けの旅行プランナーAIです。
以下の条件で、家族みんなが楽しめて無理のない「旅のしおり（タイムスケジュール）」を作成してください。

・行き先・やりたいこと: $cleanTheme
・日数: $days日間（Day 1 〜 Day $days）
・対象: ご夫婦＋小学生のお子さん

必ず以下のJSONフォーマットのみを出力してください（コードブロック不要）：
{
  "title": "しおりのタイトル（絵文字付き、例：🏯 大阪・名古屋 家族旅行しおり）",
  "subtitle": "プランの魅力ひとこと（例：USJもジブリパークも名古屋めしも満喫！）",
  "items": [
    {
      "dayNumber": 1,
      "timeText": "09:30",
      "title": "予定のタイトル",
      "type": "shinkansen または flight, train, car, sightseeing, food, hotel, shopping",
      "location": "場所や駅・施設名",
      "memo": "小学生や夫婦向けのワンポイントメモ"
    }
  ]
}
''';

      final targetModels = [
        'gemini-3.5-flash-lite',
        'gemini-3.8-flash',
        'gemini-2.5-flash',
      ];

      for (final model in targetModels) {
        try {
          final uri = Uri.parse(
            'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent?key=$apiKey',
          );
          final response = await http
              .post(
                uri,
                headers: {'Content-Type': 'application/json'},
                body: jsonEncode({
                  'contents': [
                    {
                      'parts': [
                        {'text': prompt}
                      ]
                    }
                  ],
                  'generationConfig': {
                    'responseMimeType': 'application/json',
                    'maxOutputTokens': 1400,
                  },
                }),
              )
              .timeout(const Duration(seconds: 10));

          if (response.statusCode == 200) {
            final jsonResponse = jsonDecode(utf8.decode(response.bodyBytes));
            final candidates = jsonResponse['candidates'] as List<dynamic>?;
            if (candidates != null && candidates.isNotEmpty) {
              final content =
                  (candidates.first as Map<String, dynamic>)['content']
                      as Map<String, dynamic>?;
              final parts = content?['parts'] as List<dynamic>?;
              if (parts != null && parts.isNotEmpty) {
                final rawText =
                    (parts.first as Map<String, dynamic>)['text'] as String?;
                if (rawText != null) {
                  final cleaned = rawText
                      .replaceAll('```json', '')
                      .replaceAll('```', '')
                      .trim();
                  final parsed = jsonDecode(cleaned) as Map<String, dynamic>;
                  final title =
                      parsed['title'] as String? ?? '✈️ $cleanTheme しおり';
                  final subtitle =
                      parsed['subtitle'] as String? ?? 'AI作成の家族旅行スケジュール';
                  final rawItems = parsed['items'] as List<dynamic>? ?? [];
                  final nowMs = DateTime.now().millisecondsSinceEpoch;
                  final items = <TripScheduleItem>[];
                  for (var i = 0; i < rawItems.length; i++) {
                    final m = rawItems[i] as Map<String, dynamic>;
                    items.add(
                      TripScheduleItem(
                        id: 'ai_${nowMs}_$i',
                        dayNumber:
                            ((m['dayNumber'] as num?)?.toInt() ?? 1).clamp(1, days),
                        timeText: m['timeText'] as String? ?? '10:00',
                        title: m['title'] as String? ?? 'お出かけ予定',
                        type: TripItemType.fromName(m['type'] as String?),
                        location: m['location'] as String? ?? '',
                        memo: m['memo'] as String? ?? '',
                      ),
                    );
                  }
                  if (items.isNotEmpty) {
                    return TripPlan(
                      id: 'trip_ai_$nowMs',
                      title: title,
                      subtitle: subtitle,
                      totalDays: days,
                      items: items,
                      updatedAtMs: nowMs,
                    );
                  }
                }
              }
            }
          }
        } catch (_) {}
      }
    }

    if (!isEnglish && (cleanTheme.contains('大阪') || cleanTheme.contains('名古屋'))) {
      final starter = TripPlan.createOsakaNagoyaStarter();
      return starter.copyWith(
        id: 'trip_${DateTime.now().millisecondsSinceEpoch}',
        title: '🏯 $cleanTheme',
        totalDays: days,
      );
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final fallbackItems = <TripScheduleItem>[];
    for (int d = 1; d <= days; d++) {
      if (isEnglish) {
        fallbackItems.addAll([
          TripScheduleItem(
            id: 'fb_${nowMs}_${d}_1',
            dayNumber: d,
            timeText: '09:30',
            title: d == 1 ? 'Travel to $cleanTheme' : 'Day $d Start — $cleanTheme',
            type: d == 1 ? TripItemType.shinkansen : TripItemType.train,
            location: cleanTheme,
            memo: 'Grab an IC card or JR Pass before heading out!',
          ),
          TripScheduleItem(
            id: 'fb_${nowMs}_${d}_2',
            dayNumber: d,
            timeText: '11:00',
            title: 'Main Sightseeing in $cleanTheme',
            type: TripItemType.sightseeing,
            location: cleanTheme,
            memo: 'Visit the top landmark or cultural highlight.',
          ),
          TripScheduleItem(
            id: 'fb_${nowMs}_${d}_3',
            dayNumber: d,
            timeText: '12:30',
            title: 'Local Food & Lunch',
            type: TripItemType.food,
            location: cleanTheme,
            memo: 'Try local ramen, sushi, or regional specialties.',
          ),
          TripScheduleItem(
            id: 'fb_${nowMs}_${d}_4',
            dayNumber: d,
            timeText: d == days ? '16:00' : '17:30',
            title: d == days
                ? 'Souvenir Shopping & Return'
                : 'Hotel / Onsen Check-in & Dinner',
            type: d == days ? TripItemType.shopping : TripItemType.hotel,
            location: cleanTheme,
            memo: d == days
                ? 'Pick up tax-free souvenirs before heading back.'
                : 'Unwind and enjoy dinner near your stay.',
          ),
        ]);
      } else {
        fallbackItems.addAll([
          TripScheduleItem(
            id: 'fb_${nowMs}_${d}_1',
            dayNumber: d,
            timeText: '09:30',
            title: d == 1 ? '出発 ➔ $cleanTheme エリアへ移動' : '$cleanTheme Day $d スタート！',
            type: d == 1 ? TripItemType.shinkansen : TripItemType.car,
            location: cleanTheme,
            memo: '家族みんなで楽しい1日にしよう！',
          ),
          TripScheduleItem(
            id: 'fb_${nowMs}_${d}_2',
            dayNumber: d,
            timeText: '11:00',
            title: '$cleanTheme メイン観光・体験スポット',
            type: TripItemType.sightseeing,
            location: cleanTheme,
            memo: '小学生も大人もワクワクするメインスポット🎡',
          ),
          TripScheduleItem(
            id: 'fb_${nowMs}_${d}_3',
            dayNumber: d,
            timeText: '12:30',
            title: '$cleanTheme 名物グルメ・ランチ',
            type: TripItemType.food,
            location: cleanTheme,
            memo: '地元で人気のご当地グルメを堪能🍽️',
          ),
          TripScheduleItem(
            id: 'fb_${nowMs}_${d}_4',
            dayNumber: d,
            timeText: d == days ? '16:00' : '17:30',
            title: d == days ? 'お土産選び ➔ 帰路へ' : 'ホテル・温泉にチェックイン＆夕食',
            type: d == days ? TripItemType.shopping : TripItemType.hotel,
            location: cleanTheme,
            memo: d == days ? '思い出とお土産をたくさん持って帰宅🏠' : 'ゆっくり休んで疲れを癒やす♨️',
          ),
        ]);
      }
    }

    return TripPlan(
      id: 'trip_custom_$nowMs',
      title: isEnglish
          ? '✈️ $cleanTheme ($days ${days == 1 ? "Day" : "Days"})'
          : '✈️ $cleanTheme（$days日間）',
      subtitle: isEnglish
          ? 'Customizable Japan travel itinerary'
          : '自由に予定を追加・編集できる家族のしおり',
      totalDays: days,
      items: fallbackItems,
      updatedAtMs: nowMs,
      // end of generateCustomTripPlanWithAi
    );
  }
}

class _ExternalAreaTarget {
  final String prefName;
  final double defaultLat;
  final double defaultLng;

  const _ExternalAreaTarget(
    this.prefName,
    this.defaultLat,
    this.defaultLng,
  );
}
