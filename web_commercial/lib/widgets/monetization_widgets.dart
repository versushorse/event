// 商用版UIウィジェット：バナー広告枠・インフィードネイティブPR枠・リワード動画回復・プレミアムプランシート
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../services/monetization_service.dart';

/// 画面下部のバナー広告枠（プレミアム会員時は非表示）
/// ※ 本番公開時は google_mobile_ads の AdWidget(ad: bannerAd) に差し替えてご利用ください
class AdBannerBar extends StatelessWidget {
  final VoidCallback onOpenPremium;
  final ValueChanged<String> onOpenAffiliateUrl;
  final bool isEnglish;

  const AdBannerBar({
    super.key,
    required this.onOpenPremium,
    required this.onOpenAffiliateUrl,
    this.isEnglish = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.grey.shade100,
        border: Border(
          top: BorderSide(color: Colors.grey.shade300),
        ),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.grey.shade700,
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
          const SizedBox(width: 8),
          Expanded(
            child: InkWell(
              onTap: () => onOpenAffiliateUrl(
                isEnglish
                    ? AffiliateLinkBuilder.buildKlookUrl('Japan')
                    : AffiliateLinkBuilder.buildAsoviewUrl('家族 レジャー 割引'),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    isEnglish
                        ? '🎟️ Klook: Save on Japan Attractions, Shinkansen & Tours'
                        : '🎟️ アソビュー！週末レジャー・温泉の前売り最大50%OFF',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF00695C),
                    ),
                  ),
                  Text(
                    isEnglish
                        ? 'Skip-the-line tickets & Japan travel deals (PR)'
                        : 'スマホで事前購入・週末のお出かけをお得にチェック（PR）',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 10, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          if (MonetizationService.enablePremiumSubscription) ...[
            const SizedBox(width: 6),
            TextButton(
              onPressed: onOpenPremium,
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                isEnglish ? 'Hide Ads' : '広告非表示',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// スポット一覧の合間に自然に差し込むネイティブPRカード（フリープラン時のみ表示）
class InFeedNativeAdCard extends StatelessWidget {
  final int slotIndex;
  final String regionLabel;
  final ValueChanged<String> onOpenAffiliateUrl;
  final VoidCallback onOpenPremium;
  final bool isEnglish;

  const InFeedNativeAdCard({
    super.key,
    required this.slotIndex,
    required this.regionLabel,
    required this.onOpenAffiliateUrl,
    required this.onOpenPremium,
    this.isEnglish = false,
  });

  @override
  Widget build(BuildContext context) {
    final String title;
    final String subtitle;
    final String ctaLabel;
    final String targetUrl;
    if (isEnglish) {
      final variant = slotIndex % 3;
      if (variant == 0) {
        title = '🎟️ [Klook] Book $regionLabel Tours & Tickets';
        subtitle =
            'Skip the ticket line for top attractions, Shinkansen passes, and day trips in Japan.';
        ctaLabel = 'Explore Klook (PR)';
        targetUrl = AffiliateLinkBuilder.buildKlookUrl('$regionLabel Japan');
      } else if (variant == 1) {
        title = '🏨 [$regionLabel] Top-Rated Hotels & Ryokans';
        subtitle =
            'Compare real guest reviews and flexible cancellation stays on Booking.com.';
        ctaLabel = 'Check Booking.com (PR)';
        targetUrl = AffiliateLinkBuilder.buildBookingUrl('$regionLabel Japan');
      } else {
        title = '📶 Japan Travel eSIM — Instant High-Speed Data';
        subtitle =
            'Stay connected across Japan without pocket Wi-Fi pickup or roaming fees.';
        ctaLabel = 'Get Japan eSIM (PR)';
        targetUrl = AffiliateLinkBuilder.buildJapanEsimUrl();
      }
    } else {
      final isFirstVariant = slotIndex.isEven;
      title = isFirstVariant
          ? '🏨 【$regionLabel】子連れ歓迎の温泉宿・日帰りプランを探す'
          : '🎟️ 【アソビュー！】近くの遊園地・水族館・体験をお得に予約';
      subtitle = isFirstVariant
          ? 'じゃらんnetのファミリープラン＆クチコミ人気宿をまとめてチェック！'
          : 'スマホで事前チケット購入なら当日の窓口行列も回避できてスマート。';
      ctaLabel = isFirstVariant ? 'じゃらんで見る (PR)' : 'アソビューで見る (PR)';
      targetUrl = isFirstVariant
          ? AffiliateLinkBuilder.buildJalanUrl('$regionLabel 家族 温泉')
          : AffiliateLinkBuilder.buildAsoviewUrl('$regionLabel 子ども 体験');
    }

    return Card(
      margin: const EdgeInsets.only(bottom: 14),
      elevation: 0.5,
      color: const Color(0xFFFFFBF2),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: Colors.amber.shade300),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade800,
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    isEnglish ? 'PR / Sponsored' : 'PR / スポンサー',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (MonetizationService.enablePremiumSubscription) ...[
                  const Spacer(),
                  InkWell(
                    onTap: onOpenPremium,
                    child: Text(
                      isEnglish ? 'Hide Ads with Premium 👑' : 'プレミアムで広告OFF 👑',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: Colors.brown.shade700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: Color(0xFF3E2723),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: TextStyle(
                fontSize: 12.5,
                color: Colors.brown.shade800,
                height: 1.35,
              ),
            ),
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                onPressed: () => onOpenAffiliateUrl(targetUrl),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.amber.shade200,
                  foregroundColor: Colors.brown.shade900,
                ),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(
                  ctaLabel,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 無料検索回数を使い切った際の PR案内回復 / 上限案内ダイアログ
Future<void> showSearchQuotaExceededDialog(
  BuildContext context, {
  required VoidCallback onRewardCompleted,
  required VoidCallback onOpenPremium,
  ValueChanged<String>? onOpenAffiliateUrl,
  String areaLabel = '全国',
  int remainingRecoveries = 1,
  bool isStandaloneRecovery = false,
  bool isEnglish = false,
}) async {
  final prItems = isEnglish
      ? <(String label, String sub, String url)>[
          (
            '🎟️ Klook Tours & Tickets',
            'Book attractions & passes around $areaLabel (PR)',
            AffiliateLinkBuilder.buildKlookUrl('$areaLabel Japan'),
          ),
          (
            '🏨 Booking.com Hotels & Ryokans',
            'Compare stays around $areaLabel (PR)',
            AffiliateLinkBuilder.buildBookingUrl('$areaLabel Japan'),
          ),
          (
            '📶 Japan Travel eSIM',
            'Instant high-speed data for Japan travel (PR)',
            AffiliateLinkBuilder.buildJapanEsimUrl(),
          ),
        ]
      : <(String label, String sub, String url)>[
          (
            '🏨 じゃらんnetで周辺宿・日帰り温泉を見る',
            '$areaLabel の家族向け宿泊・日帰りプランを探す（PR）',
            AffiliateLinkBuilder.buildJalanUrl('$areaLabel 家族 温泉'),
          ),
          (
            '🧳 楽天トラベルで人気ホテルをチェック',
            '$areaLabel のクチコミ好評プランを確認（PR）',
            AffiliateLinkBuilder.buildRakutenTravelUrl('$areaLabel 家族'),
          ),
          (
            '📦 Amazonでお出かけ・レジャーグッズを見る',
            'レジャーシート・保冷バッグ・モバイルバッテリー等（PR）',
            AffiliateLinkBuilder.buildAmazonGoodsUrl('お出かけ レジャー ファミリー'),
          ),
        ];

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      bool isWatchingAd = false;
      int countdown = 3;
      Timer? timer;

      Widget buildAndroidAppGuideCard() {
        return Material(
          color: Colors.teal.shade50,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onOpenAffiliateUrl == null
                ? null
                : () => onOpenAffiliateUrl(
                      MonetizationService.androidPlayStoreUrl,
                    ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.teal.shade300),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isEnglish
                              ? '📱 Unlimited refills on the Android app!'
                              : '📱 Androidアプリ版なら広告視聴で何度でも回復OK！',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: Color(0xFF004D40),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          isEnglish
                              ? 'Faster & unlimited ad refills on Google Play'
                              : 'サクサク動作＆検索回数の回復上限なし（Google Play）',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: Colors.teal.shade800,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.open_in_new,
                    size: 16,
                    color: Colors.teal.shade800,
                  ),
                ],
              ),
            ),
          ),
        );
      }

      Widget buildPrLinkList() {
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: prItems.map((item) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: const Color(0xFFFFFBF2),
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onOpenAffiliateUrl == null
                      ? null
                      : () => onOpenAffiliateUrl(item.$3),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.amber.shade300),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.$1,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Color(0xFF3E2723),
                                ),
                              ),
                              Text(
                                item.$2,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: Colors.brown.shade700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.open_in_new,
                          size: 16,
                          color: Colors.brown.shade700,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
          }).toList(),
        );
      }

      return StatefulBuilder(
        builder: (context, setDialogState) {
          void startPrRecoveryCountdown() {
            setDialogState(() {
              isWatchingAd = true;
              countdown = 3;
            });
            timer?.cancel();
            timer = Timer.periodic(const Duration(seconds: 1), (t) {
              if (!context.mounted) {
                t.cancel();
                return;
              }
              if (countdown <= 1) {
                t.cancel();
                Navigator.of(dialogCtx).pop();
                onRewardCompleted();
              } else {
                setDialogState(() => countdown--);
              }
            });
          }

          final hasRecoveriesLeft = remainingRecoveries > 0;
          final titleText = isEnglish
              ? (!hasRecoveriesLeft
                  ? 'Daily Search Limit Reached'
                  : (isStandaloneRecovery
                      ? 'Refill Search Credits'
                      : 'Search Limit Reached'))
              : (!hasRecoveriesLeft
                  ? '本日の検索・回復上限に達しました'
                  : (isStandaloneRecovery ? '検索回数を回復する' : '本日の検索枠を使い切りました'));

          return AlertDialog(
            title: Row(
              children: [
                const Text('🔍 ', style: TextStyle(fontSize: 22)),
                Expanded(
                  child: Text(
                    titleText,
                    style: const TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            content: isWatchingAd
                ? SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            const SizedBox(width: 10),
                            Text(
                              isEnglish
                                  ? '✨ Viewing travel deals... ${countdown}s left'
                                  : '✨ おすすめPR案内中... あと $countdown 秒',
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 13.5,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        buildPrLinkList(),
                        const SizedBox(height: 4),
                        Text(
                          isEnglish
                              ? '(Tap any link to open in a new tab)'
                              : '（気になるリンクはタップして別タブで確認できます）',
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                      ],
                    ),
                  )
                : (!hasRecoveriesLeft
                    ? SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEnglish
                                  ? 'You have reached today\'s Web limit (15 total searches). It resets automatically at midnight JST.'
                                  : 'Web版の本日の検索・回復上限（合計15回）に達しました。明日0時に自動リセットされます。',
                              style: const TextStyle(fontSize: 13, height: 1.45),
                            ),
                            const SizedBox(height: 10),
                            buildAndroidAppGuideCard(),
                            const SizedBox(height: 12),
                            Text(
                              isEnglish
                                  ? 'You can still browse hotels, tours & travel gear below:'
                                  : 'お出かけの宿泊予約や準備グッズは以下から引き続きお探しいただけます：',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 8),
                            buildPrLinkList(),
                          ],
                        ),
                      )
                    : SingleChildScrollView(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEnglish
                                  ? 'Web version includes ${MonetizationService.freeDailySearchLimit} free live Google Places searches per day.'
                                  : (MonetizationService.enablePremiumSubscription
                                      ? 'フリープランでは1日${MonetizationService.freeDailySearchLimit}回までGoogle最新スポット＆AI検索をご利用いただけます。'
                                      : 'Web版は1日${MonetizationService.freeDailySearchLimit}回まで無料でGoogle最新スポット検索をご利用いただけます。'),
                              style:
                                  const TextStyle(fontSize: 13, height: 1.45),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              isEnglish
                                  ? (isStandaloneRecovery
                                      ? '• ✨ View travel deals for 3s to refill +${MonetizationService.rewardRecoveryAmount} searches (up to ${MonetizationService.webDailyMaxRecoveries}x/day on Web, free).'
                                      : '• ✨ View travel deals for 3s to refill +${MonetizationService.rewardRecoveryAmount} searches and continue your search (up to ${MonetizationService.webDailyMaxRecoveries}x/day on Web).')
                                  : (MonetizationService.enablePremiumSubscription
                                      ? '• ✨ おすすめPR案内（3秒）を見ると +${MonetizationService.rewardRecoveryAmount}回 回復！\n'
                                          '• 👑 ファミリープレミアムなら検索無制限＆広告なし'
                                      : (isStandaloneRecovery
                                          ? '• ✨ おすすめPR案内（3秒）をご覧いただくと、本日の検索回数が +${MonetizationService.rewardRecoveryAmount}回 回復します（Web版は1日${MonetizationService.webDailyMaxRecoveries}回まで・無料）'
                                          : '• ✨ おすすめPR案内（3秒）をご覧いただくと +${MonetizationService.rewardRecoveryAmount}回 回復し、そのまま検索を実行します（Web版は1日${MonetizationService.webDailyMaxRecoveries}回まで）')),
                              style: const TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 12),
                            buildAndroidAppGuideCard(),
                          ],
                        ),
                      )),
            actions: isWatchingAd
                ? null
                : [
                    TextButton(
                      onPressed: () => Navigator.of(dialogCtx).pop(),
                      child: Text(isEnglish ? 'Close' : '閉じる'),
                    ),
                    if (hasRecoveriesLeft &&
                        MonetizationService.enablePremiumSubscription)
                      OutlinedButton.icon(
                        onPressed: () {
                          Navigator.of(dialogCtx).pop();
                          onOpenPremium();
                        },
                        icon: const Icon(Icons.workspace_premium, size: 18),
                        label: Text(isEnglish ? 'Premium' : 'プレミアムを見る'),
                      ),
                    if (hasRecoveriesLeft)
                      FilledButton.icon(
                        onPressed: startPrRecoveryCountdown,
                        icon: const Icon(Icons.auto_awesome, size: 18),
                        label: Text(
                          isEnglish
                              ? (isStandaloneRecovery
                                  ? 'View Deals (+${MonetizationService.rewardRecoveryAmount})'
                                  : 'View Deals (+${MonetizationService.rewardRecoveryAmount}) & Search')
                              : (isStandaloneRecovery
                                  ? 'PRを見て+${MonetizationService.rewardRecoveryAmount}回回復'
                                  : 'PRを見て+${MonetizationService.rewardRecoveryAmount}回回復＆検索'),
                        ),
                      ),
                  ],
          );
        },
      );
    },
  );
}

