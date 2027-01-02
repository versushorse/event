// ホーム画面（Android版：東北6県タブ・期間指定イベント検索・Google Maps周辺立ち寄り検索・天気予報連携・夫婦リアルタイム同期・GPS連携）
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_maps_flutter/google_maps_flutter.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/api_keys.local.dart';
import '../models/outing_spot.dart';
import '../services/app_locale_service.dart';
import '../services/gemini_service.dart';
import '../services/location_service.dart';
import '../services/monetization_service.dart';
import '../services/sync_service.dart';
import '../services/weather_service.dart';
import '../widgets/monetization_widgets.dart';
import '../widgets/safe_chips.dart';
import '../widgets/visited_memory_widgets.dart';
import 'dart:convert';
import 'dart:math';
import 'favorites_screen.dart';
import 'trip_planner_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  /// モーダル（詳細シートやダイアログ等）表示中は背景のGoogleマップへの
  /// ホイール拡大縮小・スクロール貫通を無効化する
  static WebGestureHandling resolveMapWebGestureHandling({
    required bool isCurrentRoute,
  }) {
    return isCurrentRoute
        ? WebGestureHandling.auto
        : WebGestureHandling.none;
  }

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  /// 全スポットデータ
  late List<OutingSpot> _allSpots;

  /// 現在のボトムナビタブ番号（0: 探す, 1: ドライブ地図, 2: 夫婦の行きたい）
  int _currentTabIndex = 0;

  /// 雨の日・寒い日安心モード（案B：天候連動スイッチ）
  bool _isRainOrColdMode = false;

  /// 家族の旅のしおり一覧（初期状態は空で、ユーザーが必要に応じて自由に作成）
  List<TripPlan> _tripPlans = [];
  int _selectedTripIndex = 0;

  /// 出発エリア名
  String _departureArea = '現在地を取得中...';

  /// 現在地の位置情報（GPS）
  LocationResult? _currentLocation;

  /// 現在地取得中フラグ
  bool _isLocating = false;

  static const String _prefKeyCustomRegions = 'custom_favorite_regions_v1';
  static const String _prefKeyAutoRegions = 'auto_gps_regions_v2';
  static const String _prefKeyManualRegions = 'manual_favorite_regions_v2';
  static const String _prefKeyAutoRegionEnabled = 'auto_gps_region_enabled_v2';
  static const String _prefSearchRadiusKmKey = 'search_radius_km';

  /// 現在地・地図周辺検索の検索範囲（km：デフォルト5km）
  int _searchRadiusKm = GeminiOutingService.defaultSearchRadiusKm;

  /// 最後に現在地・地図中心検索を実行した中心座標（範囲サークル描画用）
  LatLng? _lastSearchCenterLatLng;

  /// GPS現在地に応じて自動で切り替わる地方エリアのタブ一覧
  List<TohokuRegion> _autoRegions = [];

  /// ユーザーが「地域変更」から手動で固定追加した都道府県一覧（GPS移動でも維持）
  List<TohokuRegion> _manualRegions = [];

  /// GPS取得時に現在地エリアを自動追従するか
  bool _autoRegionFollowEnabled = true;

  /// SharedPreferencesからの地域設定読み込み完了フラグ（非同期競合防止）
  bool _hasLoadedRegionPrefs = false;

  /// 現在の表示モード（日本語おでかけナビ / 訪日客向け英語 Odekake Japan）
  bool _isEnglishMode =
      AppLocaleService.detectInitialModeSync() == AppDisplayMode.inboundEnglish;

  /// 英語モード専用クイック検索チップ
  static const List<String> _inboundQuickKeywords = [
    'Ramen',
    'Sushi',
    'Wagyu',
    'Izakaya',
    'English Menu',
    'Vegetarian',
    'Halal',
    'Tax-Free',
  ];

  /// 表示モードに応じた現在表示中のジャンル一覧
  List<SpotCategory> get _activeVisibleCategories => _isEnglishMode
      ? SpotCategory.inboundCategories
      : _visibleCategories;

  /// 表示モードに応じた地域タブ一覧（英語モードで未設定時は人気6エリアを表示）
  List<TohokuRegion> get _activeVisibleRegions =>
      (_isEnglishMode && _visibleRegions.isEmpty)
          ? TohokuRegion.defaultInboundRegions
          : _visibleRegions;

  /// ホーム画面の地域タブに実際に表示する都道府県一覧（自動＋手動の重複なし結合）
  List<TohokuRegion> get _visibleRegions => RegionTabManager.mergeVisibleRegions(
        autoRegions: _autoRegions,
        manualRegions: _manualRegions,
        autoEnabled: _autoRegionFollowEnabled,
      );

  /// 左端の「現在地」ボタンが選択されているか（商用版は初回デフォルトON）
  bool _isCurrentLocationSelected = true;

  /// 選択中の地域タブ（初期デフォルト：東京都）
  TohokuRegion _selectedRegion = TohokuRegion.tokyo;

  /// 現在選択中エリアの表示名（「現在地」選択時はGPSエリア名、地域選択時は都道府県名）
  String get _activeAreaLabel => _isCurrentLocationSelected
      ? (_currentLocation?.label ??
          _selectedRegion.localizedLabel(isEnglish: _isEnglishMode))
      : _selectedRegion.localizedLabel(isEnglish: _isEnglishMode);

  /// 選択中地域の週末天気予報
  AreaWeatherSummary? _currentRegionWeather;

  /// 天気予報取得用の対象週末期間（デフォルト：直近の週末 土曜〜日曜）
  late DateTimeRange _targetDateRange;

  /// 商用版：プレミアム会員フラグ＆本日の残り無料検索回数・PR回復回数
  bool _isPremium = false;
  int _remainingSearches = MonetizationService.freeDailySearchLimit;
  int _remainingRecoveries = MonetizationService.webDailyMaxRecoveries;

  static const String _prefKeyVisibleCategories = 'custom_visible_categories_v1';
  static const String _prefKeyCustomUserGenres = 'custom_user_genres_v1';

  /// ホーム画面に表示する定番ジャンル一覧（初期値：温泉・神社仏閣を除いた5ジャンル）
  List<SpotCategory> _visibleCategories =
      List<SpotCategory>.from(SpotCategory.defaultVisibleCategories);

  /// ユーザーが自由に追加したカスタムジャンル一覧
  List<String> _customUserGenres = [];

  /// 選択中のカスタムジャンル名
  String? _selectedCustomGenre;

  /// 選択中の種別フィルタ
  SpotCategory? _selectedCategory;

  /// 選択中のタイプタグフィルタ
  SpotTag? _selectedTag;

  /// AI検索バーの入力コントローラ
  final TextEditingController _searchController = TextEditingController();

  /// ドライブ地図タブ内の検索バー入力コントローラ
  final TextEditingController _mapSearchController = TextEditingController();

  /// ドライブ地図下部のスポット一覧スクロールコントローラ
  final ScrollController _mapSpotListScrollController = ScrollController();

  /// メイン探索タブ（AI提案・検索）のスクロールコントローラ
  final ScrollController _exploreScrollController = ScrollController();

  /// トップに戻るボタンの表示フラグ
  bool _showBackToTop = false;

  /// ドライブ地図下部のスポット一覧カードの表示・非表示フラグ
  bool _isMapListExpanded = true;

  /// AI検索中フラグ
  bool _isSearchingAi = false;

  /// AIからの要約コメント
  String _aiSummaryComment = '';

  /// 夫婦の好み分析AI（Gemini 3.5 Flash-Lite）のインサイト
  CouplePreferenceAiInsight? _coupleAiInsight;
  bool _isLoadingAiInsight = false;

  /// マップ画面で選択中のスポット
  OutingSpot? _selectedMapSpot;

  /// 「この周辺で立ち寄り先を探す」の基準となっているスポット（イベント会場など）
  OutingSpot? _anchorSpot;

  /// ドライブ地図の現在のカメラ中心座標
  LatLng _mapCenterLatLng = LatLng(
    TohokuRegion.tokyo.centerLat,
    TohokuRegion.tokyo.centerLng,
  );

  /// ドライブ地図上で選択中の周辺検索カテゴリ（複数選択対応）
  Set<SpotCategory> _mapAreaCategories = {};

  /// 夫婦共有ルームの合言葉（初期は空文字で端末内のみ）
  String _coupleRoomCode = '';

  /// このスマホの使用者（シングル通常利用時はme、共有ルームではメンバーA/B）
  PartnerPick _myRole = PartnerPick.me;

  /// 表示モードに応じた同期ステータス文字列
  String get _displaySyncStatusLabel {
    if (!_isEnglishMode) return _syncStatusLabel;
    if (_syncStatusLabel == '未設定（端末内のみ）') return 'Local only';
    if (_syncStatusLabel == '同期中...') return 'Syncing...';
    if (_syncStatusLabel == '未同期') return 'Not synced';
    return _syncStatusLabel;
  }

  /// 表示モードに応じた持ち物リスト表示名（デフォルト日本語項目の英訳フォールバック）
  String _localizedPackingItem(String key) {
    if (!_isEnglishMode) return key;
    const map = <String, String>{
      'エコバッグ・保冷バッグ（マルシェ・道の駅用）': 'Reusable Eco Bag',
      'お風呂・温泉セット（タオル・着替え）': 'Onsen Towel & Change of Clothes',
      'ボール・バドミントン・外遊び道具': 'Comfortable Walking Shoes',
      '子どもの着替え・動きやすい靴': 'Foldable Umbrella',
      '水筒・飲み物・おやつ': 'Water Bottle & Snacks',
      '汗拭きタオル・ウェットティッシュ': 'Hand Sanitizer & Wet Wipes',
      'モバイルバッテリー・充電ケーブル': 'Power Bank & Charging Cable',
      '羽織る上着・レジャーシート': 'Light Jacket & Cash (JPY)',
    };
    return map[key] ?? key;
  }

  /// 夫婦同期のステータス文字列
  String _syncStatusLabel = '未設定（端末内のみ）';

  /// Googleマップコントローラ
  GoogleMapController? _mapController;

  /// Googleマップの表示タイプ（通常 or 航空写真）
  MapType _currentMapType = MapType.normal;

  /// マップカメラを初期現在地に移動完了したかどうかのフラグ
  bool _hasMovedMapToUserLocation = false;

  /// 初回起動時の自動取得完了フラグ
  bool _hasAutoFetchedSpots = false;

  static const String _prefPackingListKey = 'commercial_packing_list_v1';

  /// ドライブ持ち物チェックリストの状態
  final Map<String, bool> _packingList = {
    'エコバッグ・保冷バッグ（マルシェ・道の駅用）': true,
    'お風呂・温泉セット（タオル・着替え）': true,
    'ボール・バドミントン・外遊び道具': true,
    '子どもの着替え・動きやすい靴': true,
    '水筒・飲み物・おやつ': true,
    '汗拭きタオル・ウェットティッシュ': true,
    'モバイルバッテリー・充電ケーブル': true,
    '羽織る上着・レジャーシート': false,
  };

  Future<void> _loadPackingList() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final jsonStr = prefs.getString(_prefPackingListKey);
      if (jsonStr == null || jsonStr.isEmpty) return;
      final decoded = jsonDecode(jsonStr);
      if (decoded is Map<String, dynamic>) {
        final restored = <String, bool>{};
        for (final entry in decoded.entries) {
          if (entry.key.trim().isNotEmpty && entry.value is bool) {
            restored[entry.key] = entry.value as bool;
          }
        }
        if (mounted) {
          setState(() {
            _packingList
              ..clear()
              ..addAll(restored);
          });
        }
      }
    } catch (e) {
      debugPrint('持ち物チェックリスト読み込みエラー: $e');
    }
  }

  Future<void> _savePackingList() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefPackingListKey, jsonEncode(_packingList));
    } catch (e) {
      debugPrint('持ち物チェックリスト保存エラー: $e');
    }
  }

  @override
  void initState() {
    super.initState();
    _targetDateRange = GeminiOutingService.getUpcomingWeekendRange();
    _allSpots = GeminiOutingService.getInitialSpots();
    _selectedMapSpot =
        _filteredSpots.isNotEmpty ? _filteredSpots.first : _allSpots.first;
    _aiSummaryComment =
        '🗺️ 【${_selectedRegion.label}】Googleマップ＆AIによる厳選お出かけスポットを表示しています！';
    _loadCustomRegions();
    _loadCustomGenres();
    _loadPackingList();
    _loadSearchRadius();
    _initMonetization();
    _initCoupleSync();
    _initDisplayMode();

    // スクロール位置を監視して「トップに戻るボタン」の表示/非表示を切り替え
    _exploreScrollController.addListener(() {
      final show = _exploreScrollController.hasClients &&
          _exploreScrollController.offset > 300;
      if (show != _showBackToTop && mounted) {
        setState(() => _showBackToTop = show);
      }
    });

    // 地域の週末天気を取得
    _fetchRegionWeather(_selectedRegion);

    // 1. 端末の直近キャッシュ位置（Last Known Location）を即座に反映
    LocationService.getLastKnownLocation().then((cachedLoc) {
      if (cachedLoc != null && mounted && _currentLocation == null) {
        setState(() {
          _currentLocation = cachedLoc;
          _departureArea = cachedLoc.label;
          _mapCenterLatLng = LatLng(cachedLoc.latitude, cachedLoc.longitude);
          _recalculateSpotDistances(cachedLoc.latitude, cachedLoc.longitude);
        });
        _applyAutoRegionFromLocation(cachedLoc);
        _autoFetchInitialSpotsOnce(cachedLoc);
      }
    });

    // 2. 続けて最新の高精度GPSを取得
    _fetchCurrentLocation(autoFetch: true, moveMap: false).then((_) {
      if (_currentLocation != null) {
        _applyAutoRegionFromLocation(_currentLocation!);
        _autoFetchInitialSpotsOnce(_currentLocation!);
      } else {
        _autoFetchInitialSpotsOnce(null);
      }
    });
  }

  bool _sameRegionList(List<TohokuRegion> a, List<TohokuRegion> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// GPS取得時に「自動エリア枠」だけを更新・保存し、変更時はユーザーへ通知する（手動追加枠は維持）
  Future<void> _updateAutoRegionFromGps(TohokuRegion? nearest) async {
    if (!_hasLoadedRegionPrefs) {
      await _loadCustomRegions();
    }
    if (!mounted || !_autoRegionFollowEnabled) return;

    final List<TohokuRegion> nextAuto = nearest == null
        ? const []
        : TohokuRegion.regionsByGroup(nearest.areaGroup);
    if (_sameRegionList(_autoRegions, nextAuto)) return;

    final wasEmpty = _autoRegions.isEmpty;
    await _saveRegionPreferences(
      autoRegions: nextAuto,
      manualRegions: _manualRegions,
      autoEnabled: _autoRegionFollowEnabled,
    );
    if (!mounted) return;
    setState(() {
      _autoRegions = nextAuto;
      final visible = _visibleRegions;
      if (!_isCurrentLocationSelected && !visible.contains(_selectedRegion)) {
        _selectedRegion =
            nearest ?? (visible.isNotEmpty ? visible.first : TohokuRegion.tokyo);
      }
    });

    if (nearest != null && nextAuto.isNotEmpty) {
      final regionNames = nextAuto
          .map((r) => _isEnglishMode ? r.englishLabel : r.label)
          .join(_isEnglishMode ? ', ' : '・');
      final groupName = TohokuRegion.localizedAreaGroup(
        nearest.areaGroup,
        isEnglish: _isEnglishMode,
      );
      final nearestName = _isEnglishMode ? nearest.englishLabel : nearest.label;
      final message = _isEnglishMode
          ? (wasEmpty
              ? '📍 Auto-selected $groupName areas ($regionNames) based on your location ($nearestName).'
              : '📍 Switched auto areas to $groupName ($regionNames) based on your location ($nearestName).')
          : (wasEmpty
              ? '📍 現在地（${nearest.label}）に合わせて、${nearest.areaGroup}エリア（$regionNames）を地域タブに自動設定しました！（地域変更から手動追加・OFFも可能）'
              : '📍 現在地（${nearest.label}）に合わせて、自動エリアを${nearest.areaGroup}（$regionNames）に切り替えました！${_manualRegions.isNotEmpty ? '（手動追加した地域はそのまま残っています）' : ''}');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(seconds: 5),
          showCloseIcon: true,
        ),
      );
    }
  }

  /// GPS現在地から最寄り都道府県＆地方セットを自動判定して反映
  void _applyAutoRegionFromLocation(LocationResult loc) {
    if (!mounted) return;
    if (!TohokuRegion.isInJapan(loc.latitude, loc.longitude)) {
      // 海外など日本国外の座標では自動エリアを空にし（手動追加地域は維持）、現在地座標の天気のみ更新
      _updateAutoRegionFromGps(null);
      WeatherService.fetchWeekendWeather(
        lat: loc.latitude,
        lng: loc.longitude,
        areaName: loc.label,
        targetSaturday: _targetDateRange.start,
      ).then((weather) {
        if (!mounted || weather == null) return;
        setState(() => _currentRegionWeather = weather);
      });
      return;
    }
    final nearest = TohokuRegion.nearestTo(loc.latitude, loc.longitude);
    setState(() {
      _selectedRegion = nearest;
    });
    _updateAutoRegionFromGps(nearest);
    _fetchRegionWeather(nearest);
  }

  /// 選択地域の週末天気を取得
  Future<void> _fetchRegionWeather(TohokuRegion region, [DateTimeRange? dateRange]) async {
    final range = dateRange ?? _targetDateRange;
    final weather = await WeatherService.fetchWeekendWeather(
      lat: region.centerLat,
      lng: region.centerLng,
      areaName: region.label,
      targetSaturday: range.start,
    );
    if (!mounted) return;
    setState(() {
      _currentRegionWeather = weather;
    });
  }

  /// 初回起動時に選択地域・現在地周辺のおすすめスポットを自動取得
  Future<void> _autoFetchInitialSpotsOnce(LocationResult? loc) async {
    if (_hasAutoFetchedSpots) return;
    _hasAutoFetchedSpots = true;

    final result = await GeminiOutingService.searchWithAi(
      query: '',
      departureArea: loc?.label ?? _departureArea,
      currentSpots: _allSpots,
      userLat: loc?.latitude,
      userLng: loc?.longitude,
      selectedRegion: _selectedRegion,
      targetDateRange: _targetDateRange,
      targetCategory: null,
      searchCenterLat:
          _isCurrentLocationSelected ? loc?.latitude : null,
      searchCenterLng:
          _isCurrentLocationSelected ? loc?.longitude : null,
      mapCenterLabel:
          _isCurrentLocationSelected ? loc?.label : null,
      isEnglish: _isEnglishMode,
    );
    if (!mounted) return;
    if (result.spots.isNotEmpty) {
      setState(() {
        final favMap = {for (final f in _favoriteSpots) f.id: f};
        _allSpots = result.spots.map((s) {
          if (favMap.containsKey(s.id)) {
            final fav = favMap[s.id]!;
            return s.copyWith(
              isFavorite: true,
              pickedBy: fav.pickedBy,
              coupleNote: fav.coupleNote,
            );
          }
          return s;
        }).toList();
        for (final fav in favMap.values) {
          if (!_allSpots.any((s) => s.id == fav.id)) {
            _allSpots.add(fav);
          }
        }
        _aiSummaryComment = result.aiSummaryComment;
        if (_filteredSpots.isNotEmpty) {
          _selectedMapSpot = _filteredSpots.first;
        }
      });
      final target = _resolveCurrentMapTarget();
      _mapCenterLatLng = target;
      if (_mapController != null) {
        _mapController!.moveCamera(CameraUpdate.newLatLngZoom(target, 11.5));
      }
      _fetchCoupleAiInsight();
    }
  }

  /// 現在の表示条件に応じてドライブ地図が指すべき最新座標を解決する
  LatLng _resolveCurrentMapTarget() {
    final visible = _filteredSpots;
    if (_selectedMapSpot != null &&
        visible.any((s) => s.id == _selectedMapSpot!.id)) {
      return LatLng(_selectedMapSpot!.latitude, _selectedMapSpot!.longitude);
    }
    if (visible.isNotEmpty) {
      return LatLng(visible.first.latitude, visible.first.longitude);
    }
    if (_currentLocation != null) {
      return LatLng(_currentLocation!.latitude, _currentLocation!.longitude);
    }
    return _mapCenterLatLng;
  }

  /// GPS現在地を取得し、各スポットまでの距離・所要時間を自動再計算
  Future<void> _fetchCurrentLocation({
    bool autoFetch = false,
    bool moveMap = false,
  }) async {
    if (_isLocating) return;
    setState(() => _isLocating = true);

    final loc = await LocationService.getCurrentLocation();
    if (!mounted) return;

    if (loc != null) {
      setState(() {
        _isLocating = false;
        _currentLocation = loc;
        _departureArea = loc.label;
        _recalculateSpotDistances(loc.latitude, loc.longitude);
      });

      final shouldMoveMap = moveMap || !_hasMovedMapToUserLocation;
      if (shouldMoveMap && _mapController != null) {
        _hasMovedMapToUserLocation = true;
        _mapCenterLatLng = LatLng(loc.latitude, loc.longitude);
        _mapController!.animateCamera(
          CameraUpdate.newCameraPosition(
            CameraPosition(
              target: LatLng(loc.latitude, loc.longitude),
              zoom: 12.0,
            ),
          ),
        );
      }

      if (!autoFetch) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('📍 現在地（${loc.label}）を取得しました！距離・所要時間を更新しました'),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } else {
      setState(() {
        _isLocating = false;
        if (_departureArea == '現在地を取得中...') {
          _departureArea = '東京エリア';
        }
      });

      if (!autoFetch) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('⚠️ 現在地を取得できませんでした。端末の位置情報（GPS）をONにしてください'),
            duration: Duration(seconds: 3),
          ),
        );
      }
    }
  }

  /// 現在地からの実距離（km）とおおよそのドライブ所要時間をスポットに反映
  void _recalculateSpotDistances(double userLat, double userLng) {
    _allSpots = _allSpots.map<OutingSpot>((spot) {
      final distKm = LocationService.calculateDistanceKm(
        startLat: userLat,
        startLng: userLng,
        endLat: spot.latitude,
        endLng: spot.longitude,
      );
      final driveMin = LocationService.estimateDriveMinutes(distKm);

      return spot.copyWith(
        driveMinutes: driveMin,
        distanceKm: distKm,
      );
    }).toList();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _mapSearchController.dispose();
    _mapSpotListScrollController.dispose();
    _exploreScrollController.dispose();
    _mapController?.dispose();
    super.dispose();
  }

  /// 夫婦間のローカル保存およびクラウド同期の初期化
  Future<void> _initCoupleSync() async {
    final code = await CoupleSyncService.getRoomCode();
    final savedRole = await CoupleSyncService.getMyRole();
    var savedFavs = await CoupleSyncService.loadLocalFavorites();
    var savedTrips = await CoupleSyncService.loadLocalTrips();
    final prefs = await SharedPreferences.getInstance();

    // 初回のみ旧サンプルしおりが残っている場合は空状態へ移行（ユーザー作成分は保護）
    final hasClearedStarterTrip =
        prefs.getBool('commercial_cleared_starter_trip_v1') ?? false;
    if (!hasClearedStarterTrip) {
      await prefs.setBool('commercial_cleared_starter_trip_v1', true);
      if (savedTrips.length == 1 &&
          savedTrips.first.id == 'trip_osaka_nagoya_starter') {
        savedTrips = [];
        await CoupleSyncService.saveLocalTrips([]);
      }
    }

    if (mounted) {
      setState(() {
        _tripPlans = savedTrips;
        if (savedRole != null) {
          _myRole = savedRole;
        }
      });
    }

    final hasIsolatedFavs =
        prefs.getBool('commercial_isolated_favs_v1') ?? false;
    if (!hasIsolatedFavs) {
      await prefs.setBool('commercial_isolated_favs_v1', true);
      if (code.isEmpty) {
        await CoupleSyncService.saveLocalFavorites([]);
        savedFavs = [];
      }
    }

    setState(() {
      _coupleRoomCode = code;
      if (savedFavs.isNotEmpty) {
        _applySyncedFavoritesToSpots(savedFavs, replaceMissingWithFalse: false);
      }
      if (code.isEmpty) {
        _syncStatusLabel = '未設定（端末内のみ）';
      }
    });

    if (code.isNotEmpty) {
      _triggerCloudSync();
    }
  }

  /// 同期済みお気に入りリストを _allSpots へ反映する共通ヘルパー
  void _applySyncedFavoritesToSpots(
    List<OutingSpot> syncedFavs, {
    bool replaceMissingWithFalse = true,
  }) {
    final favMap = <String, OutingSpot>{for (final s in syncedFavs) s.id: s};
    _allSpots = _allSpots.map((spot) {
      final synced = favMap[spot.id];
      if (synced != null) {
        return spot.copyWith(
          isFavorite: true,
          pickedBy: synced.pickedBy,
          coupleNote: synced.coupleNote,
          isVisited: synced.isVisited,
          visitedDate: synced.visitedDate,
          visitedRating: synced.visitedRating,
          visitedMemory: synced.visitedMemory,
          visitedPhotos: synced.visitedPhotos,
        );
      } else if (replaceMissingWithFalse) {
        return spot.copyWith(isFavorite: false);
      }
      return spot;
    }).toList();
    for (final synced in syncedFavs) {
      if (!_allSpots.any((s) => s.id == synced.id)) {
        _allSpots.add(synced.copyWith(isFavorite: true));
      }
    }
    if (_selectedMapSpot != null) {
      _selectedMapSpot = _allSpots.firstWhere(
        (s) => s.id == _selectedMapSpot!.id,
        orElse: () => _selectedMapSpot!,
      );
    }
    if (_anchorSpot != null) {
      _anchorSpot = _allSpots.firstWhere(
        (s) => s.id == _anchorSpot!.id,
        orElse: () => _anchorSpot!,
      );
    }
  }

  /// クラウド同期を実行する（相手の最新変更を受信・安全マージ）
  Future<void> _triggerCloudSync() async {
    if (_coupleRoomCode.trim().isEmpty) {
      if (mounted) {
        setState(() => _syncStatusLabel = '未設定（端末内のみ）');
      }
      return;
    }
    setState(() => _syncStatusLabel = '同期中...');
    final localFavs = _favoriteSpots;
    final pulled = await CoupleSyncService.pullFromCloud(
      roomCode: _coupleRoomCode,
      currentLocal: localFavs,
    );

    if (!mounted) return;
    if (pulled != null) {
      setState(() {
        _applySyncedFavoritesToSpots(pulled, replaceMissingWithFalse: true);
      });
    }

    final lastSync = await CoupleSyncService.getLastSyncLabel();
    if (!mounted) return;
    setState(() {
      _syncStatusLabel = lastSync;
    });

    // 旅のしおりもクラウド同期
    final syncedTrips = await CoupleSyncService.pullTripsFromCloud(
      roomCode: _coupleRoomCode,
      currentLocal: _tripPlans,
    );
    if (mounted) {
      setState(() => _tripPlans = syncedTrips);
    }

    // クラウド受信後に夫婦の好みを再分析
    _fetchCoupleAiInsight();
  }

  /// 夫婦の好み分析AI（Gemini 3.5 Flash-Lite）の分析・提案を取得
  Future<void> _fetchCoupleAiInsight({bool forceRefresh = false}) async {
    if (!mounted) return;
    setState(() => _isLoadingAiInsight = true);
    try {
      final insight = await GeminiOutingService.generatePersonalizedInsight(
        favorites: _favoriteSpots,
        currentRegion: _selectedRegion,
        currentSpots: _allSpots,
        dateRange: _targetDateRange,
      );
      if (mounted) {
        setState(() {
          _coupleAiInsight = insight;
          _isLoadingAiInsight = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() => _isLoadingAiInsight = false);
      }
    }
  }

  /// 直近の検索結果に含まれるスポットIDセット
  Set<String>? _activeSearchResultIds;

  /// フィルタ条件に合致するスポット一覧（選択地域や検索結果をそのまま表示）
  List<OutingSpot> get _filteredSpots {
    final hasCustomTextQuery = _searchController.text.trim().isNotEmpty;
    return _allSpots.where((spot) {
      if (_activeSearchResultIds != null &&
          !_activeSearchResultIds!.contains(spot.id)) {
        return false;
      }
      if (_selectedCategory != null &&
          spot.category != _selectedCategory &&
          spot.id != _anchorSpot?.id) {
        return false;
      }
      // 特定のジャンルや検索語が指定されていない初期表示・「すべて」表示では、
      // ジャンル設定で非表示にしている標準カテゴリ（温泉・神社仏閣など）を除外する
      if (_selectedCategory == null &&
          _selectedCustomGenre == null &&
          _mapAreaCategories.isEmpty &&
          !hasCustomTextQuery &&
          spot.id != _anchorSpot?.id &&
          SpotCategory.commercialCategories.contains(spot.category) &&
          !_visibleCategories.contains(spot.category)) {
        return false;
      }
      if (_isRainOrColdMode && !spot.isRainOrColdFriendly) {
        return false;
      }
      if (_selectedTag != null && !spot.tags.contains(_selectedTag)) {
        return false;
      }
      return true;
    }).toList();
  }

  /// お気に入り登録済みスポット一覧
  List<OutingSpot> get _favoriteSpots =>
      _allSpots.where((s) => s.isFavorite).toList();

  /// ジャンルボタンをタップしたときの検索（検索窓に「山寺」等の目的地が入力されていれば掛け合わせ検索！）
  Future<void> _selectGenreAndSearch(SpotCategory? category) async {
    final currentInput = _searchController.text.trim();
    setState(() {
      _selectedCustomGenre = null;
      _selectedCategory = category;
      _selectedTag = null;
      _anchorSpot = null;
    });
    await _runAiSearch(currentInput.isNotEmpty ? currentInput : null, category);
  }

  /// 自由追加したカスタムジャンルチップをタップしたときの検索
  Future<void> _selectCustomGenreAndSearch(String genre) async {
    if (_selectedCustomGenre == genre) {
      await _selectGenreAndSearch(null);
      return;
    }
    setState(() {
      _selectedCustomGenre = genre;
      _selectedCategory = null;
      _selectedTag = null;
      _anchorSpot = null;
    });
    final currentInput = _searchController.text.trim();
    final searchQuery =
        currentInput.isNotEmpty ? '$currentInput $genre' : genre;
    await _runAiSearch(null, null, searchQuery);
  }

  /// 保存済みの表示ジャンル＆自由追加ジャンル一覧をSharedPreferencesから復元
  Future<void> _loadCustomGenres() async {
    final prefs = await SharedPreferences.getInstance();
    final catKeys = prefs.getStringList(_prefKeyVisibleCategories);
    final userGenres = prefs.getStringList(_prefKeyCustomUserGenres);
    if (!mounted) return;
    setState(() {
      if (catKeys != null) {
        final loadedCats = <SpotCategory>[];
        for (final k in catKeys) {
          final cat = SpotCategory.fromKey(k);
          if (cat != null &&
              SpotCategory.commercialCategories.contains(cat) &&
              !loadedCats.contains(cat)) {
            loadedCats.add(cat);
          }
        }
        _visibleCategories = loadedCats;
      }
      if (userGenres != null) {
        _customUserGenres =
            userGenres.where((g) => g.trim().isNotEmpty).toList();
      }
    });
  }

  /// 表示ジャンル＆自由追加ジャンル一覧をSharedPreferencesへ保存
  Future<void> _saveCustomGenres(
    List<SpotCategory> categories,
    List<String> userGenres,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _prefKeyVisibleCategories,
      categories.map((c) => c.name).toList(),
    );
    await prefs.setStringList(_prefKeyCustomUserGenres, userGenres);
  }

  /// 「ジャンル追加」ボタン押下時に表示するジャンルカスタマイズボトムシート
  Future<void> _showCustomizeGenresSheet() async {
    final selectedCats = _visibleCategories.toSet();
    final activeCustomGenres = List<String>.from(_customUserGenres);
    final addController = TextEditingController();

    const presetSuggestions = <String>[
      '☕ カフェ・スイーツ',
      '🐠 水族館・動物園',
      '🏕️ キャンプ・BBQ',
      '🛍️ ショッピングモール',
      '🚗 道の駅',
    ];

    final result = await showModalBottomSheet<
        ({List<SpotCategory> categories, List<String> customGenres})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final colorScheme = Theme.of(ctx).colorScheme;
            final allCustomOptions = <String>[
              ...presetSuggestions,
              ...activeCustomGenres.where((g) => !presetSuggestions.contains(g)),
            ];

            void addNewGenre() {
              final text = addController.text.trim();
              if (text.isEmpty) return;
              setModalState(() {
                if (!activeCustomGenres.contains(text)) {
                  activeCustomGenres.add(text);
                }
                addController.clear();
              });
            }

            final orderedCats = SpotCategory.commercialCategories
                .where((c) => selectedCats.contains(c))
                .toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.78,
              minChildSize: 0.5,
              maxChildSize: 0.92,
              expand: false,
              builder: (_, scrollController) {
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                      child: Row(
                        children: [
                          const Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '🏷️ お出かけジャンルの追加・編集',
                                  style: TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                SizedBox(height: 2),
                                Text(
                                  '好きなジャンルを自由に追加したり、温泉・神社仏閣などの表示を切り替えられます',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                        children: [
                          Text(
                            '✨ 自由なキーワードでジャンルを追加',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: addController,
                                  onSubmitted: (_) => addNewGenre(),
                                  decoration: const InputDecoration(
                                    hintText: '例: カフェ、ラーメン、水族館、道の駅...',
                                    isDense: true,
                                    border: OutlineInputBorder(),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              FilledButton.tonalIcon(
                                onPressed: addNewGenre,
                                icon: const Icon(Icons.add, size: 18),
                                label: const Text('追加'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            '📌 定番ジャンル（温泉・神社仏閣のON/OFFもここで切替）',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children:
                                SpotCategory.commercialCategories.map((cat) {
                              final isChecked = selectedCats.contains(cat);
                              return SafeFilterChip(
                                avatar: Text(cat.icon,
                                    style: const TextStyle(fontSize: 13)),
                                label: Text(
                                  cat.label,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isChecked
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                selected: isChecked,
                                selectedColor: colorScheme.primaryContainer,
                                visualDensity: VisualDensity.compact,
                                onSelected: (selected) {
                                  setModalState(() {
                                    if (selected) {
                                      selectedCats.add(cat);
                                    } else {
                                      selectedCats.remove(cat);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            '💡 おすすめ追加候補 ＆ 自由追加ジャンル',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: allCustomOptions.map((genre) {
                              final isChecked =
                                  activeCustomGenres.contains(genre);
                              return SafeFilterChip(
                                avatar: const Text('✨',
                                    style: TextStyle(fontSize: 12)),
                                label: Text(
                                  genre,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isChecked
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                selected: isChecked,
                                selectedColor: colorScheme.primaryContainer,
                                visualDensity: VisualDensity.compact,
                                onSelected: (selected) {
                                  setModalState(() {
                                    if (selected) {
                                      if (!activeCustomGenres.contains(genre)) {
                                        activeCustomGenres.add(genre);
                                      }
                                    } else {
                                      activeCustomGenres.remove(genre);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      child: Row(
                        children: [
                          TextButton(
                            onPressed: () {
                              setModalState(() {
                                selectedCats
                                  ..clear()
                                  ..addAll(
                                      SpotCategory.defaultVisibleCategories);
                                activeCustomGenres.clear();
                              });
                            },
                            child: const Text('初期状態に戻す'),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: () => Navigator.of(ctx).pop((
                              categories: orderedCats,
                              customGenres: activeCustomGenres,
                            )),
                            icon: const Icon(Icons.check, size: 18),
                            label: Text(
                              '保存して反映（${orderedCats.length + activeCustomGenres.length}件）',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );

    addController.dispose();
    if (result == null || !mounted) return;
    await _saveCustomGenres(result.categories, result.customGenres);

    final needResetCat = _selectedCategory != null &&
        !result.categories.contains(_selectedCategory);
    final needResetCustom = _selectedCustomGenre != null &&
        !result.customGenres.contains(_selectedCustomGenre);
    setState(() {
      _visibleCategories = result.categories;
      _customUserGenres = result.customGenres;
      if (needResetCat) _selectedCategory = null;
      if (needResetCustom) _selectedCustomGenre = null;
    });
    if (needResetCat || needResetCustom) {
      await _selectGenreAndSearch(null);
    }
  }

  List<TohokuRegion> _decodeRegionList(List<String>? keys) {
    if (keys == null || keys.isEmpty) return const [];
    final loaded = <TohokuRegion>[];
    for (final k in keys) {
      final region = TohokuRegion.fromKey(k);
      if (region != null && !loaded.contains(region)) {
        loaded.add(region);
      }
    }
    return loaded;
  }

  /// 保存済みの自動／手動地域設定をSharedPreferencesから復元（v1からの移行にも対応）
  Future<void> _loadCustomRegions() async {
    final prefs = await SharedPreferences.getInstance();
    final hasV2 = prefs.containsKey(_prefKeyAutoRegions) ||
        prefs.containsKey(_prefKeyManualRegions) ||
        prefs.containsKey(_prefKeyAutoRegionEnabled);

    List<TohokuRegion> loadedAuto = const [];
    List<TohokuRegion> loadedManual = const [];
    bool loadedAutoEnabled = true;

    if (hasV2) {
      loadedAuto = _decodeRegionList(prefs.getStringList(_prefKeyAutoRegions));
      loadedManual =
          _decodeRegionList(prefs.getStringList(_prefKeyManualRegions));
      loadedAutoEnabled = prefs.getBool(_prefKeyAutoRegionEnabled) ?? true;
    } else if (prefs.containsKey(_prefKeyCustomRegions)) {
      final legacy =
          _decodeRegionList(prefs.getStringList(_prefKeyCustomRegions));
      final migrated = RegionTabManager.migrateLegacyRegions(legacy);
      loadedAuto = migrated.autoRegions;
      loadedManual = migrated.manualRegions;
      await _saveRegionPreferences(
        autoRegions: loadedAuto,
        manualRegions: loadedManual,
        autoEnabled: loadedAutoEnabled,
      );
    } else {
      _hasLoadedRegionPrefs = true;
      return;
    }

    if (!mounted) return;
    final visible = RegionTabManager.mergeVisibleRegions(
      autoRegions: loadedAuto,
      manualRegions: loadedManual,
      autoEnabled: loadedAutoEnabled,
    );
    final needsRegionSwitch =
        visible.isNotEmpty && !visible.contains(_selectedRegion);

    setState(() {
      _hasLoadedRegionPrefs = true;
      _autoRegions = loadedAuto;
      _manualRegions = loadedManual;
      _autoRegionFollowEnabled = loadedAutoEnabled;
      if (visible.isEmpty) {
        _isCurrentLocationSelected = true;
      } else if (needsRegionSwitch) {
        _selectedRegion = visible.first;
        _mapCenterLatLng = LatLng(
          _selectedRegion.centerLat,
          _selectedRegion.centerLng,
        );
      }
    });
    if (needsRegionSwitch && !_isCurrentLocationSelected) {
      _fetchRegionWeather(_selectedRegion);
    }
  }

  /// 自動・手動の地域設定をSharedPreferencesへ保存
  Future<void> _saveRegionPreferences({
    required List<TohokuRegion> autoRegions,
    required List<TohokuRegion> manualRegions,
    required bool autoEnabled,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _prefKeyAutoRegions,
      autoRegions.map((r) => r.name).toList(),
    );
    await prefs.setStringList(
      _prefKeyManualRegions,
      manualRegions.map((r) => r.name).toList(),
    );
    await prefs.setBool(_prefKeyAutoRegionEnabled, autoEnabled);
  }

  /// 保存済みの検索範囲（km）を読み込む
  Future<void> _loadSearchRadius() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_prefSearchRadiusKmKey);
      if (saved != null &&
          GeminiOutingService.searchRadiusOptionsKm.contains(saved) &&
          mounted) {
        setState(() => _searchRadiusKm = saved);
      }
    } catch (_) {}
  }

  /// 検索範囲（km）を保存する
  Future<void> _saveSearchRadius(int radiusKm) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_prefSearchRadiusKmKey, radiusKm);
    } catch (_) {}
  }

  /// 検索範囲（km）に応じた適切な地図ズーム倍率を返す
  double _zoomForSearchRadiusKm(int radiusKm) {
    if (radiusKm <= 1) return 14.5;
    if (radiusKm <= 3) return 13.2;
    if (radiusKm <= 5) return 12.4;
    if (radiusKm <= 10) return 11.4;
    return 10.0;
  }

  /// 検索範囲（1km / 3km / 5km / 10km / 30km）を選択するボトムシート
  Future<void> _showSearchRadiusSelectorSheet(
    BuildContext context, {
    required bool isFromMap,
  }) async {
    final options = _isEnglishMode
        ? const <(int, String)>[
            (1, '🚶 1 km (Walkable)'),
            (3, '🚲 3 km (Neighborhood)'),
            (5, '🚗 5 km (Default)'),
            (10, '🛣️ 10 km (Short Trip)'),
            (30, '🏔️ 30 km (Wide Area)'),
          ]
        : const <(int, String)>[
            (1, '🚶 1km（徒歩圏・駅前）'),
            (3, '🚲 3km（ご近所・車で約5分）'),
            (5, '🚗 5km（標準・車で約10分）'),
            (10, '🛣️ 10km（車で約20分）'),
            (30, '🏔️ 30km（ドライブ広域）'),
          ];
    final selected = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        final cs = Theme.of(sheetCtx).colorScheme;
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEnglishMode
                      ? '📏 Search Radius (Nearby / Map)'
                      : '📏 検索範囲を選択（現在地・地図周辺）',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  _isEnglishMode
                      ? 'Smaller radius finds closer spots first; expands automatically if few results.'
                      : '狭くするとすぐ近くのお店が漏れにくくなり、見当たらない場合は自動で広げて補完します',
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 8),
                ...options.map((opt) {
                  final isCurrent = opt.$1 == _searchRadiusKm;
                  return ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    selected: isCurrent,
                    selectedTileColor: cs.primaryContainer.withValues(alpha: 0.45),
                    leading: Icon(
                      isCurrent
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: isCurrent ? cs.primary : cs.onSurfaceVariant,
                    ),
                    title: Text(
                      opt.$2,
                      style: TextStyle(
                        fontWeight: isCurrent ? FontWeight.bold : FontWeight.w500,
                      ),
                    ),
                    onTap: () => Navigator.of(sheetCtx).pop(opt.$1),
                  );
                }),
              ],
            ),
          ),
        );
      },
    );
    if (selected == null || !mounted) return;
    setState(() => _searchRadiusKm = selected);
    await _saveSearchRadius(selected);
    if (!mounted) return;

    if (isFromMap) {
      _mapController?.animateCamera(
        CameraUpdate.newLatLngZoom(
          _mapCenterLatLng,
          _zoomForSearchRadiusKm(selected),
        ),
      );
      await _runMapAreaSearch(
        categories: _mapAreaCategories,
        customQuery: _mapSearchController.text,
      );
    } else {
      await _runAiSearch(null, _selectedCategory);
    }
  }

  /// 左端の「現在地」ボタンをタップしたときのGPS取得＆現在地周辺検索
  Future<void> _selectCurrentLocationAndSearch() async {
    setState(() {
      _isCurrentLocationSelected = true;
      _anchorSpot = null;
    });

    await _fetchCurrentLocation(autoFetch: false, moveMap: true);
    if (!mounted) return;

    final loc = _currentLocation;
    if (loc != null) {
      if (TohokuRegion.isInJapan(loc.latitude, loc.longitude)) {
        final nearest = TohokuRegion.nearestTo(loc.latitude, loc.longitude);
        setState(() {
          _selectedRegion = nearest;
          _mapCenterLatLng = LatLng(loc.latitude, loc.longitude);
        });
        await _updateAutoRegionFromGps(nearest);
      } else {
        setState(() {
          _mapCenterLatLng = LatLng(loc.latitude, loc.longitude);
        });
        await _updateAutoRegionFromGps(null);
      }
      final weather = await WeatherService.fetchWeekendWeather(
        lat: loc.latitude,
        lng: loc.longitude,
        areaName: loc.label,
        targetSaturday: _targetDateRange.start,
      );
      if (mounted && weather != null) {
        setState(() => _currentRegionWeather = weather);
      }
    } else {
      _fetchRegionWeather(_selectedRegion);
    }

    await _runAiSearch(null, _selectedCategory);
    _fetchCoupleAiInsight();
  }

  /// 地域タブをタップしたときの検索
  Future<void> _selectRegionAndSearch(TohokuRegion region) async {
    setState(() {
      _isCurrentLocationSelected = false;
      _selectedRegion = region;
      _anchorSpot = null;
      _mapCenterLatLng = LatLng(region.centerLat, region.centerLng);
    });
    _fetchRegionWeather(region);
    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(_mapCenterLatLng, 10.5),
    );
    await _runAiSearch(null, _selectedCategory);
    _fetchCoupleAiInsight();
  }

  /// 「地域変更」ボタン押下時に表示する「よく行くお出かけ地域の設定」ボトムシート
  Future<void> _showCustomizeRegionsSheet() async {
    bool tempAutoEnabled = _autoRegionFollowEnabled;
    final selectedManualSet = _manualRegions.toSet();

    final presets = _isEnglishMode
        ? <MapEntry<String, List<TohokuRegion>>>[
            const MapEntry('Top 6 Japan', TohokuRegion.defaultInboundRegions),
            MapEntry('Kanto', TohokuRegion.regionsByGroup('関東')),
            MapEntry('Kansai', TohokuRegion.regionsByGroup('関西')),
            MapEntry('Chubu', TohokuRegion.regionsByGroup('中部・北陸')),
            const MapEntry('Tohoku', TohokuRegion.defaultTohokuRegions),
            const MapEntry('Hokkaido', [TohokuRegion.hokkaido]),
            MapEntry('Chugoku / Shikoku', TohokuRegion.regionsByGroup('中国・四国')),
            MapEntry('Kyushu / Okinawa', TohokuRegion.regionsByGroup('九州・沖縄')),
          ]
        : <MapEntry<String, List<TohokuRegion>>>[
            MapEntry('関東7都県', TohokuRegion.regionsByGroup('関東')),
            MapEntry('関西6府県', TohokuRegion.regionsByGroup('関西')),
            MapEntry('中部・北陸', TohokuRegion.regionsByGroup('中部・北陸')),
            const MapEntry('東北6県', TohokuRegion.defaultTohokuRegions),
            const MapEntry('北海道', [TohokuRegion.hokkaido]),
            MapEntry('中国・四国', TohokuRegion.regionsByGroup('中国・四国')),
            MapEntry('九州・沖縄', TohokuRegion.regionsByGroup('九州・沖縄')),
          ];

    final result = await showModalBottomSheet<
        ({bool autoEnabled, List<TohokuRegion> manualRegions})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final colorScheme = Theme.of(ctx).colorScheme;
            final orderedManual = TohokuRegion.values
                .where((r) => selectedManualSet.contains(r))
                .toList();
            final autoSummary = _isEnglishMode
                ? (_autoRegions.isEmpty
                    ? 'Enable GPS to automatically show nearby areas'
                    : 'Auto: ${_autoRegions.map((r) => r.englishLabel).join(', ')} (updates as you move)')
                : (_autoRegions.isEmpty
                    ? '現在地を取得すると、その地方の都道府県が自動で表示されます'
                    : '自動表示中: ${_autoRegions.map((r) => r.label).join('・')}（移動すると自動切替）');

            return DraggableScrollableSheet(
              initialChildSize: 0.78,
              minChildSize: 0.5,
              maxChildSize: 0.92,
              expand: false,
              builder: (_, scrollController) {
                return Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _isEnglishMode
                                      ? '🗾 Select Favorite Areas'
                                      : '🗾 よく行くお出かけ地域の設定',
                                  style: const TextStyle(
                                    fontSize: 16.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _isEnglishMode
                                      ? 'Configure auto GPS areas and pinned travel destinations.'
                                      : '現在地に連動する「自動枠」と、常に残る「手動追加枠」を分けて設定できます',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => Navigator.of(ctx).pop(),
                            icon: const Icon(Icons.close),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: ListView(
                        controller: scrollController,
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
                        children: [
                          Container(
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer
                                  .withValues(alpha: 0.25),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: colorScheme.outlineVariant,
                              ),
                            ),
                            child: SwitchListTile(
                              value: tempAutoEnabled,
                              onChanged: (val) {
                                setModalState(() {
                                  tempAutoEnabled = val;
                                });
                              },
                              title: Text(
                                _isEnglishMode
                                    ? '📍 Auto-switch areas by GPS'
                                    : '📍 GPSに合わせて現在地エリアを自動切替',
                                style: const TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: Text(
                                autoSummary,
                                style: const TextStyle(fontSize: 11.5),
                              ),
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            _isEnglishMode
                                ? '⭐ Pinned Areas (stay visible even when moving)'
                                : '⭐ 手動で固定追加する地域（GPSが変わっても消えません）',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.primary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _isEnglishMode
                                ? 'Tap areas below to pin them (${orderedManual.length} pinned)'
                                : '旅行先やよく行く地域を下のボタンから固定追加できます（現在 ${orderedManual.length}件）',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: colorScheme.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: presets.map((preset) {
                              return SafeActionChip(
                                label: Text(
                                  '+ ${preset.key}',
                                  style: const TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                backgroundColor: colorScheme.primaryContainer
                                    .withValues(alpha: 0.35),
                                visualDensity: VisualDensity.compact,
                                onPressed: () {
                                  setModalState(() {
                                    selectedManualSet.addAll(preset.value);
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          const SizedBox(height: 14),
                          ...TohokuRegion.allAreaGroups.map((group) {
                            final regions = TohokuRegion.regionsByGroup(group);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 12),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    TohokuRegion.localizedAreaGroup(
                                      group,
                                      isEnglish: _isEnglishMode,
                                    ),
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: regions.map((region) {
                                      final isChecked =
                                          selectedManualSet.contains(region);
                                      return SafeFilterChip(
                                        avatar: Text(
                                          region.icon,
                                          style: const TextStyle(fontSize: 13),
                                        ),
                                        label: Text(
                                          region.localizedLabel(
                                            isEnglish: _isEnglishMode,
                                          ),
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: isChecked
                                                ? FontWeight.bold
                                                : FontWeight.normal,
                                          ),
                                        ),
                                        selected: isChecked,
                                        selectedColor:
                                            colorScheme.primaryContainer,
                                        visualDensity: VisualDensity.compact,
                                        onSelected: (selected) {
                                          setModalState(() {
                                            if (selected) {
                                              selectedManualSet.add(region);
                                            } else {
                                              selectedManualSet.remove(region);
                                            }
                                          });
                                        },
                                      );
                                    }).toList(),
                                  ),
                                ],
                              ),
                            );
                          }),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                      child: Row(
                        children: [
                          TextButton(
                            onPressed: () {
                              setModalState(() {
                                selectedManualSet.clear();
                              });
                            },
                            child: Text(
                              _isEnglishMode ? 'Clear Pinned' : '手動選択をクリア',
                            ),
                          ),
                          const Spacer(),
                          FilledButton.icon(
                            onPressed: () => Navigator.of(ctx).pop((
                              autoEnabled: tempAutoEnabled,
                              manualRegions: orderedManual,
                            )),
                            icon: const Icon(Icons.check, size: 18),
                            label: Text(
                              _isEnglishMode
                                  ? 'Save & Apply (${orderedManual.length} pinned)'
                                  : '保存して反映（手動 ${orderedManual.length}件）',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );
      },
    );

    if (result == null || !mounted) return;
    final wasAutoEnabled = _autoRegionFollowEnabled;
    await _saveRegionPreferences(
      autoRegions: _autoRegions,
      manualRegions: result.manualRegions,
      autoEnabled: result.autoEnabled,
    );
    setState(() {
      _hasLoadedRegionPrefs = true;
      _autoRegionFollowEnabled = result.autoEnabled;
      _manualRegions = result.manualRegions;
      if (_visibleRegions.isEmpty) {
        _isCurrentLocationSelected = true;
      }
    });

    if (!wasAutoEnabled && result.autoEnabled && _currentLocation != null) {
      final loc = _currentLocation!;
      final nearest = TohokuRegion.isInJapan(loc.latitude, loc.longitude)
          ? TohokuRegion.nearestTo(loc.latitude, loc.longitude)
          : null;
      await _updateAutoRegionFromGps(nearest);
    }

    if (!mounted) return;
    final visibleAfter = _visibleRegions;
    if (visibleAfter.isNotEmpty &&
        !visibleAfter.contains(_selectedRegion) &&
        !_isCurrentLocationSelected) {
      await _selectRegionAndSearch(visibleAfter.first);
    }
  }

  /// 商用版：プレミアム会員状態と本日の検索残り回数・PR回復回数を読み込み
  Future<void> _initMonetization() async {
    final prem = await MonetizationService.isPremium();
    final rem = await MonetizationService.getRemainingSearches();
    final rec = await MonetizationService.getRemainingRecoveries();
    if (!mounted) return;
    setState(() {
      _isPremium = prem;
      _remainingSearches = rem;
      _remainingRecoveries = rec;
    });
  }

  /// ファミリープレミアム案内＆プレビュー切替シートを開く
  Future<void> _openPremiumSheet() async {
    await showPremiumPlanSheet(
      context,
      isPremium: _isPremium,
      remainingSearches: _remainingSearches,
      onTogglePremium: (val) async {
        await MonetizationService.setPremium(val);
        if (!mounted) return;
        setState(() => _isPremium = val);
      },
      onResetQuota: () async {
        final resetVal = await MonetizationService.resetDailyQuota();
        final resetRec = await MonetizationService.getRemainingRecoveries();
        if (!mounted) return;
        setState(() {
          _remainingSearches = resetVal;
          _remainingRecoveries = resetRec;
        });
      },
      onOpenPrivacyPolicy: () =>
          _launchWebUrl(MonetizationService.privacyPolicyUrl),
      onOpenAndroidApp: () =>
          _launchWebUrl(MonetizationService.androidPlayStoreUrl),
      isEnglish: _isEnglishMode,
    );
  }

  /// 検索回数の消費チェック（無料枠0のときはPR案内回復または上限案内を表示）
  Future<bool> _consumeSearchQuotaOrShowAd() async {
    if (_isPremium) return true;
    final ok = await MonetizationService.tryConsumeSearch();
    final rem = await MonetizationService.getRemainingSearches();
    final rec = await MonetizationService.getRemainingRecoveries();
    if (mounted) {
      setState(() {
        _remainingSearches = rem;
        _remainingRecoveries = rec;
      });
    }
    if (ok) return true;

    if (!mounted || rec <= 0) {
      if (mounted) {
        await showSearchQuotaExceededDialog(
          context,
          isEnglish: _isEnglishMode,
          onRewardCompleted: () {},
          onOpenPremium: _openPremiumSheet,
          onOpenAffiliateUrl: _launchWebUrl,
          areaLabel: _activeAreaLabel,
          remainingRecoveries: rec,
        );
      }
      return false;
    }

    bool recovered = false;
    await showSearchQuotaExceededDialog(
      context,
      isEnglish: _isEnglishMode,
      onRewardCompleted: () {
        recovered = true;
      },
      onOpenPremium: _openPremiumSheet,
      onOpenAffiliateUrl: _launchWebUrl,
      areaLabel: _activeAreaLabel,
      remainingRecoveries: rec,
    );
    if (recovered) {
      await MonetizationService.grantRewardSearchBonus();
      final retryOk = await MonetizationService.tryConsumeSearch();
      final afterRem = await MonetizationService.getRemainingSearches();
      final afterRec = await MonetizationService.getRemainingRecoveries();
      if (mounted) {
        setState(() {
          _remainingSearches = afterRem;
          _remainingRecoveries = afterRec;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _isEnglishMode
                  ? '✨ Thanks for viewing! +${MonetizationService.rewardRecoveryAmount} credits added — searching now ($afterRem left)'
                  : '✨ ご確認ありがとうございます！+${MonetizationService.rewardRecoveryAmount}回回復し、検索を実行します（1回消費・残り$afterRem回）',
            ),
          ),
        );
      }
      return retryOk;
    }
    return false;
  }

  /// 検索枠回復ボタンからPR案内を確認して検索回数を単独回復する（検索自体は消費しない）
  Future<void> _recoverSearchQuotaManually() async {
    if (!mounted) return;
    final rec = await MonetizationService.getRemainingRecoveries();
    if (!mounted) return;
    setState(() => _remainingRecoveries = rec);

    bool recovered = false;
    await showSearchQuotaExceededDialog(
      context,
      isStandaloneRecovery: true,
      isEnglish: _isEnglishMode,
      onRewardCompleted: () {
        recovered = true;
      },
      onOpenPremium: _openPremiumSheet,
      onOpenAffiliateUrl: _launchWebUrl,
      areaLabel: _activeAreaLabel,
      remainingRecoveries: rec,
    );
    if (!recovered) return;
    final newRem = await MonetizationService.grantRewardSearchBonus();
    final afterRec = await MonetizationService.getRemainingRecoveries();
    if (!mounted) return;
    setState(() {
      _remainingSearches = newRem;
      _remainingRecoveries = afterRec;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '✨ ご確認ありがとうございます！検索回数が +${MonetizationService.rewardRecoveryAmount}回 回復しました（残り$newRem回）',
        ),
      ),
    );
  }

  /// 通常検索（地域タブ＋フリーワード＋ジャンル）を実行する
  Future<void> _runAiSearch([
    String? presetQuery,
    SpotCategory? explicitCategory,
    String? overrideQuery,
  ]) async {
    if (!await _consumeSearchQuotaOrShowAd()) return;

    if (presetQuery != null) {
      _searchController.text = presetQuery;
      if (explicitCategory == null) {
        _selectedCategory = null;
      }
    }

    setState(() {
      _isSearchingAi = true;
      _lastSearchCenterLatLng =
          _isCurrentLocationSelected && _currentLocation != null
              ? LatLng(_currentLocation!.latitude, _currentLocation!.longitude)
              : null;
    });

    final currentFavs = List<OutingSpot>.from(_favoriteSpots);
    final targetCat = explicitCategory ?? _selectedCategory;
    final rawQuery = overrideQuery ??
        (_selectedCustomGenre != null && _searchController.text.trim().isEmpty
            ? _selectedCustomGenre!
            : _searchController.text);

    final result = await GeminiOutingService.searchWithAi(
      query: rawQuery,
      departureArea: _departureArea,
      currentSpots: _allSpots,
      userLat: _currentLocation?.latitude,
      userLng: _currentLocation?.longitude,
      targetCategory: targetCat,
      selectedRegion: _selectedRegion,
      targetDateRange: _targetDateRange,
      searchCenterLat:
          _isCurrentLocationSelected ? _currentLocation?.latitude : null,
      searchCenterLng:
          _isCurrentLocationSelected ? _currentLocation?.longitude : null,
      mapCenterLabel:
          _isCurrentLocationSelected ? _currentLocation?.label : null,
      searchRadiusKm: _searchRadiusKm,
      isEnglish: _isEnglishMode,
    );

    if (!mounted) return;
    _applySearchResultToState(result, currentFavs, keepAnchorSpot: false);
  }

  /// ドライブ地図（タブ2）で「この地図エリア周辺」の立ち寄りスポット（複数ジャンル同時選択可）を検索する
  Future<void> _runMapAreaSearch({
    SpotCategory? category,
    Set<SpotCategory>? categories,
    String? customQuery,
    OutingSpot? centerOnSpot,
  }) async {
    if (!await _consumeSearchQuotaOrShowAd()) return;

    final nextCategories = categories != null
        ? Set<SpotCategory>.from(categories)
        : (category != null
            ? <SpotCategory>{category}
            : Set<SpotCategory>.from(_mapAreaCategories));

    final targetCenter = centerOnSpot != null
        ? LatLng(centerOnSpot.latitude, centerOnSpot.longitude)
        : _mapCenterLatLng;

    final String? centerLabel = centerOnSpot != null
        ? '「${centerOnSpot.title}」周辺'
        : null;

    setState(() {
      _isSearchingAi = true;
      _mapAreaCategories = nextCategories;
      _selectedCategory = null; // 基準スポットも周辺スポットも両方地図に表示するためフィルタ解除
      _isMapListExpanded = true; // 検索結果リストを自動展開
      _lastSearchCenterLatLng = targetCenter;
      if (centerOnSpot != null) {
        _anchorSpot = centerOnSpot;
        _mapCenterLatLng = targetCenter;
      }
    });

    if (centerOnSpot != null && _mapController != null) {
      _mapController!.animateCamera(
        CameraUpdate.newLatLngZoom(
          targetCenter,
          _zoomForSearchRadiusKm(_searchRadiusKm),
        ),
      );
    }

    final currentFavs = List<OutingSpot>.from(_favoriteSpots);
    final queryText = customQuery ?? _mapSearchController.text.trim();

    final result = await GeminiOutingService.searchWithAi(
      query: queryText,
      departureArea: _departureArea,
      currentSpots: _allSpots,
      userLat: _currentLocation?.latitude,
      userLng: _currentLocation?.longitude,
      targetCategory: nextCategories.length == 1 ? nextCategories.first : null,
      targetCategories: nextCategories,
      selectedRegion: _selectedRegion,
      targetDateRange: _targetDateRange,
      searchCenterLat: targetCenter.latitude,
      searchCenterLng: targetCenter.longitude,
      mapCenterLabel: centerLabel,
      searchRadiusKm: _searchRadiusKm,
      isEnglish: _isEnglishMode,
    );

    if (!mounted) return;
    // ドライブ地図の検索バーから別エリア・遠方スポット（例：「厳美渓 だんご」「神奈川 ラーメン」）を検索した場合、
    // 元の地図中心（例：仙台）に留まらず検索結果のスポットへカメラを自動移動する
    final bool isRemoteKeywordSearch =
        GeminiOutingService.shouldMoveMapCameraForQuery(
      query: queryText,
      hasAnchorCenterSpot: centerOnSpot != null,
      currentCenterLat: targetCenter.latitude,
      currentCenterLng: targetCenter.longitude,
      firstSpotLat:
          result.spots.isNotEmpty ? result.spots.first.latitude : null,
      firstSpotLng:
          result.spots.isNotEmpty ? result.spots.first.longitude : null,
      searchRadiusKm: _searchRadiusKm,
    );
    if (isRemoteKeywordSearch) {
      setState(() {
        _anchorSpot = null;
        _lastSearchCenterLatLng = null;
      });
    }
    _applySearchResultToState(
      result,
      currentFavs,
      keepAnchorSpot: !isRemoteKeywordSearch,
    );

    if (mounted) {
      final label = nextCategories.isNotEmpty
          ? nextCategories.map((c) => c.label).join('・')
          : (queryText.isNotEmpty ? queryText : 'スポット');
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '🗺️ 周辺の【$label】が ${result.spots.length}件 見つかりました！下部リストやピンから確認・登録できます',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  /// 検索結果をStateに反映し、お気に入り状態や基準スポットを保持する
  void _applySearchResultToState(
    AiSearchResult result,
    List<OutingSpot> currentFavs, {
    required bool keepAnchorSpot,
  }) {
    setState(() {
      _isSearchingAi = false;
      _aiSummaryComment = result.aiSummaryComment;
      if (result.isLiveAi) {
        final favMap = {for (final f in currentFavs) f.id: f};
        final mergedSpots = <OutingSpot>[];
        final addedIds = <String>{};
        final searchResultIds = <String>{};

        // 地図周辺検索時は、基準となったイベント/スポットも先頭に残して地図上で比較できるようにする
        if (keepAnchorSpot && _anchorSpot != null) {
          final anchor = favMap.containsKey(_anchorSpot!.id)
              ? _anchorSpot!.copyWith(isFavorite: true)
              : _anchorSpot!;
          mergedSpots.add(anchor);
          addedIds.add(anchor.id);
          searchResultIds.add(anchor.id);
        }

        for (final s in result.spots) {
          if (addedIds.contains(s.id)) continue;
          addedIds.add(s.id);
          searchResultIds.add(s.id);
          if (favMap.containsKey(s.id)) {
            final old = favMap[s.id]!;
            mergedSpots.add(
              s.copyWith(
                isFavorite: true,
                pickedBy: old.pickedBy,
                coupleNote: old.coupleNote,
              ),
            );
          } else {
            mergedSpots.add(s);
          }
        }

        for (final fav in currentFavs) {
          if (!addedIds.contains(fav.id)) {
            mergedSpots.add(fav);
          }
        }

        _activeSearchResultIds = searchResultIds;
        _allSpots = mergedSpots;

        if (_currentLocation != null) {
          _recalculateSpotDistances(
            _currentLocation!.latitude,
            _currentLocation!.longitude,
          );
        }
      }
      if (_filteredSpots.isNotEmpty) {
        if (keepAnchorSpot && _filteredSpots.length > 1) {
          _selectedMapSpot = _filteredSpots[1];
        } else {
          _selectedMapSpot = _filteredSpots.first;
        }
        _scrollToSpotInList(_selectedMapSpot!);
      }
    });
    final target = _resolveCurrentMapTarget();
    _mapCenterLatLng = target;
    if (_mapController != null && !keepAnchorSpot) {
      final zoom = _lastSearchCenterLatLng != null
          ? _zoomForSearchRadiusKm(_searchRadiusKm)
          : 11.5;
      _mapController!.animateCamera(CameraUpdate.newLatLngZoom(target, zoom));
    }
  }

  /// ドライブ地図下部のスポット一覧カードを該当位置へスムーズに横スクロール
  void _scrollToSpotInList(OutingSpot spot) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_mapSpotListScrollController.hasClients) return;
      final spots = _filteredSpots;
      final index = spots.indexWhere((s) => s.id == spot.id);
      if (index != -1) {
        final targetOffset = index * 290.0;
        _mapSpotListScrollController.animateTo(
          targetOffset.clamp(
            0.0,
            _mapSpotListScrollController.position.maxScrollExtent,
          ),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  /// 地図下部カード選択時：カメラを該当スポットへ寄せてピンの吹き出し（InfoWindow）を開く
  void _focusSpotOnMap(OutingSpot spot) {
    setState(() => _selectedMapSpot = spot);
    final controller = _mapController;
    if (controller == null) return;
    controller.animateCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(spot.latitude, spot.longitude),
        14.0,
      ),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      try {
        await _mapController?.showMarkerInfoWindow(MarkerId(spot.id));
      } catch (_) {}
    });
  }

  /// 地図下部の横スクロールリストをボタン押下で一定量スライドする
  void _scrollMapSpotListBy(double delta) {
    if (!_mapSpotListScrollController.hasClients) return;
    final pos = _mapSpotListScrollController.position;
    final target = (pos.pixels + delta).clamp(0.0, pos.maxScrollExtent);
    _mapSpotListScrollController.animateTo(
      target,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  /// イベントやスポットを地図の中心に据えて、周辺の立ち寄り先（単一・複数ジャンル）を探すモードへ移行
  void _jumpToMapAndSearchNearby(
    OutingSpot baseSpot, [
    SpotCategory? initialNearbyCategory,
    Set<SpotCategory>? initialNearbyCategories,
  ]) {
    setState(() {
      _anchorSpot = baseSpot;
      _selectedMapSpot = baseSpot;
      _mapCenterLatLng = LatLng(baseSpot.latitude, baseSpot.longitude);
      _currentTabIndex = 1;
      _isMapListExpanded = true;
    });
    _mapController?.animateCamera(
      CameraUpdate.newLatLngZoom(
        LatLng(baseSpot.latitude, baseSpot.longitude),
        12.5,
      ),
    );
    final targetCats = initialNearbyCategories ??
        (initialNearbyCategory != null
            ? <SpotCategory>{initialNearbyCategory}
            : null);
    if (targetCats != null && targetCats.isNotEmpty) {
      _runMapAreaSearch(
        categories: targetCats,
        centerOnSpot: baseSpot,
      );
    }
  }

  /// ドライブ地図の周辺ジャンル絞り込みをOFF（クリア）に戻す
  void _clearMapAreaCategory() {
    setState(() {
      _mapAreaCategories = {};
      _anchorSpot = null;
      _activeSearchResultIds = null;
    });
    _runAiSearch(null, _selectedCategory);
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('🔄 周辺ジャンルの絞り込みをOFF（クリア）にしました'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  /// この端末の使用者を設定して保存する
  Future<void> _setMyRole(PartnerPick role) async {
    setState(() {
      _myRole = role;
    });
    await CoupleSyncService.saveMyRole(role);
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '📱 このスマホを「${role.icon} ${role.label}」に設定しました！共有時の候補が自動で識別されます',
        ),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  /// お気に入りをクラウドとマージ・同期し、最新状態をUIへ反映する共通ヘルパー
  Future<void> _pushAndSyncFavorites() async {
    final synced = await CoupleSyncService.pushToCloud(
      roomCode: _coupleRoomCode,
      favorites: _favoriteSpots,
    );
    final lastSync = await CoupleSyncService.getLastSyncLabel();
    if (!mounted) return;
    setState(() {
      _applySyncedFavoritesToSpots(synced, replaceMissingWithFalse: true);
      _syncStatusLabel = lastSync;
    });
  }

  /// お気に入りON/OFF切り替え（ワンタップで行きたいリストへ保存、共有時は自動識別）
  Future<void> _toggleFavorite(OutingSpot target) async {
    if (MonetizationService.enablePremiumSubscription &&
        !target.isFavorite &&
        !_isPremium &&
        _favoriteSpots.length >= MonetizationService.freeMaxFavorites) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('❤️ お気に入り保存上限'),
          content: const Text(
            'フリープランではお気に入り＆スタンプ帳は${MonetizationService.freeMaxFavorites}件まで保存できます。\n\nファミリープレミアムなら無制限に保存できます！',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('閉じる'),
            ),
            FilledButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                _openPremiumSheet();
              },
              child: const Text('プレミアムを見る'),
            ),
          ],
        ),
      );
      return;
    }

    final effectiveMyPick = _coupleRoomCode.isEmpty
        ? PartnerPick.me
        : (_myRole == PartnerPick.me ? PartnerPick.husband : _myRole);

    bool upgradedToBoth = false;
    bool downgradedToPartner = false;
    PartnerPick? remainingPartnerPick;
    bool wasRemovedCompletely = false;
    setState(() {
      _allSpots = _allSpots.map((spot) {
        if (spot.id != target.id) return spot;
        if (!spot.isFavorite) {
          return spot.copyWith(
            isFavorite: true,
            pickedBy: effectiveMyPick,
          );
        } else if (_coupleRoomCode.isNotEmpty &&
            spot.pickedBy != null &&
            spot.pickedBy != effectiveMyPick &&
            spot.pickedBy != PartnerPick.both &&
            spot.pickedBy != PartnerPick.me) {
          // 相手が付けていたスポットに自分もハートを押したら「✨ 一緒に行きたい！」に昇格
          upgradedToBoth = true;
          return spot.copyWith(
            isFavorite: true,
            pickedBy: PartnerPick.both,
          );
        } else if (_coupleRoomCode.isNotEmpty &&
            spot.pickedBy == PartnerPick.both) {
          // 「一緒に行きたい！」状態から自分のハートを外す場合は、相手の候補まで消さないよう相手分だけ残す
          downgradedToPartner = true;
          remainingPartnerPick = effectiveMyPick == PartnerPick.husband
              ? PartnerPick.wife
              : PartnerPick.husband;
          return spot.copyWith(
            isFavorite: true,
            pickedBy: remainingPartnerPick,
          );
        } else {
          wasRemovedCompletely = true;
          return spot.copyWith(
            isFavorite: false,
            coupleNote: '',
          );
        }
      }).toList();
      if (_selectedMapSpot?.id == target.id) {
        _selectedMapSpot = _allSpots.firstWhere((s) => s.id == target.id);
      }
      if (_anchorSpot?.id == target.id) {
        _anchorSpot = _allSpots.firstWhere((s) => s.id == target.id);
      }
    });

    if (wasRemovedCompletely) {
      await CoupleSyncService.recordSpotDeletion(target.id);
    } else {
      await CoupleSyncService.recordSpotChange(target.id);
    }

    await _pushAndSyncFavorites();

    final updated = _allSpots.firstWhere(
      (s) => s.id == target.id,
      orElse: () => target,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    final pickBadge = updated.pickedBy ?? effectiveMyPick;
    final String msg;
    if (upgradedToBoth) {
      msg = '✨ 「${updated.title}」が『一緒に行きたい！』になりました！';
    } else if (downgradedToPartner && remainingPartnerPick != null) {
      msg =
          '自分の行きたいを解除しました（${remainingPartnerPick!.icon} ${remainingPartnerPick!.label} として残ります）';
    } else if (updated.isFavorite) {
      msg = _coupleRoomCode.isEmpty
          ? '❤️ 「${updated.title}」を行きたいリストに追加しました！'
          : '❤️ 「${updated.title}」を【${pickBadge.icon} ${pickBadge.label}】として追加しました！';
    } else {
      msg = '「${updated.title}」を行きたいリストから外しました';
    }

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        duration: const Duration(seconds: 2),
      ),
    );

    // お気に入り変更に伴い好みを再分析
    _fetchCoupleAiInsight();
  }

  /// お気に入り画面の削除ボタンからスポットを完全に外す
  Future<void> _removeFavoriteCompletely(OutingSpot target) async {
    setState(() {
      _allSpots = _allSpots.map((spot) {
        if (spot.id != target.id) return spot;
        return spot.copyWith(
          isFavorite: false,
          coupleNote: '',
        );
      }).toList();
    });
    await CoupleSyncService.recordSpotDeletion(target.id);
    await _pushAndSyncFavorites();
    if (!mounted) return;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('「${target.title}」を行きたいリストから削除しました'),
        duration: const Duration(seconds: 2),
      ),
    );
    _fetchCoupleAiInsight();
  }

  /// お気に入りステータスやメモを更新する
  Future<void> _updateFavoriteDetail(
      OutingSpot target, PartnerPick pickedBy, String note) async {
    setState(() {
      _allSpots = _allSpots.map((spot) {
        if (spot.id != target.id) return spot;
        return spot.copyWith(
          isFavorite: true,
          pickedBy: pickedBy,
          coupleNote: note,
        );
      }).toList();
    });

    await CoupleSyncService.recordSpotChange(target.id);
    await _pushAndSyncFavorites();

    // メモや担当者更新に伴い好みを再分析
    _fetchCoupleAiInsight();
  }

  /// 💮 行ったよ！思い出スタンプを更新してクラウドへ保存する（案C）
  Future<void> _updateVisitedSpot(OutingSpot updated) async {
    setState(() {
      _allSpots = _allSpots.map((spot) {
        if (spot.id != updated.id) return spot;
        return updated.copyWith(
          isFavorite: true,
          pickedBy: updated.pickedBy ??
              (_coupleRoomCode.isEmpty ? PartnerPick.me : PartnerPick.both),
        );
      }).toList();
    });

    await CoupleSyncService.recordSpotChange(updated.id);
    await _pushAndSyncFavorites();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            updated.isVisited
                ? '💮「${updated.title}」に『行ったよ！』スタンプを押しました！'
                : '「${updated.title}」のスタンプを解除しました',
          ),
        ),
      );
    }
    _fetchCoupleAiInsight();
  }

  /// 旅のしおりリストを更新してクラウド同期する（案A）
  Future<void> _updateTripPlans(List<TripPlan> updatedTrips) async {
    setState(() {
      _tripPlans = updatedTrips;
      if (_selectedTripIndex >= _tripPlans.length) {
        _selectedTripIndex = (_tripPlans.length - 1).clamp(0, 99);
      }
    });
    await CoupleSyncService.pushTripsToCloud(
      roomCode: _coupleRoomCode,
      trips: updatedTrips,
    );
  }

  /// 選んだスポットを軸に「1日ドライブコースしおり」を自動作成してしおりタブを開く（案A）
  void _createDayDrivePlanFromSpot(OutingSpot spot) {
    final plan = GeminiOutingService.buildDayDrivePlanFromSpot(
      mainSpot: spot,
      regionalSpots: _allSpots,
      isEnglish: _isEnglishMode,
    );
    final updated = List<TripPlan>.from(_tripPlans)..insert(0, plan);
    _updateTripPlans(updated);
    setState(() {
      _selectedTripIndex = 0;
      _currentTabIndex = 3;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isEnglishMode
              ? '📍 Created a 1-day plan for "${spot.title}"!'
              : '🚗「${spot.title}」の1日ドライブコースしおりを作成しました！自由に編集できます',
        ),
      ),
    );
  }

  /// 現在の旅のしおりにスポットを1件追加する（案A）
  void _addSpotToCurrentTripPlan(OutingSpot spot) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final current = _tripPlans.isNotEmpty
        ? _tripPlans[_selectedTripIndex.clamp(0, _tripPlans.length - 1)]
        : TripPlan(
            id: 'trip_$nowMs',
            title: _isEnglishMode
                ? '📍 ${spot.title} Trip Plan'
                : '🚗 ${spot.title}のお出かけしおり',
            subtitle: _isEnglishMode ? 'Created from a saved spot' : '気になるスポットから作成',
            totalDays: 1,
            items: const [],
            updatedAtMs: nowMs,
          );
    final newItem = TripScheduleItem(
      id: 'spot_${nowMs}_${spot.id}',
      dayNumber: 1,
      timeText: '11:00',
      title: spot.title,
      type: spot.category == SpotCategory.dining ||
              spot.category == SpotCategory.gourmet
          ? TripItemType.food
          : spot.category == SpotCategory.onsen
              ? TripItemType.hotel
              : TripItemType.sightseeing,
      location: spot.address,
      memo: spot.subtitle,
      url: spot.url,
    );
    final updatedPlan = current.copyWith(
      items: [...current.items, newItem],
    );
    final list = List<TripPlan>.from(_tripPlans);
    if (list.isEmpty) {
      list.add(updatedPlan);
    } else {
      list[_selectedTripIndex.clamp(0, list.length - 1)] = updatedPlan;
    }
    _updateTripPlans(list);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          _isEnglishMode
              ? '📒 Added "${spot.title}" to "${current.title}"!'
              : '📒「${current.title}」に「${spot.title}」を追加しました！',
        ),
        action: SnackBarAction(
          label: _isEnglishMode ? 'View Plan' : 'しおりを見る',
          onPressed: () => setState(() => _currentTabIndex = 3),
        ),
      ),
    );
  }

  /// 🎰 迷ったときの「週末どこ行く？おみくじルーレット」ダイアログ（案D）
  void _showExploreRouletteDialog(BuildContext context) {
    final pool = _filteredSpots.isNotEmpty ? _filteredSpots : _allSpots;
    if (pool.isEmpty) return;
    final rng = Random();
    OutingSpot picked = pool[rng.nextInt(pool.length)];

    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Row(
                children: [
                  const Text('🎰 ', style: TextStyle(fontSize: 24)),
                  Expanded(
                    child: Text(
                      _isEnglishMode
                          ? 'Odekake Japan Random Pick'
                          : 'おでかけナビ おみくじルーレット',
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _isEnglishMode
                        ? 'Randomly picked from ${pool.length} matching spots:'
                        : '現在の候補（${pool.length}件）から抽選されたおすすめスポットは…',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.orange.shade50,
                          Colors.amber.shade100,
                        ],
                      ),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.orange.shade300),
                    ),
                    child: Column(
                      children: [
                        Text(
                          picked.category.localizedIcon(isEnglish: _isEnglishMode),
                          style: const TextStyle(fontSize: 38),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          picked.title,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          picked.subtitle,
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _isEnglishMode
                              ? '🚃 ${picked.transitOrWalkLabel} ｜ 📍 ${picked.address}'
                              : '🚗 ${picked.driveTimeLabel} ｜ 📍 ${picked.address}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              actions: [
                OutlinedButton.icon(
                  onPressed: () {
                    setDialogState(() {
                      picked = pool[rng.nextInt(pool.length)];
                    });
                  },
                  icon: const Icon(Icons.refresh, size: 18),
                  label: Text(_isEnglishMode ? 'Spin Again!' : 'もう一度回す！'),
                ),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    _showSpotDetailSheet(this.context, picked);
                  },
                  icon: const Icon(Icons.celebration, size: 18),
                  label: Text(_isEnglishMode ? 'View Details' : 'ここを詳しく見る'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// 🌲 スポット単体の TimeTree ＆ Googleカレンダー連携シート（案E）
  void _showSpotCalendarAndTimeTreeSheet(
    BuildContext context,
    OutingSpot spot,
  ) {
    DateTime selectedDate = _targetDateRange.start;

    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final dateStr =
                '${selectedDate.year}/${selectedDate.month}/${selectedDate.day}';
            return Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isEnglishMode
                        ? '📅 Add "${spot.title}" to Calendar'
                        : '🌲「${spot.title}」をTimeTree・カレンダーへ登録',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(Icons.calendar_today, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        _isEnglishMode
                            ? 'Trip Date: $dateStr'
                            : 'お出かけ予定日: $dateStr',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: selectedDate,
                            firstDate: DateTime.now()
                                .subtract(const Duration(days: 7)),
                            lastDate:
                                DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setSheetState(() => selectedDate = picked);
                          }
                        },
                        child: Text(_isEnglishMode ? 'Change Date' : '日付変更'),
                      ),
                    ],
                  ),
                  const Divider(),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE8F5E9),
                      child: Text('📋', style: TextStyle(fontSize: 20)),
                    ),
                    title: Text(
                      _isEnglishMode
                          ? '1. Copy spot note for sharing'
                          : '① TimeTree用に予定メモをコピー',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: Text(
                      _isEnglishMode
                          ? 'Copies place name, address, hours, and link ready to paste.'
                          : '場所・所要時間・駐車場・URLを綺麗にコピーし、TimeTreeにそのままペーストできます',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(
                            text: spot.toTimeTreeCopyText(
                              isEnglish: _isEnglishMode,
                            ),
                          ),
                        );
                        Navigator.of(sheetCtx).pop();
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text(
                              _isEnglishMode
                                  ? '📋 Spot details copied!'
                                  : '🌲 TimeTree用にコピーしました！TimeTreeアプリにそのまま貼り付けできます',
                            ),
                          ),
                        );
                      },
                      child: Text(_isEnglishMode ? 'Copy' : 'コピー'),
                    ),
                  ),
                  const SizedBox(height: 6),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE3F2FD),
                      child: Text('📅', style: TextStyle(fontSize: 20)),
                    ),
                    title: Text(
                      _isEnglishMode
                          ? '2. Add to Google Calendar'
                          : '② Googleカレンダーに登録（TimeTree連携対応）',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: Text(
                      _isEnglishMode
                          ? 'Opens Google Calendar with this spot pre-filled for your selected date.'
                          : 'TimeTreeの「OSカレンダーを表示」をONにしていれば、登録するとTimeTreeにも自動表示されます！',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: FilledButton(
                      onPressed: () {
                        final calUrl = spot.toGoogleCalendarUrl(
                          selectedDate,
                          isEnglish: _isEnglishMode,
                        );
                        Navigator.of(sheetCtx).pop();
                        _launchWebUrl(calUrl);
                      },
                      child: Text(_isEnglishMode ? 'Add' : '登録する'),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// 💮 ホーム・詳細シートからワンタップで「行ったよ！」スタンプを押すダイアログ（共通ダイアログ呼出）
  void _showQuickVisitedDialog(BuildContext context, OutingSpot spot) {
    showVisitedStampEditorDialog(
      context: context,
      spot: spot,
      isEnglish: _isEnglishMode,
      onSave: _updateVisitedSpot,
    );
  }

  /// 外部Googleマップアプリを起動してナビを開始する
  /// JP / EN モードに応じてブラウザタブ・タスク一覧のアプリタイトルを更新する
  void _syncAppTitle(bool isEnglish) {
    try {
      SystemChrome.setApplicationSwitcherDescription(
        ApplicationSwitcherDescription(
          label: isEnglish ? 'Odekake Japan' : 'おでかけナビ',
        ),
      );
    } catch (_) {}
  }

  /// 初期表示モード（JP / EN）を読み込み、訪日客モード時は東京デフォルト等を適用する
  Future<void> _initDisplayMode() async {
    final mode = await AppLocaleService.loadInitialMode();
    if (!mounted) return;
    final nextEnglish = mode == AppDisplayMode.inboundEnglish;
    _syncAppTitle(nextEnglish);
    setState(() {
      _isEnglishMode = nextEnglish;
      if (nextEnglish && _currentLocation == null) {
        _isCurrentLocationSelected = false;
        _selectedRegion = TohokuRegion.tokyo;
        _mapCenterLatLng = LatLng(
          TohokuRegion.tokyo.centerLat,
          TohokuRegion.tokyo.centerLng,
        );
        _aiSummaryComment =
            '🗺️ [Tokyo] Explore top food, shopping, nightlife & hidden gems in Japan.';
      }
    });
  }

  /// ヘッダーの JP / EN ボタンで表示モードを切り替えて保存・即時再取得する
  Future<void> _toggleLanguageMode() async {
    final nextEnglish = !_isEnglishMode;
    await AppLocaleService.saveMode(
      nextEnglish ? AppDisplayMode.inboundEnglish : AppDisplayMode.japanese,
    );
    if (!mounted) return;
    _syncAppTitle(nextEnglish);
    setState(() {
      _isEnglishMode = nextEnglish;
      _selectedCategory = null;
      _selectedCustomGenre = null;
      _mapAreaCategories.clear();
      if (nextEnglish && _currentLocation == null) {
        _isCurrentLocationSelected = false;
        _selectedRegion = TohokuRegion.tokyo;
        _aiSummaryComment =
            '🗺️ [Tokyo] Explore top food, shopping, nightlife & hidden gems in Japan.';
      } else if (nextEnglish) {
        _aiSummaryComment =
            '🗺️ [$_activeAreaLabel] Exploring top spots in English...';
      } else {
        _aiSummaryComment =
            '🗺️ 【$_activeAreaLabel】Googleマップ＆AIによる厳選お出かけスポットを表示しています！';
      }
    });
    if (!mounted) return;
    // テスト環境ではネットワーク呼び出しを行わない
    final isTestBinding =
        WidgetsBinding.instance.runtimeType.toString().contains('Test');
    if (!isTestBinding) {
      await _runAiSearch();
    }
  }

  Future<void> _launchGoogleMaps(OutingSpot spot) async {
    final targetUrl =
        _isEnglishMode ? spot.googleMapsTransitUrl : spot.googleMapsUrl;
    final uri = Uri.parse(targetUrl);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      await Clipboard.setData(ClipboardData(text: targetUrl));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            _isEnglishMode
                ? '🗺️ Google Maps link copied!'
                : '🗺️ GoogleマップのURLをコピーしました！',
          ),
        ),
      );
    }
  }

  /// 公式Webサイトまたは元記事リンクを外部ブラウザで開く
  Future<void> _launchWebUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('🌐 リンクのURLをコピーしました！')),
      );
    }
  }

  /// ボトムナビのメインタブ（0:AI検索, 1:ドライブ地図, 2:夫婦の行きたい！, 3:旅のしおり）を切り替える
  void _selectBottomTab(int index) {
    final target = index.clamp(0, 3);
    if (target == _currentTabIndex) return;
    setState(() => _currentTabIndex = target);
    if (target == 1 && _mapController != null) {
      final mapTarget = _resolveCurrentMapTarget();
      _mapCenterLatLng = mapTarget;
      _mapController!.animateCamera(
        CameraUpdate.newLatLng(mapTarget),
      );
    } else if (target == 2 || target == 3) {
      _triggerCloudSync();
    }
  }

  /// 左右スワイプでメインタブ（AI提案・検索 ⇄ ドライブ地図 ⇄ 夫婦の行きたい！ ⇄ 旅のしおり）を移動する
  void _handleHorizontalTabSwipe(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0.0;
    if (velocity.abs() < 260) return;
    if (velocity < 0 && _currentTabIndex < 3) {
      // 左へスワイプ ➔ 次のタブへ
      _selectBottomTab(_currentTabIndex + 1);
    } else if (velocity > 0 && _currentTabIndex > 0) {
      // 右へスワイプ ➔ 前のタブへ
      _selectBottomTab(_currentTabIndex - 1);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 62,
        backgroundColor: colorScheme.surface,
        surfaceTintColor: colorScheme.surfaceTint,
        title: Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(11),
              child: Image.asset(
                'assets/images/app_icon.png',
                width: 42,
                height: 42,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) =>
                    const Text('🚗 ', style: TextStyle(fontSize: 26)),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    _isEnglishMode ? 'Odekake Japan' : 'おでかけナビ',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    _isEnglishMode
                        ? 'Area: ${_isCurrentLocationSelected ? "Nearby (${_currentLocation?.localizedLabel(isEnglish: true) ?? _selectedRegion.englishLabel})" : _selectedRegion.englishLabel}'
                        : 'エリア: ${_isCurrentLocationSelected ? "現在地（${_currentLocation?.label ?? _selectedRegion.label}）" : _selectedRegion.label}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 2),
            child: Tooltip(
              message: _isEnglishMode
                  ? 'Switch to Japanese (おでかけナビ)'
                  : 'Switch to English (Odekake Japan)',
              child: SafeActionChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  _isEnglishMode ? 'JP' : 'EN',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                onPressed: _toggleLanguageMode,
              ),
            ),
          ),
          // 共有ルーム参加時のみメンバー（A / B）ワンタップ切替バッジを表示
          if (_coupleRoomCode.isNotEmpty)
            Builder(
              builder: (context) {
                final isMemberB = _myRole == PartnerPick.wife;
                final currentPick =
                    isMemberB ? PartnerPick.wife : PartnerPick.husband;
                return Padding(
                  padding: const EdgeInsets.only(right: 2),
                  child: Tooltip(
                    message: 'タップで共有メンバー（A / B）を切替',
                    child: SafeActionChip(
                      visualDensity: VisualDensity.compact,
                      avatar: Text(
                        currentPick.icon,
                        style: const TextStyle(fontSize: 13),
                      ),
                      label: Text(
                        isMemberB ? 'B' : 'A',
                        style: const TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      onPressed: () {
                        _setMyRole(
                          isMemberB ? PartnerPick.husband : PartnerPick.wife,
                        );
                      },
                    ),
                  ),
                );
              },
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _isEnglishMode
                ? (MonetizationService.enablePremiumSubscription
                    ? '👑 Plan & Ads'
                    : 'ℹ️ App Info & Terms')
                : (MonetizationService.enablePremiumSubscription
                    ? '👑 プラン・広告設定'
                    : 'ℹ️ アプリ情報・規約'),
            onPressed: _openPremiumSheet,
            icon: Icon(
              MonetizationService.enablePremiumSubscription
                  ? (_isPremium
                      ? Icons.workspace_premium
                      : Icons.workspace_premium_outlined)
                  : Icons.info_outline,
              color:
                  (MonetizationService.enablePremiumSubscription && _isPremium)
                      ? Colors.amber.shade800
                      : null,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _isEnglishMode ? '🎒 Packing Checklist' : '🎒 持ち物チェック',
            onPressed: () => _showPackingListSheet(context),
            icon: const Icon(Icons.backpack_outlined),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: _isEnglishMode ? 'Set Starting Area' : '出発エリアの設定',
            onPressed: () => _showDepartureAreaDialog(context),
            icon: const Icon(Icons.edit_location_alt_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: IndexedStack(
              index: _currentTabIndex,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragEnd: _handleHorizontalTabSwipe,
                  child: _buildExploreTab(context),
                ),
                _buildGoogleMapTab(context),
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragEnd: _handleHorizontalTabSwipe,
                  child: FavoritesScreen(
                    favoriteSpots: _favoriteSpots,
                    coupleRoomCode: _coupleRoomCode,
                    syncStatusLabel: _displaySyncStatusLabel,
                    myRole: _myRole,
                    onChangeMyRole: _setMyRole,
                    onTriggerSync: _triggerCloudSync,
                    onRoomCodeChanged: (code) async {
                      setState(() => _coupleRoomCode = code);
                      await CoupleSyncService.saveRoomCode(code);
                      _triggerCloudSync();
                    },
                    onUpdateFavorite: _updateFavoriteDetail,
                    onUpdateVisitedSpot: _updateVisitedSpot,
                    onRemoveFavorite: _removeFavoriteCompletely,
                    onOpenSpotDetail: (spot) =>
                        _showSpotDetailSheet(context, spot),
                    isPremium: _isPremium,
                    onOpenPremium: _openPremiumSheet,
                    isEnglish: _isEnglishMode,
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragEnd: _handleHorizontalTabSwipe,
                  child: TripPlannerScreen(
                    tripPlans: _tripPlans,
                    selectedTripIndex: _selectedTripIndex,
                    onSelectTrip: (idx) =>
                        setState(() => _selectedTripIndex = idx),
                    onUpdateTrips: _updateTripPlans,
                    coupleRoomCode: _coupleRoomCode,
                    onTriggerSync: _triggerCloudSync,
                    isPremium: _isPremium,
                    onOpenPremium: _openPremiumSheet,
                    isEnglish: _isEnglishMode,
                  ),
                ),
              ],
            ),
          ),
          if (!_isPremium)
            AdBannerBar(
              onOpenPremium: _openPremiumSheet,
              onOpenAffiliateUrl: _launchWebUrl,
              isEnglish: _isEnglishMode,
            ),
        ],
      ),
      floatingActionButton: (_currentTabIndex == 0 && _showBackToTop)
          ? FloatingActionButton.small(
              tooltip: _isEnglishMode ? 'Back to top' : 'トップに戻る',
              backgroundColor: colorScheme.primaryContainer,
              foregroundColor: colorScheme.onPrimaryContainer,
              onPressed: () {
                _exploreScrollController.animateTo(
                  0,
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOutCubic,
                );
              },
              child: const Icon(Icons.arrow_upward),
            )
          : null,
      bottomNavigationBar: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragEnd: _handleHorizontalTabSwipe,
        child: NavigationBar(
          selectedIndex: _currentTabIndex,
          onDestinationSelected: _selectBottomTab,
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.explore_outlined),
            selectedIcon: const Icon(Icons.explore),
            label: _isEnglishMode ? 'Explore' : 'AI提案・検索',
          ),
          NavigationDestination(
            icon: const Icon(Icons.map_outlined),
            selectedIcon: const Icon(Icons.map),
            label: _isEnglishMode ? 'Map' : 'ドライブ地図',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _favoriteSpots.isNotEmpty,
              label: Text('${_favoriteSpots.length}'),
              child: const Icon(Icons.favorite_outline),
            ),
            selectedIcon: Badge(
              isLabelVisible: _favoriteSpots.isNotEmpty,
              label: Text('${_favoriteSpots.length}'),
              child: const Icon(Icons.favorite),
            ),
            label: _isEnglishMode ? 'Saved' : '行きたいリスト',
          ),
          NavigationDestination(
            icon: Badge(
              isLabelVisible: _tripPlans.isNotEmpty,
              label: Text('${_tripPlans.length}'),
              child: const Icon(Icons.event_note_outlined),
            ),
            selectedIcon: Badge(
              isLabelVisible: _tripPlans.isNotEmpty,
              label: Text('${_tripPlans.length}'),
              child: const Icon(Icons.event_note),
            ),
            label: _isEnglishMode ? 'Trip Plan' : '旅のしおり',
          ),
        ],
      ),
    ),
  );
}

  /// 狭いスマホ画面でも見切れない検索残り回数＆ワンタップ回復バー
  Widget _buildSearchQuotaBar(ColorScheme colorScheme) {
    final isZero = _remainingSearches <= 0;
    final canRecover = _remainingRecoveries > 0;
    final buttonLabel = canRecover
        ? (isZero
            ? '✨ PRで+${MonetizationService.rewardRecoveryAmount}回回復'
            : '✨ +${MonetizationService.rewardRecoveryAmount}回回復')
        : (isZero ? '📅 明日リセット' : '本日回復済み');
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: isZero ? Colors.orange.shade50 : colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: isZero ? Colors.orange.shade300 : colorScheme.outlineVariant,
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              _isEnglishMode
                  ? '🔍 $_remainingSearches free searches left today'
                  : '🔍 本日の検索 残り$_remainingSearches回',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.bold,
                color: isZero
                    ? Colors.deepOrange.shade800
                    : colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Material(
            color: isZero
                ? Colors.deepOrange.shade600
                : colorScheme.secondaryContainer,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              onTap: _recoverSearchQuotaManually,
              borderRadius: BorderRadius.circular(20),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Text(
                  _isEnglishMode
                      ? '🎬 +${MonetizationService.rewardRecoveryAmount} Refill'
                      : buttonLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.bold,
                    color: isZero
                        ? Colors.white
                        : colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// タブ1：東北6県タブ・Google検索ベース・天気予報・ジャンル別スポット検索画面
  Widget _buildExploreTab(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final spots = _filteredSpots;
    final showInFeedAds = !_isPremium && spots.isNotEmpty;
    final listItemCount =
        showInFeedAds ? spots.length + (spots.length ~/ 3) : spots.length;

    return CustomScrollView(
      controller: _exploreScrollController,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!(MonetizationService.enablePremiumSubscription &&
                    _isPremium))
                  _buildSearchQuotaBar(colorScheme),
                // 1. フリーワード検索ボックス（目的地＋下のジャンルボタンで周辺検索も可能）
                TextField(
                  controller: _searchController,
                  onChanged: (_) => setState(() {}),
                  onSubmitted: (_) => _runAiSearch(),
                  decoration: InputDecoration(
                    hintText: _isEnglishMode
                        ? 'Search ramen, Shibuya, Kyoto, Halal...'
                        : '目的地・キーワード（例：東京駅、みなとみらい）＋下のボタンで周辺検索！',
                    prefixIcon:
                        Icon(Icons.auto_awesome, color: colorScheme.primary),
                    suffixIcon: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_searchController.text.isNotEmpty)
                          IconButton(
                            tooltip: _isEnglishMode ? 'Clear' : 'クリア',
                            onPressed: () {
                              _searchController.clear();
                              setState(() {});
                            },
                            icon: const Icon(Icons.clear, size: 20),
                          ),
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilledButton(
                            onPressed:
                                _isSearchingAi ? null : () => _runAiSearch(),
                            style: FilledButton.styleFrom(
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 14),
                              minimumSize: const Size(60, 38),
                            ),
                            child: Text(_isEnglishMode ? 'Search' : '検索'),
                          ),
                        ),
                      ],
                    ),
                    filled: true,
                    fillColor: colorScheme.surfaceContainerLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 8),

                // 2. 現在地 ＋ カスタム地域タブ（＋右端に地域変更ボタン）
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      const Icon(Icons.place_outlined, size: 17),
                      const SizedBox(width: 4),
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: SafeChoiceChip(
                          avatar: _isLocating
                              ? const SizedBox(
                                  width: 13,
                                  height: 13,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  Icons.my_location,
                                  size: 15,
                                  color: _isCurrentLocationSelected
                                      ? colorScheme.primary
                                      : colorScheme.onSurfaceVariant,
                                ),
                          label: Text(
                            _isEnglishMode ? 'Nearby' : '現在地',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: _isCurrentLocationSelected
                                  ? FontWeight.bold
                                  : FontWeight.w500,
                            ),
                          ),
                          selected: _isCurrentLocationSelected,
                          selectedColor: colorScheme.primaryContainer,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) => _selectCurrentLocationAndSearch(),
                        ),
                      ),
                      ..._activeVisibleRegions.map((region) {
                        final isSelected =
                            !_isCurrentLocationSelected &&
                            _selectedRegion == region;
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: SafeChoiceChip(
                            avatar: Text(
                              region.icon,
                              style: const TextStyle(fontSize: 13),
                            ),
                            label: Text(
                              region.localizedLabel(isEnglish: _isEnglishMode),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w500,
                              ),
                            ),
                            selected: isSelected,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => _selectRegionAndSearch(region),
                          ),
                        );
                      }),
                      Padding(
                        padding: const EdgeInsets.only(left: 2),
                        child: SafeActionChip(
                          avatar: const Icon(Icons.tune, size: 15),
                          label: Text(
                            _isEnglishMode ? 'Edit Areas' : '地域変更',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          backgroundColor: colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.6),
                          visualDensity: VisualDensity.compact,
                          onPressed: _showCustomizeRegionsSheet,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 6),

                // 3. その地域の週末天気予報バナー
                if (_currentRegionWeather != null)
                  _buildRegionWeatherCard(context, _currentRegionWeather!),

                const SizedBox(height: 6),

                // 4. メインジャンル検索チップ（初期は5大ジャンル＋自由追加・ON/OFF切替対応）
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ..._activeVisibleCategories.map((cat) {
                        final isSelected = _selectedCustomGenre == null &&
                            _selectedCategory == cat;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: SafeChoiceChip(
                            avatar: Text(
                              cat.localizedIcon(isEnglish: _isEnglishMode),
                              style: const TextStyle(fontSize: 15),
                            ),
                            label: Text(
                              cat.localizedLabel(isEnglish: _isEnglishMode),
                              style: TextStyle(
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: colorScheme.primaryContainer,
                            onSelected: (_) {
                              if (isSelected) {
                                _selectGenreAndSearch(null);
                              } else {
                                _selectGenreAndSearch(cat);
                              }
                            },
                          ),
                        );
                      }),
                      ..._customUserGenres.map((genre) {
                        final isSelected = _selectedCustomGenre == genre;
                        return Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: SafeChoiceChip(
                            avatar: const Text('✨',
                                style: TextStyle(fontSize: 14)),
                            label: Text(
                              genre,
                              style: TextStyle(
                                fontWeight: isSelected
                                    ? FontWeight.bold
                                    : FontWeight.w600,
                                fontSize: 13,
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: colorScheme.primaryContainer,
                            onSelected: (_) =>
                                _selectCustomGenreAndSearch(genre),
                          ),
                        );
                      }),
                      SafeChoiceChip(
                        label: Text(
                          _isEnglishMode ? 'All' : 'すべて',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                        selected: _selectedCategory == null &&
                            _selectedCustomGenre == null &&
                            _selectedTag == null,
                        onSelected: (_) => _selectGenreAndSearch(null),
                      ),
                      const SizedBox(width: 6),
                      if (!_isEnglishMode)
                        SafeActionChip(
                          avatar: const Icon(Icons.add_circle_outline, size: 15),
                          label: const Text(
                            'ジャンル追加',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          backgroundColor: colorScheme.surfaceContainerHighest
                              .withValues(alpha: 0.6),
                          visualDensity: VisualDensity.compact,
                          onPressed: _showCustomizeGenresSheet,
                        ),
                    ],
                  ),
                ),
                if (_isEnglishMode) ...[
                  const SizedBox(height: 6),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: _inboundQuickKeywords.map((kw) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: SafeActionChip(
                            label: Text(
                              kw,
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            visualDensity: VisualDensity.compact,
                            backgroundColor: colorScheme.secondaryContainer
                                .withValues(alpha: 0.55),
                            onPressed: _isSearchingAi
                                ? null
                                : () {
                                    _searchController.text = kw;
                                    _runAiSearch();
                                  },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ],
                const SizedBox(height: 6),

                // 5. 検索範囲 ＆ Google検索ショートカット ＆ 天候・駐車場・入場料フィルタ
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      if (_isCurrentLocationSelected) ...[
                        SafeActionChip(
                          avatar: Icon(
                            Icons.radar,
                            size: 16,
                            color: colorScheme.primary,
                          ),
                          label: Text(
                            _isEnglishMode
                                ? '📏 Radius: ${_searchRadiusKm}km'
                                : '📏 範囲: ${_searchRadiusKm}km',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: colorScheme.primary,
                            ),
                          ),
                          visualDensity: VisualDensity.compact,
                          backgroundColor:
                              colorScheme.primaryContainer.withValues(alpha: 0.45),
                          onPressed: _isSearchingAi
                              ? null
                              : () => _showSearchRadiusSelectorSheet(
                                    context,
                                    isFromMap: false,
                                  ),
                        ),
                        const SizedBox(width: 6),
                      ],
                      SafeActionChip(
                        avatar: Icon(
                          Icons.travel_explore,
                          size: 16,
                          color: colorScheme.primary,
                        ),
                        label: Text(
                          _isEnglishMode
                              ? 'Events in $_activeAreaLabel'
                              : 'Googleで$_activeAreaLabelのイベント検索',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.primary,
                          ),
                        ),
                        visualDensity: VisualDensity.compact,
                        backgroundColor:
                            colorScheme.primaryContainer.withValues(alpha: 0.4),
                        onPressed: () => _launchWebUrl(
                          AffiliateLinkBuilder.buildGoogleEventSearchUrl(
                            areaName: _activeAreaLabel,
                            isEnglish: _isEnglishMode,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SafeFilterChip(
                        avatar: const Text('☔', style: TextStyle(fontSize: 13)),
                        label: Text(
                          _isEnglishMode ? 'Rainy Day Mode' : '雨・寒い日安心モード',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        selected: _isRainOrColdMode,
                        selectedColor: Colors.lightBlue.shade100,
                        visualDensity: VisualDensity.compact,
                        onSelected: (val) {
                          setState(() => _isRainOrColdMode = val);
                        },
                      ),
                      const SizedBox(width: 6),
                      SafeActionChip(
                        avatar: const Text('🎰', style: TextStyle(fontSize: 13)),
                        label: Text(
                          _isEnglishMode ? 'Random Pick' : 'おみくじルーレット',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        backgroundColor: Colors.amber.shade50,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _showExploreRouletteDialog(context),
                      ),
                      const SizedBox(width: 6),
                      SafeActionChip(
                        avatar: const Text('📒', style: TextStyle(fontSize: 13)),
                        label: Text(
                          _isEnglishMode ? 'Trip Plan' : '旅のしおり',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        backgroundColor: Colors.orange.shade50,
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(() => _currentTabIndex = 3),
                      ),
                      const SizedBox(width: 6),
                      if (!_isEnglishMode) ...[
                        SafeFilterChip(
                          avatar: Text(SpotTag.freeParking.icon,
                              style: const TextStyle(fontSize: 13)),
                          label: Text(SpotTag.freeParking.label,
                              style: const TextStyle(fontSize: 12)),
                          selected: _selectedTag == SpotTag.freeParking,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) {
                            setState(() {
                              _selectedTag = _selectedTag == SpotTag.freeParking
                                  ? null
                                  : SpotTag.freeParking;
                            });
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                      SafeFilterChip(
                        avatar: Text(SpotTag.freeEntry.icon,
                            style: const TextStyle(fontSize: 13)),
                        label: Text(
                          SpotTag.freeEntry
                              .localizedLabel(isEnglish: _isEnglishMode),
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: _selectedTag == SpotTag.freeEntry,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) {
                          setState(() {
                            _selectedTag = _selectedTag == SpotTag.freeEntry
                                ? null
                                : SpotTag.freeEntry;
                          });
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // Gemini AIの要約バナー
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: colorScheme.primaryContainer.withValues(alpha: 0.55),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: colorScheme.primary.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.auto_awesome,
                          size: 20, color: colorScheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _isSearchingAi
                            ? Row(
                                children: [
                                  const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      _isEnglishMode
              ? '🔍 Searching spots in $_activeAreaLabel...'
              : '$_activeAreaLabelのお出かけスポットを検索中...',
                                      style: const TextStyle(
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.bold),
                                    ),
                                  ),
                                ],
                              )
                            : Text(
                                _aiSummaryComment,
                                style: const TextStyle(
                                    fontSize: 13, height: 1.4),
                              ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),

                // 夫婦の好みAIナビ（Gemini 3.5 Flash-Lite）カード
                if (AppApiKeys.geminiApiKey.isNotEmpty) ...[
                  _buildCoupleAiInsightCard(context),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),

        // 提案スポットカード一覧（フリープラン時は3件ごとにネイティブPRカードを挿入）
        if (spots.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.search_off,
                        size: 48, color: colorScheme.outline),
                    const SizedBox(height: 8),
                    Text(
                      _isEnglishMode
                          ? 'No matching spots found'
                          : '条件に合うスポットが見つかりませんでした',
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: () {
                        setState(() {
                          _selectedCategory = null;
                          _selectedTag = null;
                          _activeSearchResultIds = null;
                          _searchController.clear();
                        });
                        _selectGenreAndSearch(null);
                      },
                      child: Text(
                        _isEnglishMode ? 'Reset filters' : '条件をリセットする',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            sliver: SliverList(
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  if (showInFeedAds && (index + 1) % 4 == 0) {
                    final slotIndex = ((index + 1) ~/ 4) - 1;
                    return InFeedNativeAdCard(
                      slotIndex: slotIndex,
                      regionLabel:
                          _selectedRegion.localizedLabel(isEnglish: _isEnglishMode),
                      onOpenAffiliateUrl: _launchWebUrl,
                      onOpenPremium: _openPremiumSheet,
                      isEnglish: _isEnglishMode,
                    );
                  }
                  final spotIndex =
                      showInFeedAds ? index - ((index + 1) ~/ 4) : index;
                  return _buildSpotCard(context, spots[spotIndex]);
                },
                childCount: listItemCount,
              ),
            ),
          ),
      ],
    );
  }

  /// その地域の週末天気予報カード（タブ1上部表示）
  Widget _buildRegionWeatherCard(BuildContext context, AreaWeatherSummary weather) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.blue.shade50.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.blue.shade200.withValues(alpha: 0.9)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('🌤️ ', style: TextStyle(fontSize: 18)),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _isEnglishMode
                      ? '[$_activeAreaLabel Weekend Weather] ${weather.localizedSummaryText(isEnglish: true)}'
                      : '【${weather.areaName}の週末天気】 ${weather.summaryText}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: Colors.blue.shade900,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  weather.localizedAdvice(isEnglish: _isEnglishMode),
                  style: TextStyle(fontSize: 11, color: Colors.blue.shade900),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 💑 夫婦の好みAIナビカード（Gemini 3.5 Flash-Lite）
  Widget _buildCoupleAiInsightCard(BuildContext context) {
    final favCount = _favoriteSpots.length;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.pink.shade50.withValues(alpha: 0.65),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.pink.shade200.withValues(alpha: 0.8),
          width: 1.2,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // タイトル行 ＆ 再分析ボタン
          Row(
            children: [
              const Text('💑 ', style: TextStyle(fontSize: 18)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '夫婦の好みAIナビ',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.bold,
                        color: Color(0xFF880E4F),
                      ),
                    ),
                    Text(
                      favCount > 0
                          ? '夫婦のお気に入り（$favCount件）から好みをAI分析'
                          : '気になるスポットの❤️を押すと好みをAI分析',
                      style: TextStyle(
                        fontSize: 11,
                        color: Colors.pink.shade800.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ),
              ),
              if (_isLoadingAiInsight)
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFE91E63)),
                  ),
                )
              else
                IconButton(
                  icon: const Icon(Icons.refresh, size: 20),
                  tooltip: '夫婦の好みを再分析',
                  visualDensity: VisualDensity.compact,
                  color: Colors.pink.shade700,
                  onPressed: () => _fetchCoupleAiInsight(forceRefresh: true),
                ),
            ],
          ),
          const SizedBox(height: 6),

          // 本文コンテンツ
          if (_coupleAiInsight != null) ...[
            // 夫婦の好みキャッチコピー ＆ キーワードタグ
            if (_coupleAiInsight!.preferenceSummary.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    const Icon(Icons.psychology_alt_outlined,
                        size: 15, color: Color(0xFFC2185B)),
                    const SizedBox(width: 4),
                    Expanded(
                      child: Text(
                        _coupleAiInsight!.preferenceSummary,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                          color: Color(0xFF880E4F),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

            // キーワードバッジ
            if (_coupleAiInsight!.favoriteKeywords.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: _coupleAiInsight!.favoriteKeywords.map((tag) {
                    final displayTag = tag.startsWith('#') ? tag : '#$tag';
                    return Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.9),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: Colors.pink.shade200,
                        ),
                      ),
                      child: Text(
                        displayTag,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFFC2185B),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),

            // AI提案テキスト（Gemini 3.5 Flash-Lite）
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                _coupleAiInsight!.recommendationText,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  color: Color(0xFF37474F),
                ),
              ),
            ),
          ] else if (_isLoadingAiInsight) ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 4),
              child: Text(
                'お気に入りから好みを分析しています...',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          ] else ...[
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 2),
              child: Text(
                'お気に入り（❤️）を増やすと、AIが好みを学習して、ぴったりなお出かけスポットを提案します！',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// 情報ソースに応じたテーマカラー
  Color _getSourceBadgeColor(OutingSpot spot) {
    if (spot.sourceInfo.contains('いこーよ') ||
        spot.id.startsWith('ikoyo_') ||
        spot.url.contains('iko-yo.net')) {
      return Colors.orange.shade800;
    }
    if (spot.sourceInfo.contains('せんだい旅日和') ||
        spot.url.contains('sendai-tabibiyori.info')) {
      return Colors.teal.shade700;
    }
    if (spot.sourceInfo.contains('仙台つーしん') ||
        spot.url.contains('sendai-tushin.jp')) {
      return Colors.indigo.shade600;
    }
    if (spot.sourceInfo.contains('Walkerplus') ||
        spot.url.contains('walkerplus.com')) {
      return Colors.blue.shade700;
    }
    if (spot.sourceInfo.contains('Google') || spot.id.startsWith('places_')) {
      return Colors.red.shade700;
    }
    return Colors.blueGrey.shade700;
  }

  /// スポット提案カード1件分
  Widget _buildSpotCard(BuildContext context, OutingSpot spot) {
    final colorScheme = Theme.of(context).colorScheme;
    final isEvent = spot.category == SpotCategory.event ||
        spot.category == SpotCategory.gourmet;

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 1.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _showSpotDetailSheet(context, spot),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 最上部：種別バッジ ＋ 所要時間 ＋ ハートボタン
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: isEvent
                                ? Colors.deepOrange.shade50
                                : Colors.teal.shade50,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isEvent
                                  ? Colors.deepOrange.shade200
                                  : Colors.teal.shade200,
                            ),
                          ),
                          child: Text(
                            '${spot.category.localizedIcon(isEnglish: _isEnglishMode)} ${spot.category.localizedLabel(isEnglish: _isEnglishMode)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: isEvent
                                  ? Colors.deepOrange.shade800
                                  : Colors.teal.shade800,
                            ),
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                _isEnglishMode
                                    ? (spot.distanceKm < 2.0
                                        ? Icons.directions_walk
                                        : Icons.train)
                                    : Icons.directions_car,
                                size: 14,
                                color: colorScheme.onPrimaryContainer,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                _isEnglishMode
                                    ? spot.transitOrWalkLabel
                                    : spot.driveTimeLabel,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: colorScheme.onPrimaryContainer,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: _getSourceBadgeColor(spot)
                                .withValues(alpha: 0.12),
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: _getSourceBadgeColor(spot)
                                  .withValues(alpha: 0.35),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(spot.sourceBadgeIcon,
                                  style: const TextStyle(fontSize: 12)),
                              const SizedBox(width: 4),
                              Text(
                                spot.localizedSourceBadgeLabel(
                                    isEnglish: _isEnglishMode),
                                style: TextStyle(
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.bold,
                                  color: _getSourceBadgeColor(spot),
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (spot.isFavorite && spot.pickedBy != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.pink.shade50,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.pink.shade200),
                            ),
                            child: Text(
                              '${spot.pickedBy!.icon} ${spot.pickedBy!.label}',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.pink.shade800,
                              ),
                            ),
                          ),
                        if (spot.isVisited)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade100,
                              borderRadius: BorderRadius.circular(20),
                              border:
                                  Border.all(color: Colors.deepOrange.shade300),
                            ),
                            child: Text(
                              _isEnglishMode
                                  ? '💮 Visited (${"★" * spot.visitedRating})'
                                  : '💮 行ったよ！(${"★" * spot.visitedRating})',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Colors.deepOrange.shade900,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton.filledTonal(
                    tooltip: _isEnglishMode ? 'Save to list' : '行きたい！リストに追加',
                    onPressed: () => _toggleFavorite(spot),
                    icon: Icon(
                      spot.isFavorite ? Icons.favorite : Icons.favorite_border,
                      color: spot.isFavorite ? Colors.pink : null,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // タイトル・サブタイトル
              Text(
                spot.title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      fontSize: 18,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                spot.subtitle,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
              ),
              const SizedBox(height: 10),

              // タグ一覧
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: spot.tags.map((tag) {
                  return Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '${tag.icon} ${tag.localizedLabel(isEnglish: _isEnglishMode)}',
                      style: const TextStyle(
                          fontSize: 11.5, fontWeight: FontWeight.w500),
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 12),

              // 開催場所住所・日時・駐車場情報ボックス
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('📍 ', style: TextStyle(fontSize: 13)),
                        Expanded(
                          child: Text(
                            spot.address,
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('📅 ', style: TextStyle(fontSize: 13)),
                        Expanded(
                          child: Text(
                            spot.scheduleText,
                            style: const TextStyle(
                                fontSize: 12.5, fontWeight: FontWeight.w500),
                          ),
                        ),
                      ],
                    ),
                    if (!_isEnglishMode) ...[
                      const SizedBox(height: 4),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('🅿️ ', style: TextStyle(fontSize: 13)),
                          Expanded(
                            child: Text(
                              spot.parkingInfo,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colorScheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 12),

              // おすすめポイント
              Text(
                _isEnglishMode ? '✨ Highlights' : '✨ おすすめポイント',
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 4),
              ...spot.recommendPoints.map((point) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('• ',
                          style: TextStyle(
                              fontWeight: FontWeight.bold,
                              color: colorScheme.primary)),
                      Expanded(
                        child: Text(
                          point,
                          style: const TextStyle(fontSize: 13, height: 1.35),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 10),

              // 💬 Googleマップのレビュー・クチコミ（おすすめポイントとは別枠で表示！）
              Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50.withValues(alpha: 0.65),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.blue.shade200),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text('💬 ',
                                      style: TextStyle(fontSize: 14)),
                                  Text(
                                    _isEnglishMode
                                        ? 'Google Maps Reviews'
                                        : 'Googleマップのレビュー・評価',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.blue.shade900,
                                    ),
                                  ),
                                ],
                              ),
                              if (spot.googleRatingBadgeText.isNotEmpty)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 7, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: Colors.amber.shade100,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    spot.localizedGoogleRatingBadgeText(
                                        isEnglish: _isEnglishMode),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      color: Colors.brown.shade900,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 6),
                        InkWell(
                          onTap: () => _launchGoogleMaps(spot),
                          child: Text(
                            _isEnglishMode ? 'View reviews →' : 'クチコミを見る ➔',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Colors.blue.shade800,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (spot.googleReviews.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      ...spot.googleReviews.take(2).map(
                            (rev) => Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                '• $rev',
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.35,
                                  color: Colors.blueGrey.shade900,
                                ),
                              ),
                            ),
                          ),
                    ] else ...[
                      const SizedBox(height: 4),
                      Text(
                        _isEnglishMode
                            ? '📍 View latest reviews & photos for "${spot.title}" on Google Maps'
                            : '📍「${spot.title}」の最新クチコミ・写真をGoogleマップで確認できます',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: Colors.blueGrey.shade800,
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // 公式サイト・元記事リンクボタン
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _launchWebUrl(spot.officialWebUrl),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: colorScheme.primary,
                      side: BorderSide(
                          color: colorScheme.primary.withValues(alpha: 0.5)),
                    ),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text(
                      spot.url.isNotEmpty
                          ? (_isEnglishMode
                              ? '🌐 Open Official / Google Maps'
                              : '🌐 ${spot.sourceBadgeLabel}の元記事・公式を見る')
                          : (_isEnglishMode
                              ? '🔍 Search on Web'
                              : '🔍 Webで最新情報を検索'),
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),

              if (spot.isVisited &&
                  (spot.visitedPhotos.isNotEmpty ||
                      spot.visitedMemory.isNotEmpty))
                VisitedMemoryBox(
                  spot: spot,
                  isEnglish: _isEnglishMode,
                  onEditTap: () => _showQuickVisitedDialog(context, spot),
                ),

              // 立ち寄り先（食事 ⇄ 観光地・公園・屋内スポット連動）を地図で探すショートカットボタン
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: Builder(
                    builder: (context) {
                      final isDiningSpot =
                          spot.category == SpotCategory.dining ||
                              spot.category == SpotCategory.gourmet;
                      return FilledButton.tonalIcon(
                        onPressed: () => isDiningSpot
                            ? _jumpToMapAndSearchNearby(
                                spot,
                                null,
                                const {
                                  SpotCategory.tourism,
                                  SpotCategory.park,
                                  SpotCategory.indoor,
                                },
                              )
                            : _jumpToMapAndSearchNearby(
                                spot,
                                SpotCategory.dining,
                              ),
                        style: FilledButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: const Icon(Icons.travel_explore, size: 17),
                        label: Text(
                          _isEnglishMode
                              ? (isDiningSpot
                                  ? '📸 Explore nearby attractions on Map'
                                  : '🍜 Find nearby food on Map')
                              : (isDiningSpot
                                  ? '📸🌳 この周辺の観光地・公園・屋内スポットを地図で探す'
                                  : '🍽️ この周辺のランチ・食事処を地図で探す'),
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                      );
                    },
                  ),
                ),
              ),

              // 便利アクションチップ（1日しおり作成 / しおり追加 / TimeTree・カレンダー / 行ったよ！）
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    SafeActionChip(
                      avatar: const Text('🚗', style: TextStyle(fontSize: 12)),
                      label: Text(
                        _isEnglishMode ? 'Create 1-Day Plan' : '1日ドライブしおり作成',
                        style: const TextStyle(
                            fontSize: 11.5, fontWeight: FontWeight.bold),
                      ),
                      backgroundColor: Colors.orange.shade50,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _createDayDrivePlanFromSpot(spot),
                    ),
                    SafeActionChip(
                      avatar: const Text('📋', style: TextStyle(fontSize: 12)),
                      label: Text(
                        _isEnglishMode ? 'Add to Trip' : 'しおりに追加',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _addSpotToCurrentTripPlan(spot),
                    ),
                    SafeActionChip(
                      avatar: Text(
                        _isEnglishMode ? '📅' : '🌲',
                        style: const TextStyle(fontSize: 12),
                      ),
                      label: Text(
                        _isEnglishMode ? 'Calendar' : 'TimeTree・カレンダー',
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      backgroundColor: Colors.teal.shade50,
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          _showSpotCalendarAndTimeTreeSheet(context, spot),
                    ),
                    SafeActionChip(
                      avatar: const Text('💮', style: TextStyle(fontSize: 12)),
                      label: Text(
                        _isEnglishMode
                            ? (spot.isVisited ? 'Edit Visit' : 'Visited')
                            : (spot.isVisited ? '行ったよ編集' : '行ったよ！記録'),
                        style: const TextStyle(fontSize: 11.5),
                      ),
                      backgroundColor:
                          spot.isVisited ? Colors.orange.shade100 : null,
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _showQuickVisitedDialog(context, spot),
                    ),
                  ],
                ),
              ),

              // 下部ボタン（マップへ移動 / 詳細・共有）
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _jumpToMapAndSearchNearby(spot, null),
                      icon: const Icon(Icons.location_on_outlined, size: 18),
                      label: Text(
                        _isEnglishMode ? 'View on Map' : 'マップで位置を見る',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () => _showSpotDetailSheet(context, spot),
                      icon: const Icon(Icons.info_outline, size: 18),
                      label: Text(
                        _isEnglishMode ? 'Details & Share' : '詳細・共有',
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// タブ2：ドライブ地図（地図エリア周辺の温泉・神社・公園検索 ＆ 画面下部スポット一覧リスト ＆ その場でお気に入り登録）
  Widget _buildGoogleMapTab(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final spots = _filteredSpots;
    final activeSpot =
        _selectedMapSpot ?? (spots.isNotEmpty ? spots.first : null);

    // 各スポットのピン（マーカー）を作成
    final markers = <Marker>{};
    for (final spot in spots) {
      final isSelected = activeSpot?.id == spot.id;
      final isAnchor = _anchorSpot?.id == spot.id;
      final isEvent = spot.category == SpotCategory.event ||
          spot.category == SpotCategory.gourmet;

      // 選択中のピンは緑で強調、お気に入り済みはピンク、基準・イベントはオレンジ、通常は水色
      final double hue;
      if (isSelected) {
        hue = BitmapDescriptor.hueGreen;
      } else if (spot.isFavorite) {
        hue = BitmapDescriptor.hueRose;
      } else if (isAnchor || isEvent) {
        hue = BitmapDescriptor.hueOrange;
      } else {
        hue = BitmapDescriptor.hueCyan;
      }

      markers.add(
        Marker(
          markerId: MarkerId(spot.id),
          position: LatLng(spot.latitude, spot.longitude),
          icon: BitmapDescriptor.defaultMarkerWithHue(hue),
          infoWindow: InfoWindow(
            title:
                '${spot.isFavorite ? "❤️ " : ""}${spot.category.icon} ${spot.title}',
            snippet: '${spot.driveTimeLabel} / 🅿️ ${spot.parkingInfo}',
          ),
          zIndexInt: isSelected ? 10 : (isAnchor ? 2 : 1),
          onTap: () {
            setState(() => _selectedMapSpot = spot);
            _scrollToSpotInList(spot);
          },
        ),
      );
    }

    final initialCenter = activeSpot != null
        ? LatLng(activeSpot.latitude, activeSpot.longitude)
        : _mapCenterLatLng;
    final LatLng? circleCenter = _lastSearchCenterLatLng ??
        (_anchorSpot != null
            ? LatLng(_anchorSpot!.latitude, _anchorSpot!.longitude)
            : (_isCurrentLocationSelected
                ? (_currentLocation != null
                    ? LatLng(_currentLocation!.latitude, _currentLocation!.longitude)
                    : _mapCenterLatLng)
                : (_mapAreaCategories.isNotEmpty ? _mapCenterLatLng : null)));
    final circles = <Circle>{
      if (circleCenter != null)
        Circle(
          circleId: const CircleId('search_radius_circle'),
          center: circleCenter,
          radius: _searchRadiusKm * 1000.0,
          fillColor: Colors.teal.withValues(alpha: 0.08),
          strokeColor: Colors.teal.withValues(alpha: 0.45),
          strokeWidth: 2,
        ),
    };

    // モーダル（詳細シート・ダイアログ等）が開いている間は背景地図のジェスチャーを無効化する
    final isMapInteractive = ModalRoute.of(context)?.isCurrent ?? true;

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
            _scrollMapSpotListBy(-295.0),
        const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
            _scrollMapSpotListBy(295.0),
      },
      child: Focus(
        autofocus: true,
        child: Column(
          children: [
            Expanded(
              child: Stack(
                children: [
                  // Google Maps 本体
                  GoogleMap(
          initialCameraPosition: CameraPosition(
            target: initialCenter,
            zoom: circleCenter != null
                ? _zoomForSearchRadiusKm(_searchRadiusKm)
                : 11.5,
          ),
          mapType: _currentMapType,
          markers: markers,
          circles: circles,
          myLocationEnabled: true,
          myLocationButtonEnabled: false,
          zoomControlsEnabled: false,
          scrollGesturesEnabled: isMapInteractive,
          zoomGesturesEnabled: isMapInteractive,
          webGestureHandling: HomeScreen.resolveMapWebGestureHandling(
            isCurrentRoute: isMapInteractive,
          ),
          onCameraMove: (pos) {
            _mapCenterLatLng = pos.target;
          },
          onMapCreated: (controller) {
            _mapController = controller;
            final target = _resolveCurrentMapTarget();
            _mapCenterLatLng = target;
            controller.moveCamera(CameraUpdate.newLatLngZoom(target, 11.5));
            if (_currentLocation != null) {
              _hasMovedMapToUserLocation = true;
            }
          },
        ),

        // マップ上部：この地図エリア周辺でスポットを探す検索バー ＆ 天気チップ ＆ ジャンルチップ
        Positioned(
          top: 10,
          left: 12,
          right: 12,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 1段目：天気予報サマリーバナー（コンパクト）
              if (_currentRegionWeather != null)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.95),
                    borderRadius: BorderRadius.circular(12),
                    boxShadow: const [
                      BoxShadow(
                          color: Colors.black12,
                          blurRadius: 4,
                          offset: Offset(0, 1)),
                    ],
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text('🌤️ ', style: TextStyle(fontSize: 13)),
                      Text(
                        _isEnglishMode
                            ? '$_activeAreaLabel Weather: ${_currentRegionWeather!.dailyForecasts.map((d) => "${d.weatherIcon}${d.tempLabel.isNotEmpty ? ' ${d.maxTemp != null && d.minTemp != null ? '${d.maxTemp!.round()}°C/${d.minTemp!.round()}°C' : ''}' : ''}").join(" | ")}'
                            : '${_currentRegionWeather!.areaName}の週末天気: ${_currentRegionWeather!.dailyForecasts.map((d) => "${d.weatherIcon}${d.tempLabel.isNotEmpty ? ' ${d.tempLabel}' : ''}").join(" ｜ ")}',
                        style: const TextStyle(
                            fontSize: 11, fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                ),

              // 2段目：地図周辺フリーワード検索 ＋ 周辺検索ボタン ＋ 航空写真切替
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.96),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: const [
                    BoxShadow(
                        color: Colors.black26,
                        blurRadius: 6,
                        offset: Offset(0, 2)),
                  ],
                ),
                child: Row(
                  children: [
                    const Icon(Icons.travel_explore,
                        size: 20, color: Colors.teal),
                    const SizedBox(width: 6),
                    Expanded(
                      child: SizedBox(
                        height: 36,
                        child: TextField(
                          controller: _mapSearchController,
                          onSubmitted: (val) => _runMapAreaSearch(
                            categories: _mapAreaCategories,
                            customQuery: val,
                          ),
                          style: const TextStyle(fontSize: 13),
                          decoration: InputDecoration(
                            hintText: _isEnglishMode
                                ? (_anchorSpot != null
                                    ? 'Search near ${_anchorSpot!.title}...'
                                    : 'Search this area (ramen, shrine, park...)')
                                : (_anchorSpot != null
                                    ? '「${_anchorSpot!.title}」周辺で検索...'
                                    : 'この地図周辺で検索（例：ランチ、公園、カフェ）'),
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 8),
                            border: InputBorder.none,
                            suffixIcon: _mapSearchController.text.isNotEmpty
                                ? IconButton(
                                    padding: EdgeInsets.zero,
                                    icon: const Icon(Icons.clear, size: 16),
                                    onPressed: () {
                                      _mapSearchController.clear();
                                      setState(() {});
                                    },
                                  )
                                : null,
                          ),
                        ),
                      ),
                    ),
                    FilledButton.tonal(
                      onPressed: _isSearchingAi
                          ? null
                          : () => _runMapAreaSearch(
                                categories: _mapAreaCategories,
                                customQuery: _mapSearchController.text,
                              ),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: const Size(56, 32),
                        visualDensity: VisualDensity.compact,
                      ),
                      child: _isSearchingAi
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : Text(
                              _isEnglishMode ? 'Search' : '周辺検索',
                              style: const TextStyle(
                                  fontSize: 12, fontWeight: FontWeight.bold),
                            ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      onTap: () {
                        setState(() {
                          _currentMapType = _currentMapType == MapType.normal
                              ? MapType.hybrid
                              : MapType.normal;
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          _currentMapType == MapType.normal
                              ? Icons.satellite_alt
                              : Icons.map,
                          size: 16,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 6),

              // 3段目：「この地図エリア周辺」ワンタップジャンル検索チップ（再タップでOFF/クリア可能！）
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (_mapAreaCategories.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: SafeActionChip(
                          avatar: const Icon(Icons.close,
                              size: 15, color: Colors.red),
                          label: Text(
                            _isEnglishMode ? 'Clear' : 'クリア（解除）',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: Colors.red,
                            ),
                          ),
                          backgroundColor: Colors.red.shade50,
                          side: BorderSide(color: Colors.red.shade300),
                          visualDensity: VisualDensity.compact,
                          onPressed:
                              _isSearchingAi ? null : _clearMapAreaCategory,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: SafeActionChip(
                        avatar: Icon(Icons.radar, size: 15, color: colorScheme.primary),
                        label: Text(
                          _isEnglishMode
                              ? '📏 Radius: ${_searchRadiusKm}km'
                              : '📏 範囲: ${_searchRadiusKm}km',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.primary,
                          ),
                        ),
                        backgroundColor: Colors.white.withValues(alpha: 0.96),
                        side: BorderSide(color: colorScheme.primary.withValues(alpha: 0.4)),
                        visualDensity: VisualDensity.compact,
                        onPressed: _isSearchingAi
                            ? null
                            : () => _showSearchRadiusSelectorSheet(
                                  context,
                                  isFromMap: true,
                                ),
                      ),
                    ),
                    ..._activeVisibleCategories.map(
                      (cat) => _buildMapGenreChip(
                        cat,
                        _isEnglishMode
                            ? '${cat.localizedIcon(isEnglish: true)} ${cat.localizedLabel(isEnglish: true)}'
                            : '${cat.icon} 周辺の${cat.label}',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

                  // マップ右下：現在地へ移動ボタン（下部リスト分離のため地図内右下に固定）
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FloatingActionButton.small(
                      heroTag: 'map_current_location_fab',
                      backgroundColor: Colors.white,
                      foregroundColor: colorScheme.primary,
                      elevation: 4,
                      onPressed: () => _fetchCurrentLocation(moveMap: true),
                      tooltip: _isEnglishMode ? 'My location' : '現在地に移動',
                      child: _isLocating
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2.2),
                            )
                          : const Icon(Icons.my_location),
                    ),
                  ),
                ],
              ),
            ),

            // マップ下部（地図から物理分離）：検索結果スポットの横スクロールカード一覧
            if (spots.isNotEmpty)
              Container(
                decoration: BoxDecoration(
                  color: colorScheme.surface,
                  boxShadow: const [
                    BoxShadow(
                      color: Colors.black12,
                      blurRadius: 6,
                      offset: Offset(0, -2),
                    ),
                  ],
                ),
                padding: const EdgeInsets.only(top: 8, bottom: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 件数バー ＆ 左右送りボタン ＆ リスト開閉ボタン
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: colorScheme.primaryContainer
                                  .withValues(alpha: 0.45),
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.list_alt,
                                    size: 14, color: Colors.teal),
                                const SizedBox(width: 4),
                                Text(
                                  _isEnglishMode
                                      ? 'Spots (${spots.length})'
                                      : 'スポット一覧（${spots.length}件）',
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ),
                          const Spacer(),
                          if (_isMapListExpanded && spots.length > 1) ...[
                            IconButton(
                              tooltip: _isEnglishMode ? 'Scroll left' : '左へスクロール',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 30, minHeight: 30),
                              icon: const Icon(Icons.chevron_left, size: 22),
                              onPressed: () => _scrollMapSpotListBy(-295.0),
                            ),
                            IconButton(
                              tooltip: _isEnglishMode ? 'Scroll right' : '右へスクロール',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 30, minHeight: 30),
                              icon: const Icon(Icons.chevron_right, size: 22),
                              onPressed: () => _scrollMapSpotListBy(295.0),
                            ),
                            const SizedBox(width: 4),
                          ],
                          InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () {
                              setState(
                                  () => _isMapListExpanded = !_isMapListExpanded);
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.7),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _isMapListExpanded
                                        ? Icons.keyboard_arrow_down
                                        : Icons.keyboard_arrow_up,
                                    size: 16,
                                    color: colorScheme.primary,
                                  ),
                                  Text(
                                    _isEnglishMode
                                        ? (_isMapListExpanded
                                            ? 'Hide list'
                                            : 'Show list')
                                        : (_isMapListExpanded
                                            ? 'リストを隠す'
                                            : 'リストを表示'),
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                      color: colorScheme.primary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (_isMapListExpanded) ...[
                      const SizedBox(height: 6),
                      SizedBox(
                        height: kIsWeb ? 176 : 168,
                        child: Scrollbar(
                          controller: _mapSpotListScrollController,
                          thumbVisibility: kIsWeb,
                          interactive: true,
                          child: ListView.builder(
                            controller: _mapSpotListScrollController,
                            scrollDirection: Axis.horizontal,
                            padding: EdgeInsets.fromLTRB(
                              10,
                              0,
                              10,
                              kIsWeb ? 10 : 0,
                            ),
                            itemCount: spots.length,
                            itemBuilder: (context, index) {
                              final spot = spots[index];
                              final isSelected = activeSpot?.id == spot.id;
                              return _buildMapSpotCarouselCard(
                                  context, spot, isSelected);
                            },
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// ドライブ地図下部の横スクロールスポットカード1枚分
  Widget _buildMapSpotCarouselCard(
    BuildContext context,
    OutingSpot spot,
    bool isSelected,
  ) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      width: 285,
      margin: const EdgeInsets.symmetric(horizontal: 5),
      child: Card(
        elevation: isSelected ? 6 : 2.5,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: isSelected
              ? BorderSide(color: colorScheme.primary, width: 2.2)
              : BorderSide(color: Colors.grey.shade200),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _focusSpotOnMap(spot),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                // 基準スポットがある場合は距離バッジを表示
                if (_anchorSpot != null && _anchorSpot!.id != spot.id) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 4),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: Colors.amber.shade50,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.amber.shade300),
                    ),
                    child: Text(
                      _isEnglishMode
                          ? '📍 ~${LocationService.calculateDistanceKm(startLat: _anchorSpot!.latitude, startLng: _anchorSpot!.longitude, endLat: spot.latitude, endLng: spot.longitude).toStringAsFixed(1)} km from "${_anchorSpot!.title}"'
                          : '📍 「${_anchorSpot!.title}」から約${LocationService.calculateDistanceKm(startLat: _anchorSpot!.latitude, startLng: _anchorSpot!.longitude, endLat: spot.latitude, endLng: spot.longitude).toStringAsFixed(1)}km',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.bold,
                        color: Colors.brown.shade800,
                      ),
                    ),
                  ),
                ],

                // タイトル ＆ ハートボタン
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${spot.category.icon} ${spot.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _isEnglishMode
                                ? '${spot.distanceKm < 2.0 ? "🚶" : "🚃"} ${spot.transitOrWalkLabel} ｜ 📍 ${spot.address}'
                                : '🚗 ${spot.driveTimeLabel} ｜ ${spot.sourceBadgeIcon} ${spot.sourceBadgeLabel} ｜ 📍 ${spot.address}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 11),
                          ),
                          if (!_isEnglishMode)
                            Text(
                              '🅿️ ${spot.parkingInfo}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colorScheme.primary,
                              ),
                            ),
                        ],
                      ),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: _isEnglishMode ? 'Save spot' : '行きたい！に追加',
                      onPressed: () => _toggleFavorite(spot),
                      icon: Icon(
                        spot.isFavorite ? Icons.favorite : Icons.favorite_border,
                        color: spot.isFavorite ? Colors.pink : Colors.grey,
                        size: 22,
                      ),
                    ),
                  ],
                ),
                const Spacer(),

                // ボタン（詳細 / ナビ開始）
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => _showSpotDetailSheet(context, spot),
                        style: OutlinedButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 30),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(
                          _isEnglishMode ? 'Details' : '詳細を見る',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => _launchGoogleMaps(spot),
                        style: FilledButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 30),
                          visualDensity: VisualDensity.compact,
                        ),
                        child: Text(
                          _isEnglishMode ? 'Directions' : 'ナビ開始',
                          style: const TextStyle(fontSize: 11),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// ドライブ地図上部のジャンルチップ1個分（複数同時選択・再タップで個別OFF可能）
  Widget _buildMapGenreChip(SpotCategory category, String label) {
    final isSelected = _mapAreaCategories.contains(category);
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: SafeActionChip(
        label: Text(
          isSelected ? '$label ✕' : label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w600,
            color: isSelected ? Colors.teal.shade900 : Colors.black87,
          ),
        ),
        backgroundColor: isSelected
            ? Colors.teal.shade100
            : Colors.white.withValues(alpha: 0.95),
        side: BorderSide(
          color: isSelected ? Colors.teal.shade600 : Colors.grey.shade300,
          width: isSelected ? 1.5 : 1.0,
        ),
        visualDensity: VisualDensity.compact,
        onPressed: _isSearchingAi
            ? null
            : () {
                final next = Set<SpotCategory>.from(_mapAreaCategories);
                if (isSelected) {
                  next.remove(category);
                } else {
                  next.add(category);
                }
                if (next.isEmpty &&
                    _mapSearchController.text.trim().isEmpty) {
                  _clearMapAreaCategory();
                } else {
                  _runMapAreaSearch(categories: next);
                }
              },
      ),
    );
  }

  /// スポット詳細＆立ち寄り先検索シート
  void _showSpotDetailSheet(BuildContext context, OutingSpot spot) {
    final colorScheme = Theme.of(context).colorScheme;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.84,
          maxChildSize: 0.94,
          minChildSize: 0.5,
          builder: (context, scrollController) {
            return SingleChildScrollView(
              controller: scrollController,
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SafeChip(
                        avatar: Text(
                            spot.category.localizedIcon(isEnglish: _isEnglishMode)),
                        label: Text(spot.category
                            .localizedLabel(isEnglish: _isEnglishMode)),
                      ),
                      SafeChip(
                        avatar: Text(spot.sourceBadgeIcon),
                        label: Text(spot.localizedSourceBadgeLabel(
                            isEnglish: _isEnglishMode)),
                        backgroundColor: _getSourceBadgeColor(spot)
                            .withValues(alpha: 0.12),
                      ),
                      Text(
                        _isEnglishMode
                            ? '${spot.distanceKm < 2.0 ? "🚶" : "🚃"} ${spot.transitOrWalkLabel} (${spot.distanceKm.toStringAsFixed(1)}km)'
                            : '🚗 ${spot.driveTimeLabel}（約${spot.distanceKm.toStringAsFixed(0)}km）',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          color: colorScheme.primary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    spot.title,
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                  const SizedBox(height: 6),
                  Text(spot.subtitle),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: spot.tags
                        .map((t) => SafeChip(
                              label: Text(
                                  '${t.icon} ${t.localizedLabel(isEnglish: _isEnglishMode)}'),
                              visualDensity: VisualDensity.compact,
                            ))
                        .toList(),
                  ),
                  const Divider(height: 24),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.location_on_outlined),
                    title: Text(
                      _isEnglishMode ? 'Address' : '開催場所・住所',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(spot.address),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.calendar_today_outlined),
                    title: Text(
                      _isEnglishMode ? 'Hours' : '開催日程・営業時間',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(spot.scheduleText),
                  ),
                  if (!_isEnglishMode)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.local_parking),
                      title: Text(
                    _isEnglishMode ? 'Parking & Access' : '駐車場・アクセス情報',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(spot.parkingInfo),
                    ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.source_outlined),
                    title: Text(
                      _isEnglishMode ? 'Source' : '情報ソース・提供元',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      '${spot.sourceBadgeIcon} ${spot.sourceInfo}',
                      style: const TextStyle(
                          fontSize: 13.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.language),
                    title: Text(
                      _isEnglishMode ? 'Official Website' : '公式・元記事リンク',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    subtitle: Text(
                      spot.url.isNotEmpty
                          ? spot.url
                          : (_isEnglishMode
                              ? 'Tap to search on Google'
                              : 'タップしてWebで最新情報を確認'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          color: colorScheme.primary,
                          fontWeight: FontWeight.w600),
                    ),
                    trailing: const Icon(Icons.open_in_new, size: 20),
                    onTap: () => _launchWebUrl(spot.officialWebUrl),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _isEnglishMode ? '✨ Highlights' : '✨ おすすめポイント',
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  ...spot.recommendPoints.map((p) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text('✔ ',
                                style: TextStyle(
                                    color: Colors.teal,
                                    fontWeight: FontWeight.bold)),
                            Expanded(child: Text(p)),
                          ],
                        ),
                      )),
                  const SizedBox(height: 12),

                  // 💬 Googleマップのレビュー・評価枠（おすすめポイントとは別枠で表示）
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.blue.shade50.withValues(alpha: 0.75),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.blue.shade200),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text('💬 ',
                                    style: TextStyle(fontSize: 16)),
                                Text(
                                  _isEnglishMode
                                      ? 'Google Maps Reviews'
                                      : 'Googleマップのレビュー・評価',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.blue.shade900,
                                  ),
                                ),
                              ],
                            ),
                            if (spot.googleRatingBadgeText.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Colors.amber.shade100,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  spot.localizedGoogleRatingBadgeText(
                                      isEnglish: _isEnglishMode),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.brown.shade900,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        if (spot.googleReviews.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          ...spot.googleReviews.map(
                            (rev) => Padding(
                              padding: const EdgeInsets.only(bottom: 5),
                              child: Text(
                                '• $rev',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.4,
                                  color: Colors.blueGrey.shade900,
                                ),
                              ),
                            ),
                          ),
                        ] else ...[
                          const SizedBox(height: 6),
                          Text(
                            _isEnglishMode
                                ? 'Check live reviews & photos on Google Maps.'
                                : 'Googleマップで実際の来場者クチコミ・写真を確認できます。',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: Colors.blueGrey.shade800,
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => _launchGoogleMaps(spot),
                            icon: const Icon(Icons.rate_review_outlined,
                                size: 16),
                            label: Text(
                              _isEnglishMode
                                  ? 'View all reviews & photos on Google Maps'
                                  : 'Googleマップでクチコミ・写真をすべて見る',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),

                  if (spot.isVisited) ...[
                    VisitedMemoryBox(
                      spot: spot,
                      isEnglish: _isEnglishMode,
                      onEditTap: () {
                        Navigator.of(sheetContext).pop();
                        _showQuickVisitedDialog(this.context, spot);
                      },
                    ),
                    const SizedBox(height: 4),
                  ],

                  // このスポット周辺の立ち寄り先（食事 ⇄ 観光地・公園・屋内スポット連動）をワンタップで地図検索できるボックス
                  Builder(
                    builder: (context) {
                      final isDiningSpot =
                          spot.category == SpotCategory.dining ||
                              spot.category == SpotCategory.gourmet;
                      const activityOptions = [
                        (SpotCategory.tourism, '📸 近くの観光地・名所'),
                        (SpotCategory.park, '🏃 近くの大きな公園'),
                        (SpotCategory.indoor, '🏛️ 近くの屋内スポット'),
                        (SpotCategory.smallPark, '🌳 近くの小さな公園'),
                      ];
                      final stopoverOptions = _isEnglishMode
                          ? const [
                              (SpotCategory.dining, '🍜 Nearby Food & Ramen'),
                              (SpotCategory.shopping, '🛍️ Shopping & Anime'),
                              (SpotCategory.sightseeing, '⛩️ Shrines & Temples'),
                              (SpotCategory.indoor, '🏛️ Indoor & Museums'),
                            ]
                          : (isDiningSpot
                              ? activityOptions
                              : [
                                  (SpotCategory.dining, '🍽️ 近くの食事処・ランチ'),
                                  ...activityOptions.where(
                                    (opt) => opt.$1 != spot.category,
                                  ),
                                ]);

                      return Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Colors.teal.shade50,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Colors.teal.shade200),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _isEnglishMode
                                  ? '🗺️ Explore Nearby Spots'
                                  : (isDiningSpot
                                      ? '🗺️ 食後に寄れる！この周辺の観光地・公園・屋内スポット'
                                      : '🗺️ 前後に寄れる！この周辺の食事処・立ち寄りスポット'),
                              style: const TextStyle(
                                  fontWeight: FontWeight.bold, fontSize: 13),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: stopoverOptions.map((opt) {
                                return SafeActionChip(
                                  label: Text(opt.$2,
                                      style: const TextStyle(fontSize: 12)),
                                  onPressed: () {
                                    Navigator.of(sheetContext).pop();
                                    _jumpToMapAndSearchNearby(spot, opt.$1);
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBF2),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.amber.shade300),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade800,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: const Text(
                                'PR',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                _isEnglishMode
                                    ? 'Tours, Hotels & eSIM for Your Trip'
                                    : '周辺の宿・割引体験・最新イベントを調べる',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 13,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: _isEnglishMode
                              ? [
                                  SafeActionChip(
                                    label: const Text(
                                      '🎟️ Klook Tours & Tickets (PR)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    backgroundColor: Colors.teal.shade50,
                                    onPressed: () => _launchWebUrl(
                                      AffiliateLinkBuilder.buildKlookUrl(
                                          '${spot.title} Japan'),
                                    ),
                                  ),
                                  SafeActionChip(
                                    label: const Text(
                                      '🏨 Booking.com Hotels (PR)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    backgroundColor: Colors.orange.shade50,
                                    onPressed: () => _launchWebUrl(
                                      AffiliateLinkBuilder.buildBookingUrl(
                                          '${spot.address} ${spot.title}'),
                                    ),
                                  ),
                                  SafeActionChip(
                                    label: const Text(
                                      '🛎️ Agoda Deals (PR)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    backgroundColor: Colors.red.shade50,
                                    onPressed: () => _launchWebUrl(
                                      AffiliateLinkBuilder.buildAgodaUrl(
                                          '${spot.address} ${spot.title}'),
                                    ),
                                  ),
                                  SafeActionChip(
                                    label: const Text(
                                      '📶 Japan eSIM (PR)',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    backgroundColor: Colors.indigo.shade50,
                                    onPressed: () => _launchWebUrl(
                                      AffiliateLinkBuilder.buildJapanEsimUrl(),
                                    ),
                                  ),
                                  SafeActionChip(
                                    label: const Text(
                                      '🔍 Search on Google',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    backgroundColor: Colors.blue.shade50,
                                    onPressed: () =>
                                        _launchWebUrl(spot.googleSearchUrl),
                                  ),
                                ]
                              : [
                                  SafeActionChip(
                                    label: const Text('🏨 じゃらんで周辺の宿・温泉 (PR)',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600)),
                                    backgroundColor: Colors.orange.shade50,
                                    onPressed: () => _launchWebUrl(
                                      AffiliateLinkBuilder.buildJalanUrl(
                                          '${spot.address} ${spot.title}'),
                                    ),
                                  ),
                                  SafeActionChip(
                                    label: const Text('🎟️ アソビュー！で割引体験 (PR)',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600)),
                                    backgroundColor: Colors.teal.shade50,
                                    onPressed: () => _launchWebUrl(
                                      AffiliateLinkBuilder.buildAsoviewUrl(
                                          spot.title),
                                    ),
                                  ),
                                  SafeActionChip(
                                    label: const Text('🛎️ 楽天トラベル (PR)',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w600)),
                                    backgroundColor: Colors.red.shade50,
                                    onPressed: () => _launchWebUrl(
                                      AffiliateLinkBuilder.buildRakutenTravelUrl(
                                          '${spot.address} ${spot.title}'),
                                    ),
                                  ),
                                  SafeActionChip(
                                    label: const Text('🔍 Googleで最新情報・イベント検索',
                                        style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.bold)),
                                    backgroundColor: Colors.blue.shade50,
                                    onPressed: () =>
                                        _launchWebUrl(spot.googleSearchUrl),
                                  ),
                                ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.tonalIcon(
                      onPressed: () => _launchWebUrl(spot.officialWebUrl),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(
                        spot.url.isNotEmpty
                            ? (_isEnglishMode
                                ? '🌐 Open Official Page'
                                : '🌐 ${spot.sourceBadgeLabel}の公式ページを開く')
                            : (_isEnglishMode
                                ? '🔍 Search Official Info on Google'
                                : '🔍 Googleで公式情報を検索'),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      SafeActionChip(
                        avatar: const Text('🚗'),
                        label: Text(
                          _isEnglishMode ? 'Create 1-Day Plan' : '1日ドライブしおり作成',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        backgroundColor: Colors.orange.shade50,
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _createDayDrivePlanFromSpot(spot);
                        },
                      ),
                      SafeActionChip(
                        avatar: Text(_isEnglishMode ? '📅' : '🌲'),
                        label: Text(
                          _isEnglishMode
                              ? 'Add to Calendar'
                              : 'TimeTree・カレンダー連携',
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        backgroundColor: Colors.teal.shade50,
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _showSpotCalendarAndTimeTreeSheet(
                              this.context, spot);
                        },
                      ),
                      SafeActionChip(
                        avatar: const Text('💮'),
                        label: Text(
                          _isEnglishMode
                              ? (spot.isVisited ? 'Edit Visit' : 'Visited Stamp')
                              : (spot.isVisited ? '行ったよスタンプ編集' : '行ったよ！スタンプ'),
                          style: const TextStyle(
                              fontSize: 12, fontWeight: FontWeight.bold),
                        ),
                        onPressed: () {
                          Navigator.of(sheetContext).pop();
                          _showQuickVisitedDialog(this.context, spot);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(sheetContext).pop();
                        _jumpToMapAndSearchNearby(spot, null);
                      },
                      icon: const Icon(Icons.map_outlined),
                      label: Text(
                        _isEnglishMode
                            ? '🗺️ View on Map'
                            : '🗺️ アプリ内のドライブ地図で位置を見る',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            _toggleFavorite(spot);
                            Navigator.of(sheetContext).pop();
                          },
                          icon: Icon(
                            spot.isFavorite
                                ? Icons.favorite
                                : Icons.favorite_border,
                            color: Colors.pink,
                          ),
                          label: Text(
                            _isEnglishMode
                                ? (spot.isFavorite ? 'Saved' : 'Save')
                                : (spot.isFavorite ? '共有ボード登録中' : '行きたい！に追加'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: () {
                            Navigator.of(sheetContext).pop();
                            _launchGoogleMaps(spot);
                          },
                          icon: const Icon(Icons.navigation),
                          label: Text(_isEnglishMode ? 'Directions' : 'ナビ開始'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  /// 🎒 ドライブお出かけ持ち物チェックリストモーダル
  void _showPackingListSheet(BuildContext context) {
    final addCtrl = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            final checkedCount = _packingList.values.where((v) => v).length;

            void addPackingItem() {
              final name = addCtrl.text.trim();
              if (name.isEmpty) return;
              if (_packingList.containsKey(name)) {
                ScaffoldMessenger.of(this.context).showSnackBar(
                  SnackBar(
                    content: Text(
                      _isEnglishMode
                          ? '"$name" is already on your list.'
                          : '「$name」はすでにリストにあります',
                    ),
                  ),
                );
                return;
              }
              setState(() => _packingList[name] = false);
              setModalState(() {});
              addCtrl.clear();
              _savePackingList();
            }

            return SafeArea(
              child: SingleChildScrollView(
                padding: EdgeInsets.fromLTRB(
                  20,
                  8,
                  20,
                  MediaQuery.of(context).viewInsets.bottom + 28,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text('🎒 ', style: TextStyle(fontSize: 22)),
                        Expanded(
                          child: Text(
                            _isEnglishMode
                                ? 'Travel Packing Checklist ($checkedCount/${_packingList.length})'
                                : 'ドライブ持ち物チェック ($checkedCount/${_packingList.length})',
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _isEnglishMode
                          ? 'Check off your Japan travel essentials before you head out!'
                          : '週末のお出かけ前に車に積んだかチェックしましょう！（※ PR：Amazonリンクを含みます）',
                      style: const TextStyle(fontSize: 12, color: Colors.grey),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: addCtrl,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => addPackingItem(),
                            decoration: InputDecoration(
                              hintText: _isEnglishMode
                                  ? 'e.g. Passport, Power bank, Umbrella...'
                                  : '例：常備薬、ベビーカー、カメラ...',
                              isDense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 12, vertical: 10),
                              border: const OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: addPackingItem,
                          icon: const Icon(Icons.add, size: 18),
                          label: Text(_isEnglishMode ? 'Add' : '追加'),
                        ),
                      ],
                    ),
                    const Divider(height: 20),
                    if (_packingList.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Center(
                          child: Text(
                            _isEnglishMode
                                ? 'No items yet. Add one using the field above.'
                                : '持ち物がありません。上の入力欄から追加してください。',
                            style: const TextStyle(
                                fontSize: 13, color: Colors.grey),
                          ),
                        ),
                      )
                    else
                      ..._packingList.keys.map((item) {
                        final isChecked = _packingList[item] ?? false;
                        final displayItem = _localizedPackingItem(item);
                        final amazonKeyword = displayItem.split('（').first;
                        return Row(
                          children: [
                            Expanded(
                              child: CheckboxListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: Text(
                                  displayItem,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    decoration: isChecked
                                        ? TextDecoration.lineThrough
                                        : null,
                                    color: isChecked
                                        ? Colors.grey
                                        : Colors.black87,
                                  ),
                                ),
                                value: isChecked,
                                onChanged: (val) {
                                  setState(
                                      () => _packingList[item] = val ?? false);
                                  setModalState(() {});
                                  _savePackingList();
                                },
                              ),
                            ),
                            TextButton(
                              onPressed: () => _launchWebUrl(
                                AffiliateLinkBuilder.buildAmazonGoodsUrl(
                                  amazonKeyword,
                                ),
                              ),
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 4),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              child: const Text(
                                'PR Amazon',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            IconButton(
                              tooltip: _isEnglishMode ? 'Remove item' : '項目を削除',
                              visualDensity: VisualDensity.compact,
                              padding: EdgeInsets.zero,
                              constraints: const BoxConstraints(
                                  minWidth: 28, minHeight: 28),
                              icon: const Icon(Icons.close,
                                  size: 16, color: Colors.grey),
                              onPressed: () {
                                setState(() => _packingList.remove(item));
                                setModalState(() {});
                                _savePackingList();
                              },
                            ),
                          ],
                        );
                      }),
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.of(sheetContext).pop(),
                        child: Text(_isEnglishMode ? 'Done' : 'チェック完了して閉じる'),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).whenComplete(addCtrl.dispose);
  }

  /// 出発エリア変更ダイアログ
  void _showDepartureAreaDialog(BuildContext context) {
    final controller = TextEditingController(text: _departureArea);
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            _isEnglishMode ? '📍 Set Starting Area' : '🚗 出発エリアの設定',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.of(dialogContext).pop();
                  await _fetchCurrentLocation(moveMap: true);
                },
                icon: const Icon(Icons.my_location, size: 18),
                label: Text(
                  _isEnglishMode
                      ? '📍 Use Current Location (GPS)'
                      : '📍 現在地（GPS）を自動取得して設定',
                ),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(double.infinity, 42),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                _isEnglishMode ? 'Or enter area manually:' : 'または手動でエリアを入力:',
                style: const TextStyle(fontSize: 12),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  labelText:
                      _isEnglishMode ? 'Starting Area (city / station)' : '出発地（市区町村や駅名）',
                  hintText: _isEnglishMode
                      ? 'e.g. Shibuya / Kyoto Station / Osaka'
                      : '例: 渋谷区 / 横浜駅 / 大阪市',
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(_isEnglishMode ? 'Cancel' : 'キャンセル'),
            ),
            FilledButton(
              onPressed: () {
                if (controller.text.trim().isNotEmpty) {
                  setState(() => _departureArea = controller.text.trim());
                  _runAiSearch();
                }
                Navigator.of(dialogContext).pop();
              },
              child: Text(_isEnglishMode ? 'Save' : '変更する'),
            ),
          ],
        );
      },
    );
  }
}
