import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/strings.dart';
import '../home/student_shell.dart';

class ParentShell extends StatelessWidget {
  const ParentShell({super.key, required this.shell});
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
        extendBody: true,
        body: shell,
        bottomNavigationBar: FloatingNavBar(
          index: shell.currentIndex,
          onTap: (i) => shell.goBranch(i, initialLocation: i == shell.currentIndex),
          items: [
            (LucideIcons.house, context.tr('tab_home')),
            (LucideIcons.bell, context.tr('tab_notices')),
            (LucideIcons.lifeBuoy, context.tr('tab_support')),
            (LucideIcons.settings, context.tr('tab_settings')),
          ],
        ),
      );
}
