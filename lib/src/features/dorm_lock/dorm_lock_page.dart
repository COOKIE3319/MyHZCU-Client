import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/debug/debug_store.dart';
import 'dorm_lock_controller.dart';
import 'dorm_lock_models.dart';

/// Dormitory BLE smart lock page following the hand-drawn layout:
/// - Top key card (`我的钥匙` + room name + subtle building watermark)
/// - Center circular 「开锁」 action button with animated ripple state
/// - Technical diagnostics shown only when Developer Mode is enabled
class DormLockPage extends ConsumerStatefulWidget {
  const DormLockPage({super.key});

  @override
  ConsumerState<DormLockPage> createState() => _DormLockPageState();
}

class _DormLockPageState extends ConsumerState<DormLockPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(dormLockProvider.notifier).ensureKeys();
      }
    });
  }

  @override
  void dispose() {
    _pulseController.dispose();
    super.dispose();
  }

  void _syncPulse(DormLockPhase phase) {
    final shouldPulse =
        phase == DormLockPhase.scanning ||
        phase == DormLockPhase.connecting ||
        phase == DormLockPhase.unlocking ||
        phase == DormLockPhase.closing;
    if (shouldPulse) {
      if (!_pulseController.isAnimating) {
        _pulseController.repeat();
      }
    } else if (_pulseController.isAnimating) {
      _pulseController.stop();
      _pulseController.reset();
    }
  }

  Future<void> _showKeyPicker(List<DormLockKey> keys, String? activeId) async {
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    '选择钥匙',
                    style: Theme.of(sheetContext).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              for (final key in keys)
                ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: Text(key.displayName),
                  trailing: key.keyId == activeId
                      ? Icon(
                          Icons.check,
                          color: Theme.of(sheetContext).colorScheme.primary,
                        )
                      : null,
                  onTap: () {
                    ref.read(dormLockProvider.notifier).selectKey(key.keyId);
                    Navigator.of(sheetContext).pop();
                  },
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(dormLockProvider);
    final developerMode = ref.watch(
      debugProvider.select((d) => d.developerMode),
    );
    _syncPulse(state.phase);

    final activeKey = state.activeKey;
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('寝室门锁'),
        actions: [
          IconButton(
            tooltip: '刷新钥匙',
            icon: state.isSyncingKeys
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.refresh),
            onPressed: state.isSyncingKeys || state.isBusy
                ? null
                : () => ref.read(dormLockProvider.notifier).refreshKeys(),
          ),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(
              spaceMedium,
              spaceMedium,
              spaceMedium,
              spaceExtraLarge,
            ),
            child: Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 520,
                  minHeight: (constraints.maxHeight - 48).clamp(0, 760),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DormKeyCard(
                      activeKey: activeKey,
                      keyCount: state.keys.length,
                      isLoading: state.isSyncingKeys,
                      onTap: state.keys.length > 1
                          ? () => _showKeyPicker(state.keys, activeKey?.keyId)
                          : (activeKey == null && !state.isSyncingKeys
                                ? () => ref
                                      .read(dormLockProvider.notifier)
                                      .refreshKeys()
                                : null),
                    ),
                    const SizedBox(height: 52),
                    Center(
                      child: _UnlockCircleButton(
                        state: state,
                        pulse: _pulseController,
                        onPressed: () =>
                            ref.read(dormLockProvider.notifier).unlock(),
                      ),
                    ),
                    const SizedBox(height: 20),
                    SizedBox(
                      height: 28,
                      child: Center(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          child: state.statusMessage != null
                              ? Text(
                                  state.statusMessage!,
                                  key: ValueKey(state.statusMessage),
                                  textAlign: TextAlign.center,
                                  style: Theme.of(context).textTheme.bodyMedium
                                      ?.copyWith(
                                        color:
                                            state.phase == DormLockPhase.error
                                            ? colors.error
                                            : colors.onSurfaceVariant,
                                        fontWeight: FontWeight.w500,
                                      ),
                                )
                              : const SizedBox.shrink(),
                        ),
                      ),
                    ),
                    if (developerMode) ...[
                      const SizedBox(height: 24),
                      _DeveloperLockPanel(
                        state: state,
                        onHoldSecondsChanged: (v) => ref
                            .read(dormLockProvider.notifier)
                            .setHoldSeconds(v),
                      ),
                    ],
                    const SizedBox(height: 36),
                    const _DormLockNotes(),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DormLockNotes extends StatelessWidget {
  const _DormLockNotes();

  static const _notes = [
    '1. 成均、云栖楼寝室暂无蓝牙开锁，您可以直接使用校园卡/一码通开锁。',
    '2. 若获取钥匙失败，可能是钉钉绑定的手机号与微信小程序「城室密钥」不一致，请确认号码一致后再开锁。',
    '3. 本程序获取到钥匙后，会在本地离线加密保存，您可以在无网络情况下进行蓝牙开锁。',
  ];

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: Theme.of(context).colorScheme.onSurfaceVariant,
      height: 1.55,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < _notes.length; i++) ...[
            if (i > 0) const SizedBox(height: 6),
            Text(_notes[i], style: style),
          ],
        ],
      ),
    );
  }
}

