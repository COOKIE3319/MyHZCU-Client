import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import 'cas_controller.dart';
import 'cas_models.dart';

const campusIdentityRoute = 'campus-identity';

class CampusIdentityPage extends ConsumerStatefulWidget {
  const CampusIdentityPage({super.key});

  @override
  ConsumerState<CampusIdentityPage> createState() => _CampusIdentityPageState();
}

class _CampusIdentityPageState extends ConsumerState<CampusIdentityPage> {
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void initState() {
    super.initState();
    final existing = ref.read(casAuthProvider).displayUsername;
    if (existing != null && existing.isNotEmpty) {
      _usernameController.text = existing;
    }
  }

  @override
  void dispose() {
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submitLogin() async {
    FocusScope.of(context).unfocus();
    final ok = await ref
        .read(casAuthProvider.notifier)
        .login(
          username: _usernameController.text,
          password: _passwordController.text,
        );
    if (ok && mounted) {
      _passwordController.clear();
    }
  }

  Future<void> _checkConnection() async {
    try {
      await ref.read(casAuthProvider.notifier).checkPortalConnection();
    } on CasException {
      // Error state is surfaced via casAuthProvider.connectionMessage.
    }
  }

  Future<void> _logout() async {
    await ref.read(casAuthProvider.notifier).logout();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final auth = ref.watch(casAuthProvider);
    final client = ref.watch(casClientProvider);

    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      final saved = next.displayUsername;
      if (_usernameController.text.isEmpty &&
          saved != null &&
          saved.isNotEmpty) {
        _usernameController.text = saved;
      }
    });

    return Scaffold(
      backgroundColor: colors.surfaceContainerLowest,
      appBar: AppBar(
        title: const Text('校园身份'),
        centerTitle: true,
        backgroundColor: colors.surfaceContainerLowest,
        scrolledUnderElevation: 0,
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: ListView(
              padding: const EdgeInsets.all(spaceMedium),
              children: [
                if (auth.isBound)
                  _buildBoundView(context, auth, client.isSupported)
                else
                  _buildLoginView(context, auth, client.isSupported),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBoundView(
    BuildContext context,
    CasAuthState auth,
    bool isSupported,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final checking = auth.connectionStatus == PortalConnectionStatus.checking;
    final failed = auth.connectionStatus == PortalConnectionStatus.failed;
    final connected = auth.connectionStatus == PortalConnectionStatus.connected;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Card.filled(
          clipBehavior: Clip.antiAlias,
          color: colors.primaryContainer,
          child: Stack(
            children: [
              Positioned(
                right: -22,
                top: -22,
                bottom: -22,
                child: IgnorePointer(
                  child: Opacity(
                    opacity: 0.13,
                    child: Image.asset(
                      'assets/images/brand/hzcu_logo.png',
                      fit: BoxFit.contain,
                      color: colors.onPrimaryContainer,
                      colorBlendMode: BlendMode.srcIn,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: spaceLarge,
                  vertical: 28,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      auth.cardTitle,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: colors.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      auth.cardSubtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.onPrimaryContainer.withValues(
                          alpha: 0.85,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: spaceMedium),
        Card.outlined(
          child: ListTile(
            leading: const Icon(Icons.sync_outlined),
            title: const Text('检查连接'),
            trailing: checking
                ? const SizedBox.square(
                    dimension: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : connected
                ? Text(
                    auth.connectionMessage ?? '连接正常',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.primary,
                    ),
                  )
                : failed
                ? ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 180),
                    child: Text(
                      auth.connectionMessage ?? '连接失败',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  )
                : const Icon(Icons.chevron_right),
            onTap: checking || auth.isSubmitting || !isSupported
                ? null
                : _checkConnection,
          ),
        ),
        if (auth.errorMessage != null) ...[
          const SizedBox(height: spaceSmall),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: spaceSmall),
            child: Text(
              auth.errorMessage!,
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ),
        ],
        const SizedBox(height: spaceLarge),
        OutlinedButton(
          onPressed: auth.isSubmitting ? null : _logout,
          child: const Text('退出登录'),
        ),
      ],
    );
  }

  Widget _buildLoginView(
    BuildContext context,
    CasAuthState auth,
    bool isSupported,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Card.outlined(
      child: Padding(
        padding: const EdgeInsets.all(spaceLarge),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('统一身份认证', style: theme.textTheme.titleMedium),
            const SizedBox(height: spaceLarge),
            TextField(
              controller: _usernameController,
              enabled: !auth.isSubmitting && isSupported,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.username],
              decoration: const InputDecoration(
                labelText: '学号 / 工号',
                prefixIcon: Icon(Icons.badge_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: spaceMedium),
            TextField(
              controller: _passwordController,
              enabled: !auth.isSubmitting && isSupported,
              obscureText: _obscurePassword,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) {
                if (!auth.isSubmitting && isSupported) {
                  _submitLogin();
                }
              },
              decoration: InputDecoration(
                labelText: '密码',
                prefixIcon: const Icon(Icons.lock_outline),
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword ? '显示密码' : '隐藏密码',
                  onPressed: () {
                    setState(() => _obscurePassword = !_obscurePassword);
                  },
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
              ),
            ),
            if (!isSupported) ...[
              const SizedBox(height: spaceMedium),
              Text(
                '当前浏览器暂不支持登录，请使用客户端',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
            ] else if (auth.errorMessage != null) ...[
              const SizedBox(height: spaceMedium),
              Text(
                auth.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ],
            const SizedBox(height: spaceLarge),
            FilledButton(
              onPressed: auth.isSubmitting || !isSupported
                  ? null
                  : _submitLogin,
              child: auth.isSubmitting
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('登录'),
            ),
          ],
        ),
      ),
    );
  }
}
