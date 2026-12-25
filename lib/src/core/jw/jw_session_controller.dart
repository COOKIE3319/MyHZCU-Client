import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../auth/cas_client.dart';
import '../auth/cas_controller.dart';
import '../auth/cas_models.dart';
import '../debug/debug_store.dart';
import 'jw_client.dart';

/// Shared authenticated session manager for ZFSoft 教务系统 (`ijw.hzcu.edu.cn`).
///
/// Reused across 「考试安排」, 「成绩查询」, 「选课」, and Timetable exam sync so
/// CAS ticket redemption only happens once per active JW session.
final jwSessionProvider =
    NotifierProvider<JwSessionController, CasServiceSession?>(
      JwSessionController.new,
    );

class JwSessionController extends Notifier<CasServiceSession?> {
  static const _client = JwClient();

  JwClient get client => _client;

  @override
  CasServiceSession? build() {
    ref.listen<CasAuthState>(casAuthProvider, (previous, next) {
      if ((previous?.isBound ?? false) && !next.isBound) {
        state = null;
      }
    });
    return null;
  }

  /// Runs [action] with a live JW session, automatically re-authenticating
  /// once via CAS TGT if the JW session has expired.
  Future<T> runWithSession<T>(
    Future<T> Function(CasServiceSession session, JwClient client) action,
  ) async {
    final auth = ref.read(casAuthProvider);
    if (!auth.isBound) {
      throw const CasException('请先在「我的 → 校园身份」登录');
    }
    var session = state ?? await _acquireFreshSession();
    try {
      return await action(session, _client);
    } on CasSessionExpiredException {
      session = await _acquireFreshSession();
      return action(session, _client);
    }
  }

  Future<CasServiceSession> _acquireFreshSession() async {
    final session = await ref
        .read(casAuthProvider.notifier)
        .openServiceSession(JwClient.ssoEntryUrl);
    if (ref.mounted) {
      state = session;
      ref
          .read(debugProvider.notifier)
          .log('JW', 'Authenticated ijw.hzcu.edu.cn via CAS SSO');
    }
    return session;
  }
}
