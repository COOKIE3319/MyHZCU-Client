import 'package:material_ui/material_ui.dart';

enum AppDestination {
  home('/', '首页', Icons.home_outlined, Icons.home),
  services('/services', '服务', Icons.widgets_outlined, Icons.widgets),
  community('/community', '社区', Icons.forum_outlined, Icons.forum),
  messages(
    '/messages',
    '消息',
    Icons.notifications_outlined,
    Icons.notifications,
  ),
  profile('/profile', '我的', Icons.person_outline, Icons.person);

  const AppDestination(this.path, this.label, this.icon, this.selectedIcon);

  final String path;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}
