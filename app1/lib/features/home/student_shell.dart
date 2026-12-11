import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../core/l10n/strings.dart';
import '../../core/ui/tokens.dart';

/// Floating pill navigation shared by the student and parent shells.
class FloatingNavBar extends StatelessWidget {
  const FloatingNavBar({
    super.key,
    required this.items,
    required this.index,
    required this.onTap,
  });
  final List<(IconData, String)> items;
  final int index;
  final ValueChanged<int> onTap;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(30, 0, 30, 10),
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            color: accent(context),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            children: [
              for (var i = 0; i < items.length; i++)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: i == index,
                    label: items[i].$2,
                    child: InkWell(
                      borderRadius: BorderRadius.circular(24),
                      onTap: () => onTap(i),
                      child: Center(
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 150),
                          width: 44,
                          height: 44,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: i == index
                                ? Colors.white
                                : Colors.transparent,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            items[i].$1,
                            size: 23,
                            color: i == index
                                ? Tokens.primaryDark
                                : Colors.white,
                          ),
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

class StudentShell extends StatelessWidget {
  const StudentShell({super.key, required this.shell});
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
        (LucideIcons.brain, context.tr('tab_mind')),
        (LucideIcons.messageCircle, context.tr('tab_chat')),
        (LucideIcons.gamepad2, context.tr('tab_play')),
        (LucideIcons.user, context.tr('tab_me')),
      ],
    ),
  );
}