/// ファミリープレミアム（サブスク）案内 ＆ テスト用プレビュー切替シート
Future<void> showPremiumPlanSheet(
  BuildContext context, {
  required bool isPremium,
  required int remainingSearches,
  required ValueChanged<bool> onTogglePremium,
  required VoidCallback onResetQuota,
  VoidCallback? onOpenPrivacyPolicy,
  VoidCallback? onOpenAndroidApp,
  bool isEnglish = false,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetCtx) {
      bool localPremium = isPremium;
      int localRemaining = remainingSearches;

      return StatefulBuilder(
        builder: (context, setSheetState) {
          return SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        MonetizationService.enablePremiumSubscription
                            ? '👑 '
                            : '🚗 ',
                        style: const TextStyle(fontSize: 26),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              isEnglish
                                  ? (MonetizationService.enablePremiumSubscription
                                      ? 'Family Premium Plan'
                                      : 'About Odekake Japan')
                                  : (MonetizationService.enablePremiumSubscription
                                      ? 'ファミリープレミアムプラン'
                                      : 'おでかけナビ ご案内'),
                              style: const TextStyle(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              isEnglish
                                  ? 'Free to use ($localRemaining searches left today)'
                                  : (MonetizationService.enablePremiumSubscription
                                      ? (localPremium
                                          ? '現在の状態: プレミアム会員（無制限・広告OFF）'
                                          : '現在の状態: フリープラン（本日残り検索 $localRemaining回）')
                                      : '全機能無料（本日の残り検索 $localRemaining回）'),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.bold,
                                color: (MonetizationService
                                            .enablePremiumSubscription &&
                                        localPremium)
                                    ? Colors.amber.shade900
                                    : Colors.teal.shade800,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  if (!MonetizationService.enablePremiumSubscription) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: Colors.teal.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isEnglish
                                ? '✨ All core features are completely free'
                                : '✨ すべての機能を完全無料でご利用いただけます',
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF004D40),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            isEnglish
                                ? '• Unlimited Saved spots, Visited stamps & Trip Plans!\n'
                                    '• Up to ${MonetizationService.freeDailySearchLimit} free searches/day on Web (refill +${MonetizationService.rewardRecoveryAmount} up to ${MonetizationService.webDailyMaxRecoveries}x/day)\n'
                                    '• Get unlimited ad refills on the Android app\n'
                                    '• Supported by affiliate links (PR)'
                                : '• お気に入り保存・思い出スタンプ・旅のしおりは無制限！\n'
                                    '• Web版は1日${MonetizationService.freeDailySearchLimit}回まで検索可能（PR案内表示で1日${MonetizationService.webDailyMaxRecoveries}回まで+${MonetizationService.rewardRecoveryAmount}回回復）\n'
                                    '• Androidアプリ版なら広告視聴で何度でも検索回数を回復できます\n'
                                    '• PRリンクの収益により無料で運営しています',
                            style: const TextStyle(fontSize: 12.5, height: 1.5),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    // 料金プランカード（将来のサブスク課金導入用）
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [
                            Colors.amber.shade50,
                            Colors.orange.shade50,
                          ],
                        ),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Colors.amber.shade300),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '🤝 1契約でパートナー・家族の2台で使えます',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF5D4037),
                            ),
                          ),
                          SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: _PriceOptionBox(
                                  title: '月額プラン',
                                  price: '¥480 / 月',
                                  note: 'いつでも解約OK',
                                ),
                              ),
                              SizedBox(width: 8),
                              Expanded(
                                child: _PriceOptionBox(
                                  title: '年額プラン (お得)',
                                  price: '¥3,600 / 年',
                                  note: '月あたり¥300 (4ヶ月分無料)',
                                  highlight: true,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    const Text(
                      '✨ プレミアムで解放される機能',
                      style:
                          TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 8),
                    const _BenefitRow(
                      icon: '🚫',
                      title: 'アプリ内広告の完全非表示',
                      desc: 'バナー・リスト内PRカードがすべて消えて快適に検索',
                    ),
                    const _BenefitRow(
                      icon: '🔍',
                      title: 'Googleスポット＆AI検索 無制限',
                      desc:
                          '無料枠（1日${MonetizationService.freeDailySearchLimit}回）を気にせず何度でも検索・再提案',
                    ),
                    const _BenefitRow(
                      icon: '❤️',
                      title: '行きたいリスト＆思い出スタンプ 無制限',
                      desc:
                          '無料枠（${MonetizationService.freeMaxFavorites}件）を超えて思い出をずっと保存',
                    ),
                    const _BenefitRow(
                      icon: '📒',
                      title: '旅のしおり 複数作成・AI自動プランニング',
                      desc: '大阪/名古屋/北海道など旅行ごとに何冊でも作成可能',
                    ),
                  ],

                  // オーナーテスト・プレビュー用の切替セクション（リリースビルド時は自動非表示）
                  if (kDebugMode) ...[
                    const Divider(height: 24),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Colors.teal.shade50,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.teal.shade200),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            '🛠️ 動作プレビュー切替（開発・確認用）',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF004D40),
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (MonetizationService.enablePremiumSubscription)
                            SwitchListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              title: const Text(
                                'プレミアム会員モードをONにする',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              subtitle: const Text(
                                'OFFにすると広告表示・検索制限ありのフリープラン挙動を確認できます',
                                style: TextStyle(fontSize: 11),
                              ),
                              value: localPremium,
                              onChanged: (val) {
                                setSheetState(() => localPremium = val);
                                onTogglePremium(val);
                              },
                            ),
                          if (!localPremium ||
                              !MonetizationService.enablePremiumSubscription)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: () {
                                  onResetQuota();
                                  setSheetState(() {
                                    localRemaining = MonetizationService
                                        .freeDailySearchLimit;
                                  });
                                },
                                icon: const Icon(Icons.refresh, size: 16),
                                label: const Text(
                                  '本日の検索回数を${MonetizationService.freeDailySearchLimit}回にリセット',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (onOpenAndroidApp != null) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: onOpenAndroidApp,
                        icon: const Icon(Icons.android, size: 18),
                        label: Text(
                          isEnglish
                              ? '📱 Get the Android App (Google Play)'
                              : '📱 Androidアプリ版（Google Play）を見る',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (onOpenPrivacyPolicy != null) ...[
                    const Divider(height: 24),
                    SizedBox(
                      width: double.infinity,
                      child: TextButton.icon(
                        onPressed: onOpenPrivacyPolicy,
                        icon: const Icon(Icons.privacy_tip_outlined, size: 18),
                        label: Text(
                          isEnglish
                              ? 'Privacy Policy, Terms & Contact'
                              : 'プライバシーポリシー・免責事項・お問い合わせ',
                          style: const TextStyle(fontSize: 12.5),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: () => Navigator.of(sheetCtx).pop(),
                      child: Text(isEnglish ? 'Close' : '閉じる'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}

class _PriceOptionBox extends StatelessWidget {
  final String title;
  final String price;
  final String note;
  final bool highlight;

  const _PriceOptionBox({
    required this.title,
    required this.price,
    required this.note,
    this.highlight = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlight ? Colors.deepOrange.shade400 : Colors.amber.shade200,
          width: highlight ? 1.8 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: highlight ? Colors.deepOrange.shade800 : Colors.black87,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            price,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w900,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            note,
            style: const TextStyle(fontSize: 10.5, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

class _BenefitRow extends StatelessWidget {
  final String icon;
  final String title;
  final String desc;

  const _BenefitRow({
    required this.icon,
    required this.title,
    required this.desc,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(icon, style: const TextStyle(fontSize: 16)),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  desc,
                  style: const TextStyle(fontSize: 11.5, color: Colors.black54),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
