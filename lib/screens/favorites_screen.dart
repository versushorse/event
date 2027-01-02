// 夫婦間で共有する「ここ行きたい！」＆「💮 行ったよ！思い出スタンプ帳」画面
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/outing_spot.dart';
import '../services/monetization_service.dart';
import '../services/sync_service.dart';
import '../widgets/safe_chips.dart';
import '../widgets/visited_memory_widgets.dart';

class FavoritesScreen extends StatefulWidget {
  final List<OutingSpot> favoriteSpots;
  final String coupleRoomCode;
  final ValueChanged<String> onRoomCodeChanged;
  final void Function(OutingSpot spot, PartnerPick pickedBy, String note)
      onUpdateFavorite;
  final ValueChanged<OutingSpot>? onUpdateVisitedSpot;
  final ValueChanged<OutingSpot> onRemoveFavorite;
  final ValueChanged<OutingSpot> onOpenSpotDetail;
  final VoidCallback onTriggerSync;
  final String syncStatusLabel;
  final PartnerPick myRole;
  final ValueChanged<PartnerPick>? onChangeMyRole;
  final bool isPremium;
  final VoidCallback? onOpenPremium;
  final bool isEnglish;

  const FavoritesScreen({
    super.key,
    required this.favoriteSpots,
    required this.coupleRoomCode,
    required this.onRoomCodeChanged,
    required this.onUpdateFavorite,
    this.onUpdateVisitedSpot,
    required this.onRemoveFavorite,
    required this.onOpenSpotDetail,
    required this.onTriggerSync,
    required this.syncStatusLabel,
    this.myRole = PartnerPick.husband,
    this.onChangeMyRole,
    this.isPremium = false,
    this.onOpenPremium,
    this.isEnglish = false,
  });

  @override
  State<FavoritesScreen> createState() => _FavoritesScreenState();
}

class _FavoritesScreenState extends State<FavoritesScreen> {
  PartnerPick? _selectedFilter;
  SpotCategory? _selectedCategoryFilter;
  bool _onlyVisitedFilter = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final visitedCount =
        widget.favoriteSpots.where((s) => s.isVisited).length;

    final filteredSpots = widget.favoriteSpots.where((s) {
      if (_onlyVisitedFilter && !s.isVisited) return false;
      if (_selectedFilter != null && s.pickedBy != _selectedFilter) {
        return false;
      }
      if (_selectedCategoryFilter != null &&
          s.category != _selectedCategoryFilter) {
        return false;
      }
      return true;
    }).toList();