class _DormKeyCard extends StatelessWidget {
  const _DormKeyCard({
    required this.activeKey,
    required this.keyCount,
    required this.isLoading,
    this.onTap,
  });

  final DormLockKey? activeKey;
  final int keyCount;
  final bool isLoading;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      color: colors.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: colors.outlineVariant),
      ),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 126,
          child: Stack(
            children: [
              Positioned(
                right: 10,
                bottom: -6,
                child: IgnorePointer(
                  child: CustomPaint(
                    size: const Size(120, 108),
                    painter: _BuildingWatermarkPainter(
                      color: colors.primary.withValues(alpha: 0.11),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Text(
                          '我的钥匙',
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (keyCount > 1) ...[
                          const SizedBox(width: 6),
                          Icon(
                            Icons.unfold_more,
                            size: 18,
                            color: colors.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                    if (activeKey != null)
                      Text(
                        activeKey!.displayName,
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    else
                      Text(
                        isLoading ? '获取中...' : '未获取到钥匙',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: colors.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _UnlockCircleButton extends StatelessWidget {
  const _UnlockCircleButton({
    required this.state,
    required this.pulse,
    required this.onPressed,
  });

  final DormLockState state;
  final Animation<double> pulse;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    const successColor = Color(0xFF16A34A);

    final (
      Color accent,
      Color fill,
      IconData icon,
      String label,
    ) = switch (state.phase) {
      DormLockPhase.idle => (
        colors.primary,
        colors.primaryContainer.withValues(alpha: 0.45),
        Icons.lock_outline_rounded,
        '开锁',
      ),
      DormLockPhase.scanning => (
        colors.primary,
        colors.primaryContainer.withValues(alpha: 0.65),
        Icons.bluetooth_searching_rounded,
        '搜索中',
      ),
      DormLockPhase.connecting => (
        colors.primary,
        colors.primaryContainer.withValues(alpha: 0.65),
        Icons.bluetooth_connected_rounded,
        '连接中',
      ),
      DormLockPhase.unlocking => (
        colors.primary,
        colors.primaryContainer.withValues(alpha: 0.75),
        Icons.lock_open_rounded,
        '开锁中',
      ),
      DormLockPhase.unlocked => (
        successColor,
        successColor.withValues(alpha: 0.14),
        Icons.lock_open_rounded,
        state.countdownSeconds > 0 ? '${state.countdownSeconds}s' : '已开锁',
      ),
      DormLockPhase.closing => (
        colors.primary,
        colors.primaryContainer.withValues(alpha: 0.6),
        Icons.lock_outline_rounded,
        '关锁中',
      ),
      DormLockPhase.closed => (
        colors.primary,
        colors.primaryContainer.withValues(alpha: 0.45),
        Icons.lock_rounded,
        '已关锁',
      ),
      DormLockPhase.error => (
        colors.error,
        colors.errorContainer.withValues(alpha: 0.45),
        Icons.lock_outline_rounded,
        '重试',
      ),
    };

    return SizedBox.square(
      dimension: 224,
      child: Stack(
        alignment: Alignment.center,
        children: [
          AnimatedBuilder(
            animation: pulse,
            builder: (context, _) {
              if (!pulse.isAnimating) {
                return const SizedBox.shrink();
              }
              final scale = 0.78 + pulse.value * 0.28;
              final opacity = (1.0 - pulse.value) * 0.35;
              return Transform.scale(
                scale: scale,
                child: Container(
                  width: 196,
                  height: 196,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: accent.withValues(alpha: opacity),
                      width: 3,
                    ),
                  ),
                ),
              );
            },
          ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            width: 172,
            height: 172,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: fill,
              border: Border.all(color: accent, width: 2.5),
              boxShadow: [
                BoxShadow(
                  color: accent.withValues(alpha: 0.18),
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Material(
              type: MaterialType.transparency,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: state.isBusy ? null : onPressed,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(icon, size: 46, color: accent),
                    const SizedBox(height: 8),
                    Text(
                      label,
                      style: textTheme.titleLarge?.copyWith(
                        color: accent,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeveloperLockPanel extends StatelessWidget {
  const _DeveloperLockPanel({
    required this.state,
    required this.onHoldSecondsChanged,
  });

  final DormLockState state;
  final ValueChanged<int> onHoldSecondsChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final key = state.activeKey;

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '开发者信息',
              style: textTheme.titleSmall?.copyWith(
                color: colors.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            if (key != null) ...[
              _devRow(context, '蓝牙 ID', key.bluetoothId),
              _devRow(context, 'Key ID', key.keyId),
              _devRow(context, '账号', key.loginName),
              _devRow(context, '固件版本', key.hardVersion),
              _devRow(context, '有效期', '${key.createTime} → ${key.expireTime}'),
            ] else
              Text(
                '暂无钥匙参数',
                style: textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Text(
                  '自动关锁延迟',
                  style: textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const Spacer(),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: state.holdSeconds > 1
                      ? () => onHoldSecondsChanged(state.holdSeconds - 1)
                      : null,
                  icon: const Icon(Icons.remove_circle_outline, size: 18),
                ),
                Text(
                  '${state.holdSeconds} 秒',
                  style: textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  onPressed: state.holdSeconds < 60
                      ? () => onHoldSecondsChanged(state.holdSeconds + 1)
                      : null,
                  icon: const Icon(Icons.add_circle_outline, size: 18),
                ),
              ],
            ),
            if (state.devLogs.isNotEmpty) ...[
              const Divider(height: 16),
              for (final line in state.devLogs.take(8))
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 1.5),
                  child: Text(
                    line,
                    style: textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      fontSize: 11,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _devRow(BuildContext context, String label, String value) {
    final textTheme = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                fontSize: 11.5,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Subtle architectural dormitory silhouette watermark for the top key card.
class _BuildingWatermarkPainter extends CustomPainter {
  const _BuildingWatermarkPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeJoin = StrokeJoin.round;

    final fill = Paint()
      ..color = color.withValues(alpha: color.a * 0.5)
      ..style = PaintingStyle.fill;

    // Main dorm tower
    final mainRect = Rect.fromLTWH(
      size.width * 0.14,
      size.height * 0.12,
      size.width * 0.44,
      size.height * 0.88,
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(
        mainRect,
        topLeft: const Radius.circular(6),
        topRight: const Radius.circular(6),
      ),
      stroke,
    );

    // Side wing
    final wingRect = Rect.fromLTWH(
      size.width * 0.58,
      size.height * 0.34,
      size.width * 0.34,
      size.height * 0.66,
    );
    canvas.drawRRect(
      RRect.fromRectAndCorners(wingRect, topRight: const Radius.circular(6)),
      stroke,
    );

    // Windows grid on main tower
    for (var r = 0; r < 4; r++) {
      for (var c = 0; c < 2; c++) {
        final wx = mainRect.left + 10 + c * 18;
        final wy = mainRect.top + 14 + r * 18;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(wx, wy, 10, 10),
            const Radius.circular(2),
          ),
          fill,
        );
      }
    }

    // Windows on side wing
    for (var r = 0; r < 3; r++) {
      final wx = wingRect.left + 12;
      final wy = wingRect.top + 12 + r * 18;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(wx, wy, 16, 10),
          const Radius.circular(2),
        ),
        fill,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _BuildingWatermarkPainter oldDelegate) =>
      oldDelegate.color != color;
}
