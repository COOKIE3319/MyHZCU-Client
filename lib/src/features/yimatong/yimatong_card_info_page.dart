import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'yimatong_codec.dart';
import 'yimatong_controller.dart';
import 'yimatong_models.dart';

/// Displays decoded virtual campus card details for the active 一码通 QR code.
class YimatongCardInfoPage extends ConsumerWidget {
  const YimatongCardInfoPage({super.key});

  String _formatDateTime(DateTime dt) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} '
        '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  Future<void> _copyValue(
    BuildContext context,
    String label,
    String value,
  ) async {
    if (value.isEmpty) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: value));
    if (!context.mounted) {
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.hideCurrentSnackBar();
    messenger?.showSnackBar(
      SnackBar(
        content: Text('已复制$label'),
        duration: const Duration(milliseconds: 1400),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(yimatongProvider);
    final YimatongUserInfo? info = state.userInfo;
    final YimatongCardSnapshot? card = state.cardSnapshot ?? state.cachedSeed;
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('卡片信息'),
        actions: [
          IconButton(
            tooltip: '刷新二维码',
            icon: const Icon(Icons.refresh),
            onPressed: state.isLoading || state.isRefreshing
                ? null
                : () => ref.read(yimatongProvider.notifier).refreshQrCode(),
          ),
        ],
      ),
      body: card == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.credit_card_off_outlined,
                      size: 48,
                      color: colorScheme.outline,
                    ),
                    const SizedBox(height: 12),
                    Text('暂无可解码的虚拟卡信息', style: textTheme.titleMedium),
                    const SizedBox(height: 16),
                    FilledButton.tonal(
                      onPressed: () =>
                          ref.read(yimatongProvider.notifier).load(),
                      child: const Text('重新加载'),
                    ),
                  ],
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                _HeaderCard(
                  name: info?.accName.isNotEmpty == true
                      ? info!.accName
                      : card.accName,
                  perCode: info?.perCode.isNotEmpty == true
                      ? info!.perCode
                      : card.percode,
                  department: info?.accDepName ?? '',
                  balance: info?.balance,
                  disableDate: info?.disableDate,
                  isOffline: state.isOffline,
                ),
                const SizedBox(height: 16),
                _SectionCard(
                  title: '虚拟卡字段',
                  children: [
                    _InfoRow(
                      label: '账号 (accNum)',
                      value: card.accNum,
                      mono: true,
                      onTap: () => _copyValue(context, '账号', card.accNum),
                    ),
                    _InfoRow(
                      label: '卡物理号 (cardSid)',
                      value: card.cardSid,
                      mono: true,
                      onTap: () => _copyValue(context, '卡物理号', card.cardSid),
                    ),
                    if (card.cardSidStd.isNotEmpty)
                      _InfoRow(
                        label: '标准卡号',
                        value: card.cardSidStd,
                        mono: true,
                        onTap: () =>
                            _copyValue(context, '标准卡号', card.cardSidStd),
                      ),
                    _InfoRow(
                      label: '卡账户号 (cardAccNum)',
                      value: card.cardAccNum,
                      mono: true,
                      onTap: () => _copyValue(context, '卡账户号', card.cardAccNum),
                    ),
                    _InfoRow(
                      label: '认证流水号 (authNum)',
                      value: card.authNum,
                      mono: true,
                      onTap: () => _copyValue(context, '认证流水号', card.authNum),
                    ),
                    _InfoRow(
                      label: '签发时间',
                      value:
                          '${_formatDateTime(card.issuedAt)} (${card.unixTime})',
                      mono: true,
                      onTap: () =>
                          _copyValue(context, '时间戳', '${card.unixTime}'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _SectionCard(
                  title: '协议与校验',
                  children: [
                    _InfoRow(
                      label: '格式版本 / 类型',
                      value: 'v${card.version} · type ${card.type}',
                    ),
                    _InfoRow(
                      label: '密钥参数',
                      value:
                          'agentId ${card.agentId} · clientId ${card.clientId} (${card.clientCode})',
                      mono: true,
                    ),
                    _InfoRow(
                      label: 'CRC-16 校验',
                      value:
                          '${card.crcGiven} · ${card.crcMatch ? '校验通过' : '不匹配 (${card.crcCalc})'}',
                      valueColor: card.crcMatch
                          ? const Color(0xFF15803D)
                          : colorScheme.error,
                    ),
                    _InfoRow(
                      label: '离线生成缓存',
                      value: state.hasOfflineCache ? '已保存' : '未保存',
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Card.outlined(
                  margin: EdgeInsets.zero,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 12, 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                '二维码原始载荷',
                                style: textTheme.titleSmall?.copyWith(
                                  color: colorScheme.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                            TextButton.icon(
                              onPressed: () =>
                                  _copyValue(context, '原始载荷', card.rawQrCode),
                              icon: const Icon(Icons.copy_outlined, size: 16),
                              label: const Text('复制'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        SelectableText(
                          card.rawQrCode,
                          style: textTheme.bodySmall?.copyWith(
                            fontFamily: 'monospace',
                            height: 1.45,
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

class _HeaderCard extends StatelessWidget {
  const _HeaderCard({
    required this.name,
    required this.perCode,
    required this.department,
    required this.balance,
    required this.disableDate,
    required this.isOffline,
  });

  final String name;
  final String perCode;
  final String department;
  final String? balance;
  final String? disableDate;
  final bool isOffline;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card.filled(
      margin: EdgeInsets.zero,
      color: colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name.isEmpty ? perCode : name,
                    style: textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isOffline
                        ? colorScheme.tertiaryContainer
                        : colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    isOffline ? '离线生成' : '在线实时码',
                    style: textTheme.labelMedium?.copyWith(
                      color: isOffline
                          ? colorScheme.onTertiaryContainer
                          : colorScheme.onPrimaryContainer,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (perCode.isNotEmpty) perCode,
                if (department.isNotEmpty) department,
              ].join(' · '),
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
            if ((balance != null && balance!.isNotEmpty) ||
                (disableDate != null && disableDate!.isNotEmpty)) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 16,
                runSpacing: 6,
                children: [
                  if (balance != null && balance!.isNotEmpty)
                    Text(
                      '卡余额：$balance 元',
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  if (disableDate != null && disableDate!.isNotEmpty)
                    Text(
                      '有效期至：$disableDate',
                      style: textTheme.bodyMedium?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Card.outlined(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              title,
              style: textTheme.titleSmall?.copyWith(
                color: colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < children.length; i++) ...[
              if (i > 0)
                Divider(
                  height: 1,
                  color: colorScheme.outlineVariant.withValues(alpha: 0.5),
                ),
              children[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.mono = false,
    this.valueColor,
    this.onTap,
  });

  final String label;
  final String value;
  final bool mono;
  final Color? valueColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 132,
              child: Text(
                label,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                value,
                textAlign: TextAlign.end,
                style: textTheme.bodyMedium?.copyWith(
                  fontFamily: mono ? 'monospace' : null,
                  color: valueColor ?? colorScheme.onSurface,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