    return Column(
      children: [
        // 共有ルーム情報ヘッダー
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 12, 16, 6),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                colorScheme.primaryContainer.withValues(alpha: 0.9),
                colorScheme.secondaryContainer.withValues(alpha: 0.8),
              ],
            ),
            borderRadius: BorderRadius.circular(16),
            boxShadow: const [
              BoxShadow(
                color: Colors.black12,
                blurRadius: 4,
                offset: Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Text('❤️', style: TextStyle(fontSize: 24)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.isEnglish
                              ? 'Saved Spots & Memories'
                              : '行きたいリスト ＆ 思い出スタンプ帳',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 14.5,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: widget.coupleRoomCode.isEmpty
                                    ? Colors.grey
                                    : Colors.green,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                widget.coupleRoomCode.isEmpty
                                    ? (widget.isEnglish
                                        ? 'Saved locally (set a Sync Code to back up & share)'
                                        : '端末内のみ保存（🔑合言葉設定で機種変引き継ぎ・共有ON）')
                                    : (widget.isEnglish
                                        ? 'Sync Code: ${widget.coupleRoomCode} (${widget.syncStatusLabel})'
                                        : '合言葉: ${widget.coupleRoomCode}（同期: ${widget.syncStatusLabel}）'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: colorScheme.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (widget.favoriteSpots.isNotEmpty)
                    IconButton.filledTonal(
                      visualDensity: VisualDensity.compact,
                      tooltip: widget.isEnglish
                          ? '🎰 Pick a saved spot randomly'
                          : '🎰 行きたい候補からルーレット抽選！',
                      onPressed: () => _showFavoritesRouletteDialog(context),
                      icon: const Text('🎰', style: TextStyle(fontSize: 16)),
                    ),
                  IconButton.filledTonal(
                    visualDensity: VisualDensity.compact,
                    tooltip: widget.isEnglish ? 'Sync now' : '今すぐ同期',
                    onPressed: widget.onTriggerSync,
                    icon: const Icon(Icons.sync, size: 18),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: widget.isEnglish ? 'Copy to share' : 'LINE等で共有',
                    onPressed: () {
                      final shareText =
                          CoupleSyncService.exportFavoritesShareText(
                        widget.favoriteSpots,
                        widget.coupleRoomCode,
                        isEnglish: widget.isEnglish,
                      );
                      Clipboard.setData(ClipboardData(text: shareText));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            widget.isEnglish
                                ? '📋 Saved list copied to clipboard!'
                                : '📋 お気に入り＆思い出一覧をコピーしました！LINEに貼り付けて共有できます',
                          ),
                          duration: Duration(seconds: 3),
                        ),
                      );
                    },
                    icon: const Icon(Icons.share, size: 18),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: widget.isEnglish
                        ? 'Set / Change Sync Code'
                        : '合言葉を変更',
                    onPressed: () => _showRoomCodeDialog(context),
                    icon: const Icon(Icons.key, size: 18),
                  ),
                ],
              ),
              if (widget.coupleRoomCode.isNotEmpty) ...[
                const SizedBox(height: 8),
                // 共有ルーム参加時のメンバー切替バー
                Container(
                  width: double.infinity,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: colorScheme.surface.withValues(alpha: 0.85),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        widget.isEnglish ? '📱 This device:' : '📱 このスマホ:',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      SafeChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          widget.isEnglish ? '👤 Member A' : '👤 メンバーA',
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: widget.myRole != PartnerPick.wife,
                        onSelected: (_) =>
                            widget.onChangeMyRole?.call(PartnerPick.husband),
                      ),
                      SafeChoiceChip(
                        visualDensity: VisualDensity.compact,
                        label: Text(
                          widget.isEnglish ? '👥 Member B' : '👥 メンバーB',
                          style: const TextStyle(fontSize: 12),
                        ),
                        selected: widget.myRole == PartnerPick.wife,
                        onSelected: (_) =>
                            widget.onChangeMyRole?.call(PartnerPick.wife),
                      ),
                      Text(
                        widget.isEnglish
                            ? 'Automatically tagged when you tap ❤️'
                            : '※共有ルームで❤️を押すと自動で識別',
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              if (MonetizationService.enablePremiumSubscription &&
                  !widget.isPremium) ...[
                const SizedBox(height: 8),
                InkWell(
                  onTap: widget.onOpenPremium,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: double.infinity,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Text('👑 ', style: TextStyle(fontSize: 13)),
                        Expanded(
                          child: Text(
                            widget.isEnglish
                                ? 'Free slots: ${widget.favoriteSpots.length} / ${MonetizationService.freeMaxFavorites}'
                                : 'フリー保存枠: ${widget.favoriteSpots.length} / ${MonetizationService.freeMaxFavorites}件',
                            style: const TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                        Text(
                          widget.isEnglish ? 'Go Unlimited →' : '無制限にする ➔',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.bold,
                            color: colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        // 1段目：誰が気になるか ＆ 💮行ったよ！スタンプ帳の絞り込みチップ
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              SafeFilterChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  widget.isEnglish
                      ? 'All (${widget.favoriteSpots.length})'
                      : 'すべて (${widget.favoriteSpots.length})',
                ),
                selected: _selectedFilter == null && !_onlyVisitedFilter,
                onSelected: (_) => setState(() {
                  _selectedFilter = null;
                  _onlyVisitedFilter = false;
                }),
              ),
              const SizedBox(width: 6),
              SafeFilterChip(
                visualDensity: VisualDensity.compact,
                avatar: const Text('💮'),
                label: Text(
                  widget.isEnglish
                      ? 'Visited ($visitedCount)'
                      : '行ったよ！思い出 ($visitedCount)',
                ),
                selected: _onlyVisitedFilter,
                selectedColor: Colors.orange.shade100,
                onSelected: (val) => setState(() {
                  _onlyVisitedFilter = val;
                  if (val) _selectedFilter = null;
                }),
              ),
              if (widget.coupleRoomCode.isNotEmpty ||
                  widget.favoriteSpots.any((s) =>
                      s.pickedBy == PartnerPick.husband ||
                      s.pickedBy == PartnerPick.wife ||
                      s.pickedBy == PartnerPick.both)) ...[
                const SizedBox(width: 6),
                ...[
                  PartnerPick.husband,
                  PartnerPick.wife,
                  PartnerPick.both,
                ].map((pick) {
                  final count = widget.favoriteSpots
                      .where((s) => s.pickedBy == pick)
                      .length;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: SafeFilterChip(
                      visualDensity: VisualDensity.compact,
                      avatar: Text(pick.icon),
                      label: Text(
                        '${pick.localizedLabel(isEnglish: widget.isEnglish)} ($count)',
                      ),
                      selected: _selectedFilter == pick && !_onlyVisitedFilter,
                      onSelected: (_) {
                        setState(() {
                          _onlyVisitedFilter = false;
                          _selectedFilter =
                              _selectedFilter == pick ? null : pick;
                        });
                      },
                    ),
                  );
                }),
              ],
            ],
          ),
        ),

        // 2段目：ジャンル別フィルターボタン（食事処・観光地・温泉・公園など）
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
          child: Row(
            children: [
              SafeFilterChip(
                visualDensity: VisualDensity.compact,
                label: Text(
                  widget.isEnglish ? '📂 All Categories' : '📂 全ジャンル',
                ),
                selected: _selectedCategoryFilter == null,
                selectedColor: colorScheme.primaryContainer,
                onSelected: (_) => setState(() {
                  _selectedCategoryFilter = null;
                }),
              ),
              const SizedBox(width: 6),
              ...(widget.isEnglish
                      ? SpotCategory.inboundCategories
                      : SpotCategory.commercialCategories)
                  .map((cat) {
                final count = widget.favoriteSpots
                    .where((s) => s.category == cat)
                    .length;
                final isSelected = _selectedCategoryFilter == cat;
                return Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: SafeFilterChip(
                    visualDensity: VisualDensity.compact,
                    avatar: Text(cat.icon),
                    label: Text(
                      '${cat.localizedLabel(isEnglish: widget.isEnglish)} ($count)',
                    ),
                    selected: isSelected,
                    selectedColor: colorScheme.primaryContainer,
                    onSelected: (_) {
                      setState(() {
                        _selectedCategoryFilter = isSelected ? null : cat;
                      });
                    },
                  ),
                );
              }),
            ],
          ),
        ),

        // お気に入りカード一覧
        Expanded(
          child: filteredSpots.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _onlyVisitedFilter
                              ? Icons.verified_outlined
                              : Icons.favorite_border,
                          size: 56,
                          color: colorScheme.outline,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _onlyVisitedFilter
                              ? (widget.isEnglish
                                  ? 'No "Visited" Stamps Yet'
                                  : 'まだ「💮 行ったよ！」スタンプがありません')
                              : (widget.isEnglish
                                  ? 'No Saved Spots Yet'
                                  : 'まだ「行きたい！」スポットがありません'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _onlyVisitedFilter
                              ? (widget.isEnglish
                                  ? 'Tap "Visited!" on any spot you\'ve been to and keep a memory stamp with photos & notes.'
                                  : '実際にお出かけしたスポットの「💮 行ったよ！」ボタンを押すと、思い出スタンプ帳として記録されます！')
                              : (widget.isEnglish
                                  ? 'Tap the ❤️ button on any spot to save it here.\nSet a Sync Code (🔑) to back up your list or share with travel companions.'
                                  : '気になるスポットのハート❤️ボタンを押すと「行きたいリスト」に保存されます！\n（🔑合言葉を設定しておくと、機種変更時のデータ引き継ぎや家族・友達との共有にも使えて安心です）'),
                          textAlign: TextAlign.center,
                          style:
                              Theme.of(context).textTheme.bodyMedium?.copyWith(
                                    color: colorScheme.onSurfaceVariant,
                                  ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                  itemCount: filteredSpots.length,
                  itemBuilder: (context, index) {
                    final spot = filteredSpots[index];
                    return _buildFavoriteCard(context, spot);
                  },
                ),
        ),
      ],
    );
  }

  /// お気に入りスポット1件分のカードUI
  Widget _buildFavoriteCard(BuildContext context, OutingSpot spot) {
    final colorScheme = Theme.of(context).colorScheme;
    final pick = spot.pickedBy ?? PartnerPick.me;

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      elevation: 1.5,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () => widget.onOpenSpotDetail(spot),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ステータスバッジ ＆ 💮行ったよバッジ ＆ 削除ボタン
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (spot.isVisited)
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: Colors.orange.shade100,
                              borderRadius: BorderRadius.circular(20),
                              border:
                                  Border.all(color: Colors.deepOrange.shade300),
                            ),
                            child: Text(
                              widget.isEnglish
                                  ? '💮 Visited! ${spot.visitedDate} (${"★" * spot.visitedRating})'
                                  : '💮 行ったよ！ ${spot.visitedDate} (${"★" * spot.visitedRating})',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                                color: Colors.deepOrange.shade900,
                              ),
                            ),
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 10, vertical: 4),
                          decoration: BoxDecoration(
                            color: pick == PartnerPick.both
                                ? Colors.pink.shade50
                                : colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: pick == PartnerPick.both
                                  ? Colors.pink.shade200
                                  : Colors.transparent,
                            ),
                          ),
                          child: Text(
                            '${pick.icon} ${pick.localizedLabel(isEnglish: widget.isEnglish)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: pick == PartnerPick.both
                                  ? Colors.pink.shade800
                                  : colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                        if (widget.coupleRoomCode.isNotEmpty &&
                            pick != PartnerPick.both &&
                            pick != PartnerPick.me &&
                            pick != widget.myRole)
                          SafeActionChip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Text('✨'),
                            label: Text(
                              widget.isEnglish ? 'Me too!' : '私も行きたい！',
                              style: const TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            backgroundColor: Colors.pink.shade50,
                            onPressed: () {
                              widget.onUpdateFavorite(
                                spot,
                                PartnerPick.both,
                                spot.coupleNote,
                              );
                            },
                          ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: colorScheme.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '${spot.category.icon} ${spot.category.localizedLabel(isEnglish: widget.isEnglish)}',
                            style: const TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: widget.isEnglish ? 'Remove from Saved' : '候補から外す',
                    onPressed: () => widget.onRemoveFavorite(spot),
                    icon: const Icon(Icons.delete_outline, size: 20),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // タイトル・開催場所住所・所要時間
              Text(
                spot.title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 4),
              Text(
                '📍 ${spot.address}',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w500,
                    ),
              ),
              const SizedBox(height: 4),
              Row(
                children: [
                  Icon(
                    widget.isEnglish
                        ? Icons.directions_transit
                        : Icons.directions_car,
                    size: 16,
                    color: colorScheme.primary,
                  ),
                  const SizedBox(width: 4),
                  Text(
                    widget.isEnglish
                        ? '${spot.transitOrWalkLabel} (~${spot.distanceKm.toStringAsFixed(0)} km)'
                        : '${spot.driveTimeLabel}（約${spot.distanceKm.toStringAsFixed(0)}km）',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: colorScheme.primary,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Text(
                    spot.weatherText.split(' ').first,
                    style: const TextStyle(fontSize: 12),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              // 💮 行ったよ！思い出メモ＆写真アルバム（記録済みの場合に表示）
              if (spot.isVisited)
                VisitedMemoryBox(
                  spot: spot,
                  onEditTap: () => _showVisitedStampDialog(context, spot),
                  isEnglish: widget.isEnglish,
                ),

              // 💬 Googleマップのレビュー・評価枠（ある場合は別枠で表示）
              if (spot.hasGoogleReviewData) ...[
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: Colors.blue.shade50.withValues(alpha: 0.7),
                    borderRadius: BorderRadius.circular(10),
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
                              const Text('💬 ', style: TextStyle(fontSize: 14)),
                              Text(
                                widget.isEnglish
                                    ? 'Google Maps Reviews'
                                    : 'Googleマップのレビュー',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.blue.shade900,
                                ),
                              ),
                            ],
                          ),
                          if (spot.googleRatingBadgeText.isNotEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color: Colors.amber.shade100,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                spot.localizedGoogleRatingBadgeText(
                                  isEnglish: widget.isEnglish,
                                ),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.brown.shade900,
                                ),
                              ),
                            ),
                        ],
                      ),
                      if (spot.googleReviews.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        ...spot.googleReviews.take(2).map(
                              (rev) => Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  widget.isEnglish ? '• $rev' : '・$rev',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: Colors.blueGrey.shade900,
                                  ),
                                ),
                              ),
                            ),
                      ],
                    ],
                  ),
                ),
              ],

              // ひとことメモ欄
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.chat_bubble_outline,
                        size: 18, color: Colors.brown),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        spot.coupleNote.isEmpty
                            ? (widget.isEnglish
                                ? 'Add a quick note (e.g. Go on Saturday morning!)'
                                : 'ひとことメモを追加（例：土曜の午前中に出発しよう！）')
                            : spot.coupleNote,
                        style: TextStyle(
                          fontSize: 13,
                          color: spot.coupleNote.isEmpty
                              ? Colors.brown.shade400
                              : Colors.brown.shade900,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => _showEditFavoriteDialog(context, spot),
                      child: Text(widget.isEnglish ? 'Edit' : '編集'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),

              // 公式サイト・元記事リンクボタン
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final uri = Uri.parse(spot.officialWebUrl);
                      if (await canLaunchUrl(uri)) {
                        await launchUrl(uri,
                            mode: LaunchMode.externalApplication);
                      }
                    },
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      foregroundColor: colorScheme.primary,
                      side: BorderSide(
                          color: colorScheme.primary.withValues(alpha: 0.5)),
                    ),
                    icon: const Icon(Icons.open_in_new, size: 16),
                    label: Text(
                      widget.isEnglish
                          ? (spot.url.isNotEmpty
                              ? '🌐 Open ${spot.localizedSourceBadgeLabel(isEnglish: true)}'
                              : '🔍 Search on Google')
                          : (spot.url.isNotEmpty
                              ? '🌐 ${spot.sourceBadgeLabel}の元記事・公式を見る'
                              : '🔍 Webで最新情報を検索'),
                      style: const TextStyle(
                          fontSize: 12.5, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
              ),

              // 💮行ったよスタンプ ＆ メモ編集 ＆ LINE共有ボタン
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _showVisitedStampDialog(context, spot),
                      icon: const Text('💮', style: TextStyle(fontSize: 14)),
                      label: Text(
                        widget.isEnglish
                            ? (spot.isVisited ? 'Edit Memory' : 'Visited!')
                            : (spot.isVisited ? '思い出編集' : '行ったよ！'),
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _showEditFavoriteDialog(context, spot),
                      icon: const Icon(Icons.edit_note, size: 16),
                      label: Text(
                        widget.isEnglish ? 'Edit Note' : 'メモ編集',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(
                            text: spot.toShareText(isEnglish: widget.isEnglish),
                          ),
                        );
                        if (!context.mounted) return;
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              widget.isEnglish
                                  ? '📋 Spot details & map link copied!'
                                  : '📋 LINE等で送れる紹介テキスト＆マップURLをコピーしました！',
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.share, size: 16),
                      label: Text(
                        widget.isEnglish ? 'Share' : 'LINE共有',
                        style: const TextStyle(fontSize: 12),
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

  /// 💮 行ったよ！思い出スタンプ登録・編集ダイアログ（共通ダイアログ呼出）
  void _showVisitedStampDialog(BuildContext context, OutingSpot spot) {
    showVisitedStampEditorDialog(
      context: context,
      spot: spot,
      isEnglish: widget.isEnglish,
      onSave: (updated) {
        if (widget.onUpdateVisitedSpot != null) {
          widget.onUpdateVisitedSpot!(updated);
        }
      },
    );
  }

  /// 🎰 お気に入り候補の中からおみくじルーレット抽選（案D）
  void _showFavoritesRouletteDialog(BuildContext context) {
    final candidates =
        widget.favoriteSpots.where((s) => !s.isVisited).toList();
    final pool = candidates.isNotEmpty ? candidates : widget.favoriteSpots;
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
                      widget.isEnglish
                          ? 'Odekake Roulette!'
                          : 'おでかけナビ ルーレット！',
                    ),
                  ),
                ],
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    widget.isEnglish
                        ? 'Your random pick from Saved spots...'
                        : '行きたいリストから選ばれた今週末の行き先は…',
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
                        Text(picked.category.icon,
                            style: const TextStyle(fontSize: 36)),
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
                          widget.isEnglish
                              ? '📍 ${picked.address} (${picked.transitOrWalkLabel})'
                              : '📍 ${picked.address}（${picked.driveTimeLabel}）',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 12),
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
                  label: Text(widget.isEnglish ? 'Spin Again' : 'もう一度回す！'),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    widget.onOpenSpotDetail(picked);
                  },
                  child: Text(widget.isEnglish ? 'View Details' : '詳細を見る'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showEditFavoriteDialog(BuildContext context, OutingSpot spot) {
    var selectedPick = spot.pickedBy ?? PartnerPick.me;
    final choices = widget.coupleRoomCode.isNotEmpty
        ? [
            PartnerPick.me,
            PartnerPick.husband,
            PartnerPick.wife,
            PartnerPick.both,
          ]
        : [PartnerPick.me, PartnerPick.both];
    if (!choices.contains(selectedPick)) {
      choices.add(selectedPick);
    }
    final noteController = TextEditingController(text: spot.coupleNote);

    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                widget.isEnglish
                    ? 'Note & Status for "${spot.title}"'
                    : '「${spot.title}」のメモ・ステータス',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.isEnglish ? 'Status' : 'ステータス',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: choices.map((pick) {
                      return SafeChoiceChip(
                        avatar: Text(pick.icon),
                        label: Text(
                          pick.localizedLabel(isEnglish: widget.isEnglish),
                        ),
                        selected: selectedPick == pick,
                        onSelected: (_) {
                          setDialogState(() => selectedPick = pick);
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    widget.isEnglish ? 'Quick Note' : 'ひとことメモ',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: noteController,
                    maxLines: 2,
                    decoration: InputDecoration(
                      hintText: widget.isEnglish
                          ? 'e.g. Best to visit right when it opens!'
                          : '例：土曜のお昼に行きたい！レジャーシート持参で',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: Text(widget.isEnglish ? 'Cancel' : 'キャンセル'),
                ),
                FilledButton(
                  onPressed: () {
                    widget.onUpdateFavorite(
                      spot,
                      selectedPick,
                      noteController.text.trim(),
                    );
                    Navigator.of(dialogContext).pop();
                  },
                  child: Text(widget.isEnglish ? 'Save' : '保存する'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showRoomCodeDialog(BuildContext context) {
    final controller = TextEditingController(text: widget.coupleRoomCode);
    showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(
            widget.isEnglish
                ? '🔑 Cloud Backup & Sync Code'
                : '🔑 クラウド保存・共有の合言葉設定',
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.isEnglish
                    ? 'Set a Sync Code to back up your Saved spots, Trip Plans, and Visited stamps to the cloud. Enter the same code on another device to restore or share in real time.'
                    : '合言葉を設定してメモしておくと、行きたいリスト・旅のしおり・思い出スタンプがクラウドに保存されます。\n機種変更やブラウザの履歴削除でも消えず、別の端末から同じ合言葉を入れるだけで復元できます。家族・パートナー・友達とのリアルタイム共有にも使えます。',
                style: const TextStyle(fontSize: 13),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                decoration: InputDecoration(
                  labelText: widget.isEnglish ? 'Sync Code' : 'クラウド保存・共有の合言葉',
                  hintText: widget.isEnglish
                      ? 'e.g. pair-7k3m-9p2x'
                      : '例: pair-7k3m-9p2x',
                  border: const OutlineInputBorder(),
                ),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.auto_fix_high, size: 16),
                  label: Text(
                    widget.isEnglish
                        ? 'Generate Random Code'
                        : '専用の合言葉を自動発行する',
                  ),
                  onPressed: () {
                    controller.text = CoupleSyncService.generateRandomRoomCode();
                  },
                ),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.blue.shade50,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Icon(Icons.cloud_done_outlined,
                        size: 20, color: Colors.blue.shade800),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.isEnglish
                            ? 'Cloud auto-sync turns on once saved. Enter the same code on another device and tap Sync.'
                            : '合言葉を保存するとクラウド自動同期がONになります。機種変更先や家族のスマホでも同じ合言葉を入力して「今すぐ同期」を押してください。',
                        style: TextStyle(
                            fontSize: 11, color: Colors.blue.shade900),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: Text(widget.isEnglish ? 'Cancel' : 'キャンセル'),
            ),
            FilledButton(
              onPressed: () {
                if (controller.text.trim().isNotEmpty) {
                  widget.onRoomCodeChanged(controller.text.trim());
                }
                Navigator.of(dialogContext).pop();
              },
              child: Text(widget.isEnglish ? 'Save & Sync' : '設定＆同期'),
            ),
          ],
        );
      },
    );
  }
}
