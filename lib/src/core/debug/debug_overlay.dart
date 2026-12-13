import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../auth/cas_controller.dart';
import 'app_info.dart';
import 'debug_store.dart';

/// Top-level wrapper mounted inside [MaterialApp.router]'s `builder` so the
/// floating debugger stays above every route, drawer, and dialog.
class DebugOverlayHost extends ConsumerStatefulWidget {
  const DebugOverlayHost({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<DebugOverlayHost> createState() => _DebugOverlayHostState();
}

class _DebugOverlayHostState extends ConsumerState<DebugOverlayHost> {
  Offset? _bubbleOffset;
  Offset? _dragStartGlobal;
  Offset? _dragStartBubble;

  @override
  Widget build(BuildContext context) {
    final debug = ref.watch(debugProvider);
    if (!debug.developerMode) {
      return widget.child;
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final padding = MediaQuery.paddingOf(context);
        const bubbleSize = 48.0;
        final minX = padding.left + 8;
        final maxX = (constraints.maxWidth - padding.right - bubbleSize - 8)
            .clamp(minX, double.infinity);
        final minY = padding.top + 8;
        final maxY = (constraints.maxHeight - padding.bottom - bubbleSize - 8)
            .clamp(minY, double.infinity);

        final current = _bubbleOffset ?? Offset(maxX, (minY + maxY) * 0.68);
        final clamped = Offset(
          current.dx.clamp(minX, maxX),
          current.dy.clamp(minY, maxY),
        );

        return Stack(
          children: [
            widget.child,
            if (debug.panelOpen)
              Positioned.fill(
                child: Overlay(
                  initialEntries: [
                    OverlayEntry(
                      builder: (_) => _DebugPanelBackdrop(
                        onClose: () =>
                            ref.read(debugProvider.notifier).closePanel(),
                      ),
                    ),
                  ],
                ),
              ),
            if (!debug.panelOpen)
              Positioned(
                left: clamped.dx,
                top: clamped.dy,
                child: GestureDetector(
                  onPanDown: (details) {
                    _dragStartGlobal = details.globalPosition;
                    _dragStartBubble = clamped;
                  },
                  onPanStart: (details) {
                    _dragStartGlobal ??= details.globalPosition;
                    _dragStartBubble ??= clamped;
                  },
                  onPanUpdate: (details) {
                    final startGlobal = _dragStartGlobal;
                    final startBubble = _dragStartBubble;
                    if (startGlobal == null || startBubble == null) {
                      return;
                    }
                    final delta = details.globalPosition - startGlobal;
                    setState(() {
                      _bubbleOffset = Offset(
                        (startBubble.dx + delta.dx).clamp(minX, maxX),
                        (startBubble.dy + delta.dy).clamp(minY, maxY),
                      );
                    });
                  },
                  onPanEnd: (_) {
                    _dragStartGlobal = null;
                    _dragStartBubble = null;
                  },
                  onPanCancel: () {
                    _dragStartGlobal = null;
                    _dragStartBubble = null;
                  },
                  child: _FloatingDebugBubble(
                    count: debug.networkRecords.length,
                    opacity: debug.config.bubbleOpacity,
                    onTap: () => ref.read(debugProvider.notifier).openPanel(),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _FloatingDebugBubble extends StatelessWidget {
  const _FloatingDebugBubble({
    required this.count,
    required this.opacity,
    required this.onTap,
  });

  final int count;
  final double opacity;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Opacity(
      opacity: opacity,
      child: Material(
        elevation: 6,
        shape: const CircleBorder(),
        color: colors.inverseSurface,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox.square(
            dimension: 48,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Icon(
                  Icons.bug_report_outlined,
                  color: colors.onInverseSurface,
                  size: 22,
                ),
                if (count > 0)
                  Positioned(
                    right: 5,
                    top: 5,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 1,
                      ),
                      decoration: BoxDecoration(
                        color: colors.primary,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        count > 99 ? '99+' : '$count',
                        style: TextStyle(
                          color: colors.onPrimary,
                          fontSize: 9,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DebugPanelBackdrop extends ConsumerStatefulWidget {
  const _DebugPanelBackdrop({required this.onClose});

  final VoidCallback onClose;

  @override
  ConsumerState<_DebugPanelBackdrop> createState() =>
      _DebugPanelBackdropState();
}

class _DebugPanelBackdropState extends ConsumerState<_DebugPanelBackdrop> {
  int _tabIndex = 0;
  int? _expandedRecordId;
  final _probeController = TextEditingController(
    text: '/ydmh/pc/zdymh/pzxxList',
  );
  late final TextEditingController _casUrlController;
  late final TextEditingController _portalOriginController;
  bool _probing = false;
  String? _probeResult;
  String? _configFeedback;

  @override
  void initState() {
    super.initState();
    final config = ref.read(debugProvider).config;
    _casUrlController = TextEditingController(text: config.casLoginUrl);
    _portalOriginController = TextEditingController(text: config.portalOrigin);
  }

  @override
  void dispose() {
    _probeController.dispose();
    _casUrlController.dispose();
    _portalOriginController.dispose();
    super.dispose();
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) {
      return;
    }
    setState(() => _probeResult = '已复制到剪贴板');
  }

  Future<void> _runProbe() async {
    final path = _probeController.text.trim();
    if (path.isEmpty) {
      return;
    }
    setState(() {
      _probing = true;
      _probeResult = null;
    });
    try {
      final resp = await ref
          .read(casAuthProvider.notifier)
          .probePortalApi(path);
      if (!mounted) {
        return;
      }
      setState(() {
        _probing = false;
        _probeResult = 'HTTP ${resp.statusCode}\n${_prettyBody(resp.body)}';
      });
    } catch (exc) {
      if (!mounted) {
        return;
      }
      setState(() {
        _probing = false;
        _probeResult = '请求失败：$exc';
      });
    }
  }

  Future<void> _applyEndpoints() async {
    final casUrl = _casUrlController.text.trim();
    final portalOrigin = _portalOriginController.text.trim();
    if (casUrl.isEmpty || portalOrigin.isEmpty) {
      return;
    }
    final current = ref.read(debugProvider).config;
    await ref
        .read(debugProvider.notifier)
        .updateConfig(
          current.copyWith(casLoginUrl: casUrl, portalOrigin: portalOrigin),
        );
    if (!mounted) {
      return;
    }
    setState(() => _configFeedback = '已应用接口地址');
  }

  Future<void> _resetConfig() async {
    await ref.read(debugProvider.notifier).resetConfig();
    if (!mounted) {
      return;
    }
    final reset = ref.read(debugProvider).config;
    _casUrlController.text = reset.casLoginUrl;
    _portalOriginController.text = reset.portalOrigin;
    setState(() => _configFeedback = '已恢复默认配置');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final debug = ref.watch(debugProvider);
    final auth = ref.watch(casAuthProvider);

    return Material(
      color: colors.scrim.withValues(alpha: 0.45),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Align(
            alignment: Alignment.bottomCenter,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720, maxHeight: 620),
              child: Card(
                elevation: 8,
                clipBehavior: Clip.antiAlias,
                color: colors.surface,
                child: Column(
                  children: [
                    Container(
                      color: colors.surfaceContainerHighest,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.bug_report_outlined,
                            size: 18,
                            color: colors.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              '调试器 · $appVersionDisplay',
                              style: theme.textTheme.titleSmall,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: '清空记录',
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () {
                              ref.read(debugProvider.notifier).clearAll();
                              setState(() => _expandedRecordId = null);
                            },
                          ),
                          IconButton(
                            tooltip: '关闭开发者模式',
                            icon: const Icon(
                              Icons.power_settings_new,
                              size: 20,
                            ),
                            onPressed: () {
                              ref
                                  .read(debugProvider.notifier)
                                  .setDeveloperMode(false);
                            },
                          ),
                          IconButton(
                            tooltip: '收起',
                            icon: const Icon(Icons.close, size: 20),
                            onPressed: widget.onClose,
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
                      child: SegmentedButton<int>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: 0, label: Text('网络')),
                          ButtonSegment(value: 1, label: Text('认证')),
                          ButtonSegment(value: 2, label: Text('配置')),
                          ButtonSegment(value: 3, label: Text('日志')),
                        ],
                        selected: {_tabIndex},
                        onSelectionChanged: (set) {
                          setState(() => _tabIndex = set.first);
                        },
                      ),
                    ),
                    const Divider(height: 1),
                    Expanded(
                      child: switch (_tabIndex) {
                        0 => _buildNetworkTab(context, debug.networkRecords),
                        1 => _buildAuthTab(context, auth),
                        2 => _buildConfigTab(context, debug.config),
                        _ => _buildLogsTab(context, debug.logs),
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNetworkTab(
    BuildContext context,
    List<DebugNetworkRecord> records,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (records.isEmpty) {
      return Center(
        child: Text(
          '暂无网络请求记录',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(8),
      itemCount: records.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final rec = records[index];
        final expanded = _expandedRecordId == rec.id;
        final statusLabel = rec.error != null
            ? 'ERR'
            : '${rec.statusCode ?? '-'}';
        final statusColor = rec.error != null || (rec.statusCode ?? 500) >= 400
            ? colors.error
            : (rec.statusCode ?? 200) >= 300
            ? colors.tertiary
            : colors.primary;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () {
                setState(() {
                  _expandedRecordId = expanded ? null : rec.id;
                });
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: statusColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(4),
                      ),
                      child: Text(
                        '${rec.method} $statusLabel',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: statusColor,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        rec.url,
                        style: theme.textTheme.bodySmall,
                        maxLines: expanded ? 4 : 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${rec.durationMs}ms',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (expanded)
              Container(
                margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: colors.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Text(
                          _formatClock(rec.timestamp),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () {
                            final dump = [
                              '${rec.method} ${rec.url}',
                              'Status: $statusLabel (${rec.durationMs}ms)',
                              if (rec.requestBody != null)
                                'Request Body:\n${rec.requestBody}',
                              if (rec.responseHeaders.isNotEmpty)
                                'Response Headers:\n${rec.responseHeaders}',
                              if (rec.responseBody != null)
                                'Response Body:\n${_prettyBody(rec.responseBody!)}',
                              if (rec.error != null) 'Error:\n${rec.error}',
                            ].join('\n\n');
                            _copyText(dump);
                          },
                          icon: const Icon(Icons.copy_outlined, size: 14),
                          label: const Text('复制'),
                        ),
                      ],
                    ),
                    if (rec.error != null)
                      SelectableText(
                        rec.error!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.error,
                          fontFamily: 'monospace',
                        ),
                      ),
                    if (rec.responseBody != null &&
                        rec.responseBody!.isNotEmpty)
                      SelectableText(
                        _prettyBody(rec.responseBody!),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: 'monospace',
                          fontSize: 11,
                        ),
                        maxLines: 24,
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }

  Widget _buildAuthTab(BuildContext context, CasAuthState auth) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final session = auth.session;
    final profile = auth.profile;

    final infoLines = <String>[
      '版本：$appVersionDisplay ($appBuildDate)',
      '学号：${auth.displayUsername ?? '未登录'}',
      '本地加密凭据：${auth.hasSavedCredentials ? '已保存' : '无'}',
      if (session != null) ...[
        'TGT：${session.tgcCookieName} (${session.isExpired ? '已过期' : '有效'})',
        '签发：${_formatClock(session.issuedAt)} / 失效：${_formatClock(session.expiresAt)}',
      ],
      '门户状态：${auth.connectionStatus.name} ${auth.connectionMessage ?? ''}',
      if (auth.portalToken != null) 'Portal Token：${_mask(auth.portalToken!)}',
      if (profile != null) '姓名：${profile.name ?? '-'}',
    ];

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: colors.surfaceContainerLow,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SelectableText(
            infoLines.join('\n'),
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              height: 1.5,
            ),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: () async {
                try {
                  await ref
                      .read(casAuthProvider.notifier)
                      .checkPortalConnection();
                } catch (_) {}
              },
              child: const Text('检查门户连接'),
            ),
            OutlinedButton(
              onPressed: () {
                ref.read(casAuthProvider.notifier).refreshSession();
              },
              child: const Text('强制续签 TGT'),
            ),
            if (profile != null && profile.rawData.isNotEmpty)
              OutlinedButton(
                onPressed: () {
                  _copyText(
                    const JsonEncoder.withIndent('  ').convert(profile.rawData),
                  );
                },
                child: const Text('复制原始用户 JSON'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _probeController,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                ),
                decoration: const InputDecoration(
                  isDense: true,
                  labelText: '门户接口探测 (GET)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              onPressed: _probing ? null : _runProbe,
              child: _probing
                  ? const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('请求'),
            ),
          ],
        ),
        if (_probeResult != null) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: colors.surfaceContainerLow,
              borderRadius: BorderRadius.circular(8),
            ),
            child: SelectableText(
              _probeResult!,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: 'monospace',
                fontSize: 11,
              ),
              maxLines: 18,
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildConfigTab(BuildContext context, DebugConfig config) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final notifier = ref.read(debugProvider.notifier);

    final hintDescription = config.unlockHintStartTap == 0
        ? '不显示提前提示'
        : '第 ${config.unlockHintStartTap} 次开始提示（最后 ${config.unlockTapCount - config.unlockHintStartTap} 次）';

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        _StepperRow(
          title: '触发开发者模式点击次数',
          subtitle: '范围 6–30 次',
          valueText: '${config.unlockTapCount} 次',
          onDecrement: config.unlockTapCount > 6
              ? () => notifier.updateConfig(
                  config.copyWith(unlockTapCount: config.unlockTapCount - 1),
                )
              : null,
          onIncrement: config.unlockTapCount < 30
              ? () => notifier.updateConfig(
                  config.copyWith(unlockTapCount: config.unlockTapCount + 1),
                )
              : null,
        ),
        const Divider(height: 1),
        _StepperRow(
          title: '提示起始点击序号',
          subtitle: hintDescription,
          valueText: '${config.unlockHintStartTap}',
          onDecrement: config.unlockHintStartTap > 0
              ? () => notifier.updateConfig(
                  config.copyWith(
                    unlockHintStartTap: config.unlockHintStartTap - 1,
                  ),
                )
              : null,
          onIncrement: config.unlockHintStartTap < config.unlockTapCount
              ? () => notifier.updateConfig(
                  config.copyWith(
                    unlockHintStartTap: config.unlockHintStartTap + 1,
                  ),
                )
              : null,
        ),
        const Divider(height: 1),
        _StepperRow(
          title: '网络超时',
          subtitle: 'CAS 与门户单次请求超时',
          valueText: '${config.httpTimeoutSeconds}s',
          onDecrement: config.httpTimeoutSeconds > 3
              ? () => notifier.updateConfig(
                  config.copyWith(
                    httpTimeoutSeconds: config.httpTimeoutSeconds - 1,
                  ),
                )
              : null,
          onIncrement: config.httpTimeoutSeconds < 60
              ? () => notifier.updateConfig(
                  config.copyWith(
                    httpTimeoutSeconds: config.httpTimeoutSeconds + 1,
                  ),
                )
              : null,
        ),
        const Divider(height: 1),
        _StepperRow(
          title: 'TGT 有效期',
          subtitle: '本地判定自动续签时长',
          valueText: '${config.tgtLifetimeHours}h',
          onDecrement: config.tgtLifetimeHours > 1
              ? () => notifier.updateConfig(
                  config.copyWith(
                    tgtLifetimeHours: config.tgtLifetimeHours - 1,
                  ),
                )
              : null,
          onIncrement: config.tgtLifetimeHours < 24
              ? () => notifier.updateConfig(
                  config.copyWith(
                    tgtLifetimeHours: config.tgtLifetimeHours + 1,
                  ),
                )
              : null,
        ),
        const Divider(height: 1),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('悬浮球透明度', style: theme.textTheme.bodyMedium),
                    Text(
                      '${(config.bubbleOpacity * 100).round()}%',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 170,
                child: Slider(
                  value: config.bubbleOpacity,
                  min: 0.3,
                  max: 1.0,
                  divisions: 7,
                  onChanged: (value) {
                    notifier.updateConfig(
                      config.copyWith(bubbleOpacity: value),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        const SizedBox(height: 10),
        TextField(
          controller: _casUrlController,
          style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
          decoration: const InputDecoration(
            isDense: true,
            labelText: 'CAS 登录地址',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _portalOriginController,
          style: theme.textTheme.bodySmall?.copyWith(fontFamily: 'monospace'),
          decoration: const InputDecoration(
            isDense: true,
            labelText: '门户基础地址',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            FilledButton.tonal(
              onPressed: _applyEndpoints,
              child: const Text('应用地址'),
            ),
            OutlinedButton(
              onPressed: _resetConfig,
              child: const Text('恢复默认配置'),
            ),
          ],
        ),
        if (_configFeedback != null) ...[
          const SizedBox(height: 8),
          Text(
            _configFeedback!,
            style: theme.textTheme.bodySmall?.copyWith(color: colors.primary),
          ),
        ],
      ],
    );
  }

  Widget _buildLogsTab(BuildContext context, List<DebugLogEntry> logs) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    if (logs.isEmpty) {
      return Center(
        child: Text(
          '暂无日志',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
          ),
        ),
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.all(spaceSmall),
      itemCount: logs.length,
      itemBuilder: (context, index) {
        final item = logs[index];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3, horizontal: 4),
          child: SelectableText(
            '[${_formatClock(item.timestamp)}] [${item.tag}] ${item.message}',
            style: theme.textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              fontSize: 11,
            ),
          ),
        );
      },
    );
  }

  static String _formatClock(DateTime dt) {
    final local = dt.toLocal();
    final h = local.hour.toString().padLeft(2, '0');
    final m = local.minute.toString().padLeft(2, '0');
    final s = local.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  static String _mask(String value) {
    if (value.length <= 12) {
      return '***';
    }
    return '${value.substring(0, 6)}...${value.substring(value.length - 4)}';
  }

  static String _prettyBody(String raw) {
    final trimmed = raw.trim();
    if (trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(trimmed);
        return const JsonEncoder.withIndent('  ').convert(decoded);
      } catch (_) {
        return raw;
      }
    }
    return raw;
  }
}

class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.title,
    required this.subtitle,
    required this.valueText,
    required this.onDecrement,
    required this.onIncrement,
  });

  final String title;
  final String subtitle;
  final String valueText;
  final VoidCallback? onDecrement;
  final VoidCallback? onIncrement;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.bodyMedium),
                Text(
                  subtitle,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onDecrement,
            icon: const Icon(Icons.remove_circle_outline, size: 20),
          ),
          SizedBox(
            width: 44,
            child: Text(
              valueText,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          IconButton(
            onPressed: onIncrement,
            icon: const Icon(Icons.add_circle_outline, size: 20),
          ),
        ],
      ),
    );
  }
}
