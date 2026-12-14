import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../services/service_catalog.dart';
import 'yimatong_controller.dart';

/// Compact Home card showing the campus card balance with a quick QR shortcut,
/// styled identically to [HomeScheduleCard].
class HomeYimatongBalanceCard extends ConsumerStatefulWidget {
  const HomeYimatongBalanceCard({super.key});

  @override
  ConsumerState<HomeYimatongBalanceCard> createState() =>
      _HomeYimatongBalanceCardState();
}

class _HomeYimatongBalanceCardState
    extends ConsumerState<HomeYimatongBalanceCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(yimatongProvider.notifier).refreshBalanceSilently();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final balance = ref.watch(
      yimatongProvider.select((s) => s.userInfo?.balance),
    );

    ref.listen<bool>(casAuthProvider.select((s) => s.isBound), (prev, next) {
      if (next && prev != true) {
        ref.read(yimatongProvider.notifier).refreshBalanceSilently();
      }
    });

    final hasBalance = balance != null && balance.trim().isNotEmpty;
    final formattedBalance = hasBalance ? balance.trim() : '--';

    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      color: colors.surfaceContainerLow,
      child: InkWell(
        onTap: () => context.pushNamed(yimatongRoute),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: spaceMedium,
            vertical: 14,
          ),
          child: Row(
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                color: colors.primary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: '一卡通余额 ',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      TextSpan(
                        text: formattedBalance,
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (hasBalance)
                        TextSpan(
                          text: ' 元',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                    ],
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: spaceSmall),
              Material(
                color: colors.secondaryContainer.withValues(alpha: 0.8),
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => context.pushNamed(yimatongRoute),
                  child: SizedBox.square(
                    dimension: 38,
                    child: Tooltip(
                      message: '一码通',
                      child: Icon(
                        Icons.qr_code_2,
                        color: colors.onSecondaryContainer,
                        size: 22,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
