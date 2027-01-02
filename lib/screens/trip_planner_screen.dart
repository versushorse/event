// 家族の旅のしおり＆スケジュール作成画面（大阪・名古屋などの県外旅行＆週末ドライブ対応）
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../models/outing_spot.dart';
import '../services/gemini_service.dart';
import '../services/monetization_service.dart';
import '../widgets/safe_chips.dart';

class TripPlannerScreen extends StatefulWidget {
  final List<TripPlan> tripPlans;
  final int selectedTripIndex;
  final ValueChanged<int> onSelectTrip;
  final ValueChanged<List<TripPlan>> onUpdateTrips;
  final String coupleRoomCode;
  final VoidCallback onTriggerSync;
  final bool isPremium;
  final VoidCallback? onOpenPremium;
  final bool isEnglish;

  const TripPlannerScreen({
    super.key,
    required this.tripPlans,
    required this.selectedTripIndex,
    required this.onSelectTrip,
    required this.onUpdateTrips,
    required this.coupleRoomCode,
    required this.onTriggerSync,
    this.isPremium = false,
    this.onOpenPremium,
    this.isEnglish = false,
  });

  @override
  State<TripPlannerScreen> createState() => _TripPlannerScreenState();
}

class _TripPlannerScreenState extends State<TripPlannerScreen> {
  int _selectedDay = 1;
  bool _isGeneratingAi = false;

  TripPlan get _currentPlan {
    if (widget.tripPlans.isEmpty) {
      return TripPlan(
        id: 'empty',
        title: widget.isEnglish ? 'New Trip Plan' : '新しい旅のしおり',
        subtitle: '',
        totalDays: 1,
        items: const [],
        updatedAtMs: 0,
      );
    }
    final idx = widget.selectedTripIndex.clamp(0, widget.tripPlans.length - 1);
    return widget.tripPlans[idx];
  }

  void _saveUpdatedPlan(TripPlan updated) {
    final list = List<TripPlan>.from(widget.tripPlans);
    if (list.isEmpty) {
      list.add(updated);
    } else {
      final idx = widget.selectedTripIndex.clamp(0, list.length - 1);
      list[idx] = updated;
    }
    widget.onUpdateTrips(list);
  }

