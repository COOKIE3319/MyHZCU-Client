import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/auth/cas_controller.dart';
import '../../core/profile/student_profile.dart';
import '../../core/profile/student_profile_store.dart';
import '../services/service_catalog.dart';
import 'dorm_lock_controller.dart';

/// Compact Home card showing the user's dormitory room and a one-tap unlock
/// button (or 一码通 QR shortcut for 成均 / 云栖 dormitories without BLE locks).
class HomeDormCard extends ConsumerStatefulWidget {
  const HomeDormCard({super.key});

  @override
  ConsumerState<HomeDormCard> createState() => _HomeDormCardState();
}

class _HomeDormCardState extends ConsumerState<HomeDormCard> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(dormLockProvider.notifier).ensureKeysSilently();
      }
    });
  }

  static String _resolveRoomLabel(String? keyName, StudentProfile? profile) {
    final trimmedKey = keyName?.trim() ?? '';
    if (trimmedKey.isNotEmpty) {
      return trimmedKey;
    }
    if (profile != null) {
      final b = profile.dormBuilding.trim();
      final r = profile.dormRoom.trim();
      if (b.isNotEmpty && r.isNotEmpty) {
        return '$b-$r';
      }
      if (b.isNotEmpty) {
        return b;
      }
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lockState = ref.watch(dormLockProvider);
    final profile = ref.watch(studentProfileProvider);

    ref.listen<bool>(casAuthProvider.select((s) => s.isBound), (prev, next) {
      if (next && prev != true) {
        ref.read(dormLockProvider.notifier).ensureKeysSilently();
      }
    });

    ref.listen<DormLockState>(dormLockProvider, (previous, next) {
      if (next.phase == DormLockPhase.error &&
          previous?.phase != DormLockPhase.error &&
          next.statusMessage != null &&
          ModalRoute.of(context)?.isCurrent == true) {
        final messenger = ScaffoldMessenger.maybeOf(context);
        messenger?.hideCurrentSnackBar();
        messenger?.showSnackBar(
          SnackBar(
            content: Text(next.statusMessage!),
            duration: const Duration(seconds: 2),
          ),
        );
      }
    });

    final roomLabel = _resolveRoomLabel(lockState.activeKey?.name, profile);
    final isCardOnly = DormLockController.isCardOnlyDorm(
      roomLabel.isNotEmpty ? roomLabel : profile?.dormBuilding,
    );

    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      color: colors.surfaceContainerLow,
      child: InkWell(
        onTap: () => context.pushNamed(dormLockRoute),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: spaceMedium,
            vertical: 14,
          ),
          child: Row(
            children: [
              Icon(
                Icons.door_front_door_outlined,
                color: colors.primary,
                size: 22,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: roomLabel.isNotEmpty
                    ? Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '寝室 ',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            TextSpan(
                              text: roomLabel,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      )
                    : Text(
                        '寝室门锁',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w500,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              const SizedBox(width: spaceSmall),
              if (isCardOnly)
                Material(
                  color: colors.secondaryContainer.withValues(alpha: 0.8),
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => context.pushNamed(yimatongRoute),
                    child: SizedBox.square(
                      dimension: 38,
                      child: Tooltip(
                        message: '一码通开锁',
                        child: Icon(
                          Icons.qr_code_2,
                          color: colors.onSecondaryContainer,
                          size: 22,
                        ),
                      ),
                    ),
                  ),
                )
              else
                _OneTapUnlockButton(
                  state: lockState,
                  onPressed: () => ref.read(dormLockProvider.notifier).unlock(),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OneTapUnlockButton extends StatelessWidget {
  const _OneTapUnlockButton({required this.state, required this.onPressed});

  final DormLockState state;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final label = switch (state.phase) {
      DormLockPhase.scanning || DormLockPhase.connecting => '连接中',
      DormLockPhase.unlocking => '开锁中',
      DormLockPhase.unlocked =>
        state.countdownSeconds > 0 ? '${state.countdownSeconds}s' : '已开锁',
      DormLockPhase.closing => '关锁中',
      DormLockPhase.closed => '已关锁',
      DormLockPhase.idle || DormLockPhase.error => '一键开锁',
    };

    return FilledButton.tonal(
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 0),
        minimumSize: const Size(0, 38),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.compact,
      ),
      onPressed: state.isBusy ? null : onPressed,
      child: Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
    );
  }
}