  Future<void> _launchWebUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            widget.isEnglish
                ? '🌐 URL copied to clipboard!'
                : '🌐 URLをコピーしました！ブラウザに貼り付けて開けます',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    if (widget.tripPlans.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('📒', style: TextStyle(fontSize: 52)),
              const SizedBox(height: 12),
              Text(
                widget.isEnglish ? 'No Trip Plans Yet' : 'まだ旅のしおりがありません',
                style: const TextStyle(
                    fontSize: 18, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                widget.isEnglish
                    ? 'Create your Japan itinerary day by day.\nYou can also tap "Add to Trip" from any spot.'
                    : '家族のお出かけや旅行のスケジュールを自由に作成できます。\nスポット詳細から「しおりに追加」することもできます。',
                style: TextStyle(
                  fontSize: 13,
                  color: colorScheme.onSurfaceVariant,
                  height: 1.5,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                onPressed: () => _showCreateNewPlanDialog(context),
                icon: const Icon(Icons.add),
                label: Text(
                  widget.isEnglish ? 'Create New Trip Plan' : '新しいしおりを作成',
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: widget.onTriggerSync,
                icon: const Icon(Icons.sync),
                label: Text(widget.isEnglish ? 'Sync Devices' : 'スマホ間で同期'),
              ),
            ],
          ),
        ),
      );
    }

    final plan = _currentPlan;
    final activeDay = _selectedDay.clamp(1, plan.totalDays);
    final dayItems =
        plan.items.where((i) => i.dayNumber == activeDay).toList();

    return Column(
      children: [
        // 上部ヘッダー：しおり選択 ＆ 新規作成・AI作成・共有バー
        Container(
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                Colors.orange.shade50,
                Colors.amber.shade50,
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: Colors.orange.shade200),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // しおり切り替えドロップダウン ＆ 同期ボタン
              Row(
                children: [
                  const Text('📒', style: TextStyle(fontSize: 24)),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<int>(
                        isExpanded: true,
                        value: widget.selectedTripIndex
                            .clamp(0, (widget.tripPlans.length - 1).clamp(0, 99)),
                        items: List.generate(widget.tripPlans.length, (i) {
                          final p = widget.tripPlans[i];
                          return DropdownMenuItem<int>(
                            value: i,
                            child: Text(
                              p.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          );
                        }),
                        onChanged: (val) {
                          if (val != null) {
                            setState(() => _selectedDay = 1);
                            widget.onSelectTrip(val);
                          }
                        },
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: widget.isEnglish
                        ? 'Edit title & days'
                        : 'しおりタイトル・日数を編集',
                    onPressed: () => _showEditPlanHeaderDialog(context, plan),
                    icon: const Icon(Icons.edit_outlined, size: 20),
                  ),
                  IconButton(
                    tooltip: widget.isEnglish ? 'Sync devices' : 'スマホ間で同期',
                    onPressed: widget.onTriggerSync,
                    icon: const Icon(Icons.sync, size: 20),
                  ),
                ],
              ),
              if (plan.subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    plan.subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: Colors.brown.shade700,
                    ),
                  ),
                ),

              // アクションボタン群（新規しおり / AI自動生成 / LINE共有 / TimeTree・カレンダー）
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  SafeActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: Text(
                      widget.isEnglish ? 'New Plan' : '新しいしおり',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () => _showCreateNewPlanDialog(context),
                  ),
                  SafeActionChip(
                    avatar: _isGeneratingAi
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('🤖'),
                    label: Text(
                      widget.isEnglish
                          ? (_isGeneratingAi
                              ? 'Generating...'
                              : 'AI Trip Planner')
                          : (_isGeneratingAi ? 'AI作成中...' : 'AIで旅行プラン作成'),
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    backgroundColor: Colors.amber.shade100,
                    onPressed: _isGeneratingAi
                        ? null
                        : () => _showAiGeneratorSheet(context),
                  ),
                  SafeActionChip(
                    avatar: Text(widget.isEnglish ? '📅' : '🌲'),
                    label: Text(
                      widget.isEnglish
                          ? 'Add to Calendar'
                          : 'TimeTree・カレンダー連携',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    backgroundColor: Colors.teal.shade50,
                    onPressed: () =>
                        _showCalendarAndTimeTreeSheet(context, plan, activeDay),
                  ),
                  SafeActionChip(
                    avatar: const Icon(Icons.share, size: 15),
                    label: Text(
                      widget.isEnglish ? 'Copy Share Text' : 'LINE共有コピー',
                      style: const TextStyle(fontSize: 12),
                    ),
                    onPressed: () {
                      Clipboard.setData(
                          ClipboardData(
                              text: plan.toShareText(
                                  isEnglish: widget.isEnglish)));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            widget.isEnglish
                                ? '📋 Trip plan copied to clipboard!'
                                : '📋 旅のしおり全文をコピーしました！LINEやメモ帳にそのまま貼り付けられます',
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // アフィリエイト予約連携バー（PR表記付き）
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 5, vertical: 2),
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: Colors.brown.shade700,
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
                    if (widget.isEnglish) ...[
                      SafeActionChip(
                        avatar: const Text('🎟️', style: TextStyle(fontSize: 12)),
                        label: const Text('Klook Tours',
                            style: TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Colors.white,
                        onPressed: () => _launchWebUrl(
                          AffiliateLinkBuilder.buildKlookUrl('${plan.title} Japan'),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SafeActionChip(
                        avatar: const Text('🏨', style: TextStyle(fontSize: 12)),
                        label: const Text('Booking.com',
                            style: TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Colors.white,
                        onPressed: () => _launchWebUrl(
                          AffiliateLinkBuilder.buildBookingUrl(plan.title),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SafeActionChip(
                        avatar: const Text('📶', style: TextStyle(fontSize: 12)),
                        label: const Text('Japan eSIM',
                            style: TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Colors.white,
                        onPressed: () => _launchWebUrl(
                          AffiliateLinkBuilder.buildJapanEsimUrl(),
                        ),
                      ),
                    ] else ...[
                      SafeActionChip(
                        avatar: const Text('🏨', style: TextStyle(fontSize: 12)),
                        label: const Text('じゃらんで宿を探す',
                            style: TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Colors.white,
                        onPressed: () => _launchWebUrl(
                          AffiliateLinkBuilder.buildJalanUrl(plan.title),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SafeActionChip(
                        avatar: const Text('🎟️', style: TextStyle(fontSize: 12)),
                        label: const Text('アソビューで割引体験',
                            style: TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Colors.white,
                        onPressed: () => _launchWebUrl(
                          AffiliateLinkBuilder.buildAsoviewUrl(plan.title),
                        ),
                      ),
                      const SizedBox(width: 6),
                      SafeActionChip(
                        avatar: const Text('🛎️', style: TextStyle(fontSize: 12)),
                        label: const Text('楽天トラベル',
                            style: TextStyle(fontSize: 11.5)),
                        visualDensity: VisualDensity.compact,
                        backgroundColor: Colors.white,
                        onPressed: () => _launchWebUrl(
                          AffiliateLinkBuilder.buildRakutenTravelUrl(plan.title),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),

        // Day 1 / Day 2 / Day 3... タブバー ＋ 「＋予定を追加」ボタン
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (int d = 1; d <= plan.totalDays; d++)
                        Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: SafeChoiceChip(
                            label: Text(
                              'Day $d (${plan.items.where((i) => i.dayNumber == d).length})',
                              style: TextStyle(
                                fontWeight: activeDay == d
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                              ),
                            ),
                            selected: activeDay == d,
                            onSelected: (_) =>
                                setState(() => _selectedDay = d),
                          ),
                        ),
                      SafeActionChip(
                        avatar: const Icon(Icons.add, size: 15),
                        label: Text(
                          widget.isEnglish ? 'Add Day' : '日数を追加',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        onPressed: () {
                          final newDays = (plan.totalDays + 1).clamp(1, 10);
                          _saveUpdatedPlan(plan.copyWith(totalDays: newDays));
                          setState(() => _selectedDay = newDays);
                        },
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              FilledButton.icon(
                onPressed: () =>
                    _showAddOrEditItemDialog(context, plan, activeDay, null),
                icon: const Icon(Icons.add_task, size: 18),
                label: Text(
                  widget.isEnglish ? 'Add Activity' : '予定を追加',
                  style: const TextStyle(fontSize: 12.5),
                ),
              ),
            ],
          ),
        ),

        // タイムライン一覧
        Expanded(
          child: dayItems.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.event_note_outlined,
                            size: 52, color: colorScheme.outline),
                        const SizedBox(height: 10),
                        Text(
                          widget.isEnglish
                              ? 'No activities for Day $activeDay yet'
                              : 'Day $activeDay の予定がまだありません',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          widget.isEnglish
                              ? 'Tap "Add Activity" to build your schedule, or use "AI Trip Planner" to generate a Japan itinerary automatically.'
                              : '右上の「＋予定を追加」から自由に時間や場所を入れるか、「🤖 AIで旅行プラン作成」から大阪・名古屋などのモデルコースを作れます！',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 14),
                        FilledButton.icon(
                          onPressed: () => _showAddOrEditItemDialog(
                              context, plan, activeDay, null),
                          icon: const Icon(Icons.add),
                          label: Text(
                            widget.isEnglish
                                ? 'Add Activity to Day $activeDay'
                                : 'Day $activeDay に予定を追加する',
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 28),
                  itemCount: dayItems.length,
                  itemBuilder: (context, idx) {
                    final item = dayItems[idx];
                    return _buildTimelineItemCard(
                      context,
                      plan: plan,
                      item: item,
                      indexInDay: idx,
                      totalInDay: dayItems.length,
                    );
                  },
                ),
        ),
      ],
    );
  }

  /// 1コマ分のタイムライン予定カード
  Widget _buildTimelineItemCard(
    BuildContext context, {
    required TripPlan plan,
    required TripScheduleItem item,
    required int indexInDay,
    required int totalInDay,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () =>
            _showAddOrEditItemDialog(context, plan, item.dayNumber, item),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // 左側：時刻 ＆ 種別アイコン
              Column(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      item.timeText,
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                        color: colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(item.type.icon, style: const TextStyle(fontSize: 24)),
                ],
              ),
              const SizedBox(width: 12),

              // 中央：タイトル・場所・メモ・リンク
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        item.type.localizedLabel(isEnglish: widget.isEnglish),
                        style: const TextStyle(
                            fontSize: 10.5, fontWeight: FontWeight.w600),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      item.title,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    if (item.location.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      InkWell(
                        onTap: () {
                          final q = Uri.encodeComponent(
                              '${item.title} ${item.location}');
                          _launchWebUrl(
                              'https://www.google.com/maps/search/?api=1&query=$q');
                        },
                        child: Row(
                          children: [
                            Icon(Icons.place_outlined,
                                size: 14, color: colorScheme.primary),
                            const SizedBox(width: 3),
                            Expanded(
                              child: Text(
                                item.location,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colorScheme.primary,
                                  decoration: TextDecoration.underline,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (item.memo.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.amber.shade50,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          '💬 ${item.memo}',
                          style: TextStyle(
                            fontSize: 12,
                            color: Colors.brown.shade800,
                          ),
                        ),
                      ),
                    ],
                    if (item.url.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      TextButton.icon(
                        style: TextButton.styleFrom(
                          padding: EdgeInsets.zero,
                          minimumSize: const Size(0, 26),
                          visualDensity: VisualDensity.compact,
                        ),
                        onPressed: () => _launchWebUrl(item.url),
                        icon: const Icon(Icons.open_in_new, size: 14),
                        label: Text(
                          widget.isEnglish ? 'Open Official Site' : '公式ページを開く',
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                    ],
                  ],
                ),
              ),

              // 右側：上下並び替え・編集・削除ボタン
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (indexInDay > 0)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: widget.isEnglish ? 'Move up' : '上へ移動',
                      icon: const Icon(Icons.keyboard_arrow_up, size: 20),
                      onPressed: () => _moveItem(plan, item, -1),
                    ),
                  if (indexInDay < totalInDay - 1)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: widget.isEnglish ? 'Move down' : '下へ移動',
                      icon: const Icon(Icons.keyboard_arrow_down, size: 20),
                      onPressed: () => _moveItem(plan, item, 1),
                    ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: widget.isEnglish ? 'Delete' : '削除',
                    icon: const Icon(Icons.delete_outline,
                        size: 18, color: Colors.grey),
                    onPressed: () {
                      final updatedItems = plan.items
                          .where((e) => e.id != item.id)
                          .toList();
                      _saveUpdatedPlan(plan.copyWith(items: updatedItems));
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// 同じDayの中で予定の順番を上下に入れ替える
  void _moveItem(TripPlan plan, TripScheduleItem item, int delta) {
    final dayItems =
        plan.items.where((i) => i.dayNumber == item.dayNumber).toList();
    final idx = dayItems.indexWhere((i) => i.id == item.id);
    if (idx < 0) return;
    final newIdx = idx + delta;
    if (newIdx < 0 || newIdx >= dayItems.length) return;

    final swapped = dayItems[newIdx];
    final allItems = List<TripScheduleItem>.from(plan.items);
    final posA = allItems.indexWhere((i) => i.id == item.id);
    final posB = allItems.indexWhere((i) => i.id == swapped.id);
    if (posA >= 0 && posB >= 0) {
      allItems[posA] = swapped;
      allItems[posB] = item;
      _saveUpdatedPlan(plan.copyWith(items: allItems));
    }
  }

  /// 予定の追加・編集ダイアログ
  void _showAddOrEditItemDialog(
    BuildContext context,
    TripPlan plan,
    int defaultDay,
    TripScheduleItem? existing,
  ) {
    final timeCtrl =
        TextEditingController(text: existing?.timeText ?? '10:00');
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final locCtrl = TextEditingController(text: existing?.location ?? '');
    final memoCtrl = TextEditingController(text: existing?.memo ?? '');
    final urlCtrl = TextEditingController(text: existing?.url ?? '');
    TripItemType selectedType = existing?.type ?? TripItemType.sightseeing;
    int selectedDay = existing?.dayNumber ?? defaultDay;

    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                widget.isEnglish
                    ? (existing == null ? '✏️ Add Activity' : '✏️ Edit Activity')
                    : (existing == null ? '✏️ 予定を追加' : '✏️ 予定を編集'),
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 何日目の予定か ＆ 時刻
                    Row(
                      children: [
                        DropdownButton<int>(
                          value: selectedDay.clamp(1, plan.totalDays),
                          items: List.generate(plan.totalDays, (i) {
                            final d = i + 1;
                            return DropdownMenuItem(
                              value: d,
                              child: Text('Day $d'),
                            );
                          }),
                          onChanged: (val) {
                            if (val != null) {
                              setDialogState(() => selectedDay = val);
                            }
                          },
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            controller: timeCtrl,
                            decoration: InputDecoration(
                              labelText: widget.isEnglish
                                  ? 'Time (e.g. 09:30)'
                                  : '時刻（例: 09:30）',
                              isDense: true,
                              suffixIcon: IconButton(
                                icon: const Icon(Icons.access_time, size: 18),
                                onPressed: () async {
                                  final picked = await showTimePicker(
                                    context: context,
                                    initialTime: const TimeOfDay(
                                        hour: 10, minute: 0),
                                  );
                                  if (picked != null) {
                                    final hh = picked.hour
                                        .toString()
                                        .padLeft(2, '0');
                                    final mm = picked.minute
                                        .toString()
                                        .padLeft(2, '0');
                                    timeCtrl.text = '$hh:$mm';
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // アイコン種別選択
                    Text(
                      widget.isEnglish
                          ? 'Category / Transport:'
                          : 'ジャンル・移動手段:',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: TripItemType.values.map((t) {
                        final isSel = selectedType == t;
                        return SafeChoiceChip(
                          label: Text(
                            '${t.icon} ${t.localizedLabel(isEnglish: widget.isEnglish)}',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          selected: isSel,
                          visualDensity: VisualDensity.compact,
                          onSelected: (_) =>
                              setDialogState(() => selectedType = t),
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 10),

                    TextField(
                      controller: titleCtrl,
                      decoration: InputDecoration(
                        labelText: widget.isEnglish
                            ? 'Title (required)'
                            : '予定タイトル（必須）',
                        hintText: widget.isEnglish
                            ? 'e.g. Senso-ji Temple / Shinkansen to Kyoto / Ramen Lunch'
                            : '例: ジブリパーク / 新幹線で名古屋へ / たこ焼きランチ',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),

                    TextField(
                      controller: locCtrl,
                      decoration: InputDecoration(
                        labelText: widget.isEnglish
                            ? 'Location / Station (optional)'
                            : '場所・駅・住所（任意・地図連動）',
                        hintText: widget.isEnglish
                            ? 'e.g. Shibuya Station / Kyoto'
                            : '例: 名古屋駅 / 大阪市港区 / 道頓堀',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),

                    TextField(
                      controller: memoCtrl,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: widget.isEnglish
                            ? 'Note / Booking Info (optional)'
                            : 'ひとことメモ・予約情報（任意）',
                        hintText: widget.isEnglish
                            ? 'e.g. Timed entry booked for 11:00!'
                            : '例: 11:00入場予約済み！お土産もここで買う',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 10),

                    TextField(
                      controller: urlCtrl,
                      decoration: InputDecoration(
                        labelText: widget.isEnglish
                            ? 'Reference URL (optional)'
                            : '参考URL（任意）',
                        hintText: 'https://...',
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: Text(widget.isEnglish ? 'Cancel' : 'キャンセル'),
                ),
                FilledButton(
                  onPressed: () {
                    final title = titleCtrl.text.trim();
                    if (title.isEmpty) return;

                    final newItem = TripScheduleItem(
                      id: existing?.id ??
                          'item_${DateTime.now().microsecondsSinceEpoch}',
                      dayNumber: selectedDay,
                      timeText: timeCtrl.text.trim().isEmpty
                          ? '10:00'
                          : timeCtrl.text.trim(),
                      title: title,
                      type: selectedType,
                      location: locCtrl.text.trim(),
                      memo: memoCtrl.text.trim(),
                      url: urlCtrl.text.trim(),
                    );

                    final list = List<TripScheduleItem>.from(plan.items);
                    if (existing != null) {
                      final idx = list.indexWhere((i) => i.id == existing.id);
                      if (idx >= 0) list[idx] = newItem;
                    } else {
                      list.add(newItem);
                      // 時刻順に自動整列
                      list.sort((a, b) {
                        final cmpDay = a.dayNumber.compareTo(b.dayNumber);
                        if (cmpDay != 0) return cmpDay;
                        return a.timeText.compareTo(b.timeText);
                      });
                    }

                    _saveUpdatedPlan(plan.copyWith(items: list));
                    setState(() => _selectedDay = selectedDay);
                    Navigator.of(dialogCtx).pop();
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

  bool _canCreateAdditionalTrip(BuildContext context) {
    if (!MonetizationService.enablePremiumSubscription ||
        widget.isPremium ||
        widget.tripPlans.length < MonetizationService.freeMaxTrips) {
      return true;
    }
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          widget.isEnglish ? '👑 Multiple Trip Plans' : '👑 旅のしおり複数作成',
        ),
        content: Text(
          widget.isEnglish
              ? 'Free plan supports up to ${MonetizationService.freeMaxTrips} trip plans. Upgrade to Premium for unlimited plans.'
              : 'フリープランでは旅のしおりは${MonetizationService.freeMaxTrips}冊まで作成できます（既存のしおりの編集・日程追加は自由に行えます）。\n\nファミリープレミアムにアップグレードすると、旅行ごとに無制限でしおりを作成できます！',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(widget.isEnglish ? 'Close' : '閉じる'),
          ),
          FilledButton(
            onPressed: () {
              Navigator.of(ctx).pop();
              widget.onOpenPremium?.call();
            },
            child: Text(widget.isEnglish ? 'View Premium' : 'プレミアムを見る'),
          ),
        ],
      ),
    );
    return false;
  }

  /// 新しい空のしおりを作成するダイアログ
  void _showCreateNewPlanDialog(BuildContext context) {
    if (!_canCreateAdditionalTrip(context)) return;
    final titleCtrl = TextEditingController();
    final subCtrl = TextEditingController();
    int days = 2;

    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                widget.isEnglish
                    ? '📒 Create New Trip Plan'
                    : '📒 新しい旅のしおりを作成',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: widget.isEnglish ? 'Plan Title' : 'しおりのタイトル',
                      hintText: widget.isEnglish
                          ? 'e.g. 🗼 Tokyo & Kyoto 5-Day Trip'
                          : '例: 🏯 来週の大阪・名古屋旅行 / 🚗 日曜ドライブ',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: subCtrl,
                    decoration: InputDecoration(
                      labelText: widget.isEnglish
                          ? 'Subtitle / Dates (optional)'
                          : 'サブタイトル・日程メモ（任意）',
                      hintText: widget.isEnglish
                          ? 'e.g. Apr 10–14 (4 nights)'
                          : '例: 11/14〜11/16（2泊3日）',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Text(
                        widget.isEnglish ? 'Days: ' : '旅行の日数: ',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<int>(
                        value: days,
                        items: [1, 2, 3, 4, 5]
                            .map((d) => DropdownMenuItem(
                                  value: d,
                                  child: Text(
                                    widget.isEnglish
                                        ? (d == 1 ? '1 Day' : '$d Days')
                                        : (d == 1 ? '日帰り (1日)' : '$d日間'),
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setDialogState(() => days = v);
                        },
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: Text(widget.isEnglish ? 'Cancel' : 'キャンセル'),
                ),
                FilledButton(
                  onPressed: () {
                    final title = titleCtrl.text.trim().isEmpty
                        ? (widget.isEnglish
                            ? '✈️ Japan Trip Plan'
                            : '✈️ 家族のお出かけしおり')
                        : titleCtrl.text.trim();
                    final nowMs = DateTime.now().millisecondsSinceEpoch;
                    final newPlan = TripPlan(
                      id: 'trip_$nowMs',
                      title: title,
                      subtitle: subCtrl.text.trim(),
                      totalDays: days,
                      items: const [],
                      updatedAtMs: nowMs,
                    );
                    final updated = List<TripPlan>.from(widget.tripPlans)
                      ..insert(0, newPlan);
                    widget.onUpdateTrips(updated);
                    widget.onSelectTrip(0);
                    setState(() => _selectedDay = 1);
                    Navigator.of(dialogCtx).pop();
                  },
                  child: Text(widget.isEnglish ? 'Create' : '作成する'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// しおりのタイトルや日数を編集・削除するダイアログ
  void _showEditPlanHeaderDialog(BuildContext context, TripPlan plan) {
    final titleCtrl = TextEditingController(text: plan.title);
    final subCtrl = TextEditingController(text: plan.subtitle);
    int days = plan.totalDays;

    showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              title: Text(
                widget.isEnglish ? '📒 Edit Trip Plan' : '📒 しおり情報の編集',
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: titleCtrl,
                    decoration: InputDecoration(
                      labelText: widget.isEnglish ? 'Plan Title' : 'しおりのタイトル',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: subCtrl,
                    decoration: InputDecoration(
                      labelText: widget.isEnglish
                          ? 'Subtitle / Dates'
                          : 'サブタイトル・日程メモ',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(widget.isEnglish ? 'Days: ' : '日数: '),
                      DropdownButton<int>(
                        value: days.clamp(1, 10),
                        items: List.generate(
                          7,
                          (i) => DropdownMenuItem(
                            value: i + 1,
                            child: Text(
                              widget.isEnglish
                                  ? '${i + 1} ${i == 0 ? "Day" : "Days"}'
                                  : '${i + 1}日間',
                            ),
                          ),
                        ),
                        onChanged: (v) {
                          if (v != null) setDialogState(() => days = v);
                        },
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Colors.red),
                  onPressed: () {
                    final list = List<TripPlan>.from(widget.tripPlans)
                      ..removeWhere((p) => p.id == plan.id);
                    widget.onUpdateTrips(list);
                    widget.onSelectTrip(0);
                    Navigator.of(dialogCtx).pop();
                  },
                  child: Text(
                    widget.isEnglish ? 'Delete Plan' : 'このしおりを削除',
                  ),
                ),
                TextButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: Text(widget.isEnglish ? 'Cancel' : 'キャンセル'),
                ),
                FilledButton(
                  onPressed: () {
                    _saveUpdatedPlan(
                      plan.copyWith(
                        title: titleCtrl.text.trim().isEmpty
                            ? plan.title
                            : titleCtrl.text.trim(),
                        subtitle: subCtrl.text.trim(),
                        totalDays: days,
                      ),
                    );
                    Navigator.of(dialogCtx).pop();
                  },
                  child: Text(widget.isEnglish ? 'Save' : '保存'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// 🤖 AIで旅行プラン（大阪・名古屋や全国どこでも）を自動作成するシート
  void _showAiGeneratorSheet(BuildContext context) {
    if (!_canCreateAdditionalTrip(context)) return;
    final themeCtrl = TextEditingController(
      text: widget.isEnglish
          ? 'Tokyo & Kyoto (Shibuya, Senso-ji, Fushimi Inari, Ramen)'
          : '大阪・名古屋 家族旅行（USJ・海遊館・ジブリパーク・名古屋めし）',
    );
    int days = 3;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) {
        return StatefulBuilder(
          builder: (context, setSheetState) {
            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                4,
                20,
                MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.isEnglish
                        ? '🤖 AI Japan Trip Planner'
                        : '🤖 AI旅行しおりメーカー（全国どこでもOK！）',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.isEnglish
                        ? 'Enter destinations, foods, or themes you want to explore. You can freely edit the itinerary afterward.'
                        : '行き先や「ここに行きたい・これ食べたい」を入力すると、AIがお出かけ・旅行タイムスケジュールを自動作成します（作成後に手動で自由に変更できます！）',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: widget.isEnglish
                        ? [
                            SafeActionChip(
                              label: const Text('🗼 Tokyo & Kyoto 3 Days',
                                  style: TextStyle(fontSize: 11.5)),
                              onPressed: () {
                                themeCtrl.text =
                                    'Tokyo & Kyoto (Shibuya, Senso-ji, Fushimi Inari, Ramen)';
                                setSheetState(() => days = 3);
                              },
                            ),
                            SafeActionChip(
                              label: const Text('🏯 Kyoto & Osaka 2 Days',
                                  style: TextStyle(fontSize: 11.5)),
                              onPressed: () {
                                themeCtrl.text =
                                    'Kyoto & Osaka (Arashiyama, Dotonbori, Street Food)';
                                setSheetState(() => days = 2);
                              },
                            ),
                            SafeActionChip(
                              label: const Text('🗻 Tokyo & Mt. Fuji 2 Days',
                                  style: TextStyle(fontSize: 11.5)),
                              onPressed: () {
                                themeCtrl.text =
                                    'Tokyo & Mt. Fuji (Kawaguchiko, Onsen, Shinkansen)';
                                setSheetState(() => days = 2);
                              },
                            ),
                          ]
                        : [
                            SafeActionChip(
                              label: const Text('🏯 大阪＆名古屋 3日間',
                                  style: TextStyle(fontSize: 11.5)),
                              onPressed: () {
                                themeCtrl.text =
                                    '大阪・名古屋 家族旅行（USJ・海遊館・道頓堀・ジブリパーク・名古屋めし）';
                                setSheetState(() => days = 3);
                              },
                            ),
                            SafeActionChip(
                              label: const Text('🎡 大阪満喫 2日間（USJ＆海遊館）',
                                  style: TextStyle(fontSize: 11.5)),
                              onPressed: () {
                                themeCtrl.text =
                                    '大阪家族旅行（USJ・海遊館・道頓堀たこ焼き・串カツ）';
                                setSheetState(() => days = 2);
                              },
                            ),
                            SafeActionChip(
                              label: const Text('🏰 名古屋満喫 2日間（ジブリ＆レゴランド）',
                                  style: TextStyle(fontSize: 11.5)),
                              onPressed: () {
                                themeCtrl.text =
                                    '名古屋家族旅行（ジブリパーク・レゴランド・名古屋港水族館・ひつまぶし）';
                                setSheetState(() => days = 2);
                              },
                            ),
                          ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: themeCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      labelText: widget.isEnglish
                          ? 'Destinations, Foods & Themes'
                          : '行き先・やりたいこと・食べたいもの',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        widget.isEnglish ? 'Duration: ' : '旅行日数: ',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(width: 8),
                      DropdownButton<int>(
                        value: days,
                        items: [1, 2, 3, 4, 5]
                            .map((d) => DropdownMenuItem(
                                  value: d,
                                  child: Text(
                                    widget.isEnglish
                                        ? '$d ${d == 1 ? "Day" : "Days"}'
                                        : '$d日間',
                                  ),
                                ))
                            .toList(),
                        onChanged: (v) {
                          if (v != null) setSheetState(() => days = v);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final query = themeCtrl.text.trim();
                        Navigator.of(sheetCtx).pop();
                        setState(() => _isGeneratingAi = true);
                        try {
                          final generated = await GeminiOutingService
                              .generateCustomTripPlanWithAi(
                            destinationAndTheme: query,
                            totalDays: days,
                            isEnglish: widget.isEnglish,
                          );
                          final updated =
                              List<TripPlan>.from(widget.tripPlans)
                                ..insert(0, generated);
                          widget.onUpdateTrips(updated);
                          widget.onSelectTrip(0);
                          if (!mounted) return;
                          setState(() {
                            _selectedDay = 1;
                            _isGeneratingAi = false;
                          });
                          ScaffoldMessenger.of(this.context).showSnackBar(
                            SnackBar(
                              content: Text(
                                widget.isEnglish
                                    ? '✨ Created "${generated.title}"! Tap any item to edit.'
                                    : '✨「${generated.title}」を作成しました！タップして自由に編集できます',
                              ),
                            ),
                          );
                        } finally {
                          if (mounted) {
                            setState(() => _isGeneratingAi = false);
                          }
                        }
                      },
                      icon: const Icon(Icons.auto_awesome),
                      label: Text(
                        widget.isEnglish
                            ? 'Generate Trip Plan!'
                            : 'この条件で旅のしおりを自動作成！',
                      ),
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

  /// 🌲 TimeTree ＆ Googleカレンダー連携シート（案E）
  void _showCalendarAndTimeTreeSheet(
    BuildContext context,
    TripPlan plan,
    int activeDay,
  ) {
    DateTime selectedDate = DateTime.now().add(const Duration(days: 7));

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
                    widget.isEnglish
                        ? '📅 Add to Calendar & Share'
                        : '🌲 TimeTree ＆ カレンダー連携',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    widget.isEnglish
                        ? 'Copy your formatted itinerary or export Day $activeDay straight to Google Calendar.'
                        : 'TimeTreeは外部アプリからの直接書き込みが非公開のため、以下の2つの方法でカンタンに連携できます！',
                    style: const TextStyle(fontSize: 12.5),
                  ),
                  const SizedBox(height: 12),

                  // 出発日の指定
                  Row(
                    children: [
                      const Icon(Icons.calendar_today, size: 18),
                      const SizedBox(width: 8),
                      Text(
                        widget.isEnglish
                            ? 'Day 1 Date: $dateStr'
                            : 'Day 1 の日付: $dateStr',
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const Spacer(),
                      TextButton(
                        onPressed: () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: selectedDate,
                            firstDate: DateTime.now()
                                .subtract(const Duration(days: 30)),
                            lastDate:
                                DateTime.now().add(const Duration(days: 365)),
                          );
                          if (picked != null) {
                            setSheetState(() => selectedDate = picked);
                          }
                        },
                        child: Text(widget.isEnglish ? 'Change Date' : '日付を変更'),
                      ),
                    ],
                  ),
                  const Divider(),

                  // 方法1：TimeTree用に整形コピー ＆ TimeTreeを開く
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: CircleAvatar(
                      backgroundColor: const Color(0xFFE8F5E9),
                      child: Text(
                        widget.isEnglish ? '📋' : '🌲',
                        style: const TextStyle(fontSize: 20),
                      ),
                    ),
                    title: Text(
                      widget.isEnglish
                          ? '① Copy Itinerary Text'
                          : '① TimeTree用にスケジュールをコピー',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: Text(
                      widget.isEnglish
                          ? 'Copies times, locations & notes for easy pasting into any app.'
                          : '時間・場所・メモを綺麗にコピーします。そのままTimeTreeの予定メモ欄に貼り付けられます！',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: FilledButton.tonal(
                      onPressed: () {
                        Clipboard.setData(
                          ClipboardData(
                            text: plan.toShareText(isEnglish: widget.isEnglish),
                          ),
                        );
                        Navigator.of(sheetCtx).pop();
                        ScaffoldMessenger.of(this.context).showSnackBar(
                          SnackBar(
                            content: Text(
                              widget.isEnglish
                                  ? '📋 Itinerary copied to clipboard!'
                                  : '🌲 TimeTree用にしおりをコピーしました！TimeTreeアプリを開いて貼り付けできます',
                            ),
                          ),
                        );
                      },
                      child: Text(widget.isEnglish ? 'Copy' : 'コピー'),
                    ),
                  ),
                  const SizedBox(height: 6),

                  // 方法2：Googleカレンダーに登録（TimeTreeのOSカレンダー表示と自動連動）
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const CircleAvatar(
                      backgroundColor: Color(0xFFE3F2FD),
                      child: Text('📅', style: TextStyle(fontSize: 20)),
                    ),
                    title: Text(
                      widget.isEnglish
                          ? '② Add Day $activeDay to Google Calendar'
                          : '② カレンダーに Day $activeDay の予定を一括登録',
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 14),
                    ),
                    subtitle: Text(
                      widget.isEnglish
                          ? 'Opens Google Calendar with Day $activeDay details pre-filled.'
                          : 'Googleカレンダーに追加します（TimeTreeで「OSカレンダーを表示」をONにしていればTimeTreeにも自動表示されます！）',
                      style: const TextStyle(fontSize: 12),
                    ),
                    trailing: FilledButton(
                      onPressed: () {
                        final calUrl = plan.toGoogleCalendarUrl(
                          selectedDate,
                          dayFilter: activeDay,
                        );
                        Navigator.of(sheetCtx).pop();
                        _launchWebUrl(calUrl);
                      },
                      child: Text(widget.isEnglish ? 'Add' : '登録する'),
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
}
