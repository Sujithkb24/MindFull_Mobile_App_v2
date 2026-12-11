import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../l10n/strings.dart';
import '../providers.dart';
import '../support/helplines.dart';
import 'tokens.dart';

// ---------- Logo ----------
class LogoMark extends StatelessWidget {
  const LogoMark({super.key, this.size = 56});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _LogoPainter(accent(context), cardColor(context)),
  );
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.fill, this.ink);
  final Color fill, ink;
  @override
  void paint(Canvas c, Size s) {
    final r = RRect.fromRectAndRadius(
      Offset.zero & s,
      Radius.circular(s.width * 0.3),
    );
    c.drawRRect(r, Paint()..color = fill);
    c.drawCircle(
      s.center(Offset.zero),
      s.width * 0.22,
      Paint()..color = Colors.white,
    );
    c.drawCircle(
      s.center(Offset.zero) + Offset(s.width * 0.14, -s.width * 0.1),
      s.width * 0.11,
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(_) => false;
}

class Wordmark extends StatelessWidget {
  const Wordmark({super.key, this.size = 28});
  final double size;
  @override
  Widget build(BuildContext context) {
    final base = Theme.of(
      context,
    ).textTheme.titleLarge!.copyWith(fontSize: size, color: accent(context));
    return Text.rich(
      TextSpan(
        children: [
          TextSpan(text: 'Mind', style: base),
          TextSpan(text: 'Full', style: base),
        ],
      ),
    );
  }
}

// ---------- Buttons ----------
class PrimaryButton extends StatefulWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.loading = false,
    this.icon,
    this.fullWidth = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final IconData? icon;
  final bool fullWidth;
  @override
  State<PrimaryButton> createState() => _PrimaryButtonState();
}

class _PrimaryButtonState extends State<PrimaryButton> {
  bool _down = false;
  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null && !widget.loading;
    final a = accent(context);
    return Semantics(
      button: true,
      label: widget.label,
      child: GestureDetector(
        onTapDown: enabled ? (_) => setState(() => _down = true) : null,
        onTapCancel: () => setState(() => _down = false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: enabled
            ? () {
                HapticFeedback.lightImpact();
                widget.onPressed!();
              }
            : null,
        child: AnimatedScale(
          scale: _down ? 0.98 : 1,
          duration: const Duration(milliseconds: 150),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = widget.fullWidth
                  ? constraints.maxWidth
                  : math.min(constraints.maxWidth * 0.7, 300.0);
              return Center(
                child: Container(
                  height: 45,
                  width: width,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: enabled
                        ? (_down ? Tokens.primaryDark : a)
                        : Tokens.surfaceStrong,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: widget.loading
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.icon != null) ...[
                              Icon(
                                widget.icon,
                                size: 20,
                                color: Theme.of(context).colorScheme.onPrimary,
                              ),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                widget.label,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelLarge!
                                    .copyWith(
                                      fontSize: 17,
                                      color: enabled
                                          ? Colors.white
                                          : Tokens.primaryDark,
                                    ),
                              ),
                            ),
                          ],
                        ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

class SecondaryButton extends StatelessWidget {
  const SecondaryButton({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.fullWidth = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool fullWidth;
  @override
  Widget build(BuildContext context) {
    final a = accent(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = fullWidth
            ? constraints.maxWidth
            : math.min(constraints.maxWidth * 0.7, 300.0);
        return Center(
          child: SizedBox(
            height: 45,
            width: width,
            child: TextButton(
              onPressed: onPressed,
              style: TextButton.styleFrom(
                backgroundColor: Tokens.surfaceSoft,
                shape: const StadiumBorder(),
                foregroundColor: a,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (icon != null) ...[
                    Icon(icon, size: 20),
                    const SizedBox(width: 8),
                  ],
                  Flexible(
                    child: Text(
                      label,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(
                        context,
                      ).textTheme.labelLarge!.copyWith(fontSize: 16, color: a),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------- Cards ----------
class SoftCard extends StatelessWidget {
  const SoftCard({
    super.key,
    required this.child,
    this.tint,
    this.onTap,
    this.padding = const EdgeInsets.all(Tokens.s24),
  });
  final Widget child;
  final Tint? tint;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: tint?.color(dark) ?? cardColor(context),
        borderRadius: BorderRadius.circular(Tokens.rCard),
        border: darkBorder(context),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(Tokens.rCard),
        onTap: onTap,
        child: box,
      ),
    );
  }
}

class IconHolder extends StatelessWidget {
  const IconHolder(this.icon, {super.key, this.tint = Tint.lavender});
  final IconData icon;
  final Tint tint;
  @override
  Widget build(BuildContext context) => Container(
    width: 40,
    height: 40,
    decoration: BoxDecoration(
      color: tint.color(isDark(context)),
      shape: BoxShape.circle,
    ),
    child: Icon(icon, size: 24, color: accent(context)),
  );
}

// ---------- Scaffold ----------
class AppScaffold extends ConsumerWidget {
  const AppScaffold({
    super.key,
    required this.title,
    required this.child,
    this.showHelp = true,
    this.showBack = false,
    this.actions = const [],
    this.scroll = true,
    this.bottom,
    this.padBottomForNav = false,
  });
  final String title;
  final Widget child;
  final bool showHelp, showBack, scroll, padBottomForNav;
  final List<Widget> actions;
  final Widget? bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(connectivityProvider).asData?.value ?? true;
    final body = Padding(
      padding: EdgeInsets.fromLTRB(30, 0, 30, padBottomForNav ? 96 : 24),
      child: child,
    );
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        automaticallyImplyLeading: false,
        leading: showBack
            ? IconButton(
                tooltip: context.tr('back'),
                icon: const Icon(LucideIcons.chevronLeft),
                onPressed: () => context.canPop() ? context.pop() : null,
              )
            : null,
        titleSpacing: showBack ? 0 : 24,
        title: Text(
          title,
          style: Theme.of(context).textTheme.titleLarge,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        centerTitle: true,
        toolbarHeight: 64,
        actions: [
          ...actions,
          if (showHelp) GetHelpButton(),
          const SizedBox(width: 16),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (!online) const OfflineBanner(),
            Expanded(child: scroll ? SingleChildScrollView(child: body) : body),
            if (bottom != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: bottom,
              ),
          ],
        ),
      ),
    );
  }
}

class GetHelpButton extends StatelessWidget {
  const GetHelpButton({super.key});
  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: context.tr('get_help'),
    style: IconButton.styleFrom(
      backgroundColor: Tint.support.color(isDark(context)),
      minimumSize: const Size(48, 48),
    ),
    icon: Icon(
      LucideIcons.lifeBuoy,
      color: Tint.support.onColor(isDark(context)),
    ),
    onPressed: () => context.push('/help'),
  );
}

class OfflineBanner extends StatelessWidget {
  const OfflineBanner({super.key});
  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: Tint.butter.color(isDark(context)),
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
    child: Row(
      children: [
        const Icon(LucideIcons.wifiOff, size: 16),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            context.tr('offline'),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ],
    ),
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    super.key,
    required this.message,
    this.actionLabel,
    this.onAction,
    this.icon = LucideIcons.sprout,
  });
  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Column(
      children: [
        IconHolder(icon),
        const SizedBox(height: 16),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        if (actionLabel != null) ...[
          const SizedBox(height: 16),
          SecondaryButton(label: actionLabel!, onPressed: onAction),
        ],
      ],
    ),
  );
}

class ErrorState extends StatelessWidget {
  const ErrorState({
    super.key,
    required this.onRetry,
    this.message,
    this.requestId,
  });
  final VoidCallback onRetry;
  final String? message, requestId;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 32),
    child: Column(
      children: [
        Text(
          message ?? context.tr('generic_error'),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyLarge,
        ),
        if (requestId != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'ref: $requestId',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 16),
        SecondaryButton(label: context.tr('retry'), onPressed: onRetry),
      ],
    ),
  );
}

// ---------- Progress, rings ----------
class MindProgressBar extends StatelessWidget {
  const MindProgressBar({super.key, required this.value});
  final double value;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(4),
    child: TweenAnimationBuilder<double>(
      tween: Tween(end: value.clamp(0, 1)),
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
      builder: (_, v, __) => LinearProgressIndicator(
        value: v,
        minHeight: 8,
        backgroundColor: accent(context).withValues(alpha: 0.12),
        color: accent(context),
      ),
    ),
  );
}

class StatRing extends StatelessWidget {
  const StatRing({
    super.key,
    required this.value,
    required this.centre,
    this.caption,
    this.size = 120,
    this.tint = Tint.sage,
  });
  final double value; // 0..1
  final String centre;
  final String? caption;
  final double size;
  final Tint tint;
  @override
  Widget build(BuildContext context) => Semantics(
    label: '${caption ?? ''} $centre',
    child: SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          TweenAnimationBuilder<double>(
            tween: Tween(end: value.clamp(0, 1)),
            duration: const Duration(milliseconds: 300),
            builder: (_, v, __) => CustomPaint(
              size: Size.square(size),
              painter: _RingPainter(
                v,
                accent(context),
                tint.color(isDark(context)),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              FittedBox(
                child: Text(
                  centre,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              if (caption != null)
                Text(caption!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ],
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.v, this.fg, this.bg);
  final double v;
  final Color fg, bg;
  @override
  void paint(Canvas c, Size s) {
    final rect = Rect.fromLTWH(8, 8, s.width - 16, s.height - 16);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 12
      ..strokeCap = StrokeCap.round
      ..color = bg;
    c.drawArc(rect, 0, math.pi * 2, false, base);
    c.drawArc(rect, -math.pi / 2, math.pi * 2 * v, false, base..color = fg);
  }

  @override
  bool shouldRepaint(_RingPainter o) => o.v != v || o.fg != fg;
}

// ---------- Mood faces ----------
class MoodFace extends StatelessWidget {
  const MoodFace({
    super.key,
    required this.level,
    this.size = 48,
    this.selected = false,
  });
  final int level; // 1..5
  final double size;
  final bool selected;
  @override
  Widget build(BuildContext context) {
    final t = (level - 1) / 4;
    final bg = Color.lerp(
      Tint.sky.color(isDark(context)),
      Tint.lavender.color(isDark(context)),
      t,
    )!;
    return AnimatedScale(
      scale: selected ? 1.15 : 1,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutBack,
      child: Container(
        decoration: BoxDecoration(shape: BoxShape.circle),
        child: CustomPaint(
          size: Size.square(size),
          painter: _FacePainter(level, bg, ink(context)),
        ),
      ),
    );
  }
}

class _FacePainter extends CustomPainter {
  _FacePainter(this.level, this.bg, this.ink);
  final int level;
  final Color bg, ink;
  @override
  void paint(Canvas c, Size s) {
    final r = s.width / 2;
    c.drawCircle(Offset(r, r), r, Paint()..color = bg);
    final p = Paint()
      ..color = ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    c.drawCircle(Offset(r * 0.68, r * 0.8), 2.5, Paint()..color = ink);
    c.drawCircle(Offset(r * 1.32, r * 0.8), 2.5, Paint()..color = ink);
    final curve = (level - 3) / 2; // -1 sad .. +1 happy
    final path = Path()
      ..moveTo(r * 0.6, r * 1.38)
      ..quadraticBezierTo(r, r * (1.38 + 0.5 * curve), r * 1.4, r * 1.38);
    c.drawPath(path, p);
  }

  @override
  bool shouldRepaint(_FacePainter o) =>
      o.level != level || o.bg != bg || o.ink != ink;
}

// ---------- Option card ----------
class OptionCard extends StatelessWidget {
  const OptionCard({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final a = accent(context);
    return Semantics(
      button: true,
      selected: selected,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
          decoration: BoxDecoration(
            color: selected ? a : cardColor(context),
            borderRadius: BorderRadius.circular(Tokens.rCard),
            border: Border.all(
              color: selected ? a : ink(context).withValues(alpha: 0.12),
            ),
          ),
          child: Text(
            label,
            style: Theme.of(context).textTheme.labelLarge!.copyWith(
              color: selected
                  ? Theme.of(context).colorScheme.onPrimary
                  : ink(context),
            ),
          ),
        ),
      ),
    );
  }
}

class ChoiceChips extends StatelessWidget {
  const ChoiceChips({
    super.key,
    required this.options,
    required this.selected,
    required this.onToggle,
  });
  final Map<String, String> options; // value -> label
  final Set<String> selected;
  final void Function(String) onToggle;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: options.entries.map((e) {
      final on = selected.contains(e.key);
      return ChoiceChip(
        label: Text(e.value),
        selected: on,
        onSelected: (_) => onToggle(e.key),
        showCheckmark: false,
        shape: const StadiumBorder(),
        labelStyle: Theme.of(context).textTheme.labelLarge!.copyWith(
          color: on ? Theme.of(context).colorScheme.onPrimary : ink(context),
        ),
        selectedColor: accent(context),
        materialTapTargetSize: MaterialTapTargetSize.padded,
      );
    }).toList(),
  );
}

// ---------- Helplines ----------
class HelplineTile extends StatelessWidget {
  const HelplineTile({
    super.key,
    required this.name,
    required this.number,
    this.hours,
  });
  final String name, number;
  final String? hours;
  @override
  Widget build(BuildContext context) {
    final dark = isDark(context);
    final on = Tint.support.onColor(dark);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Semantics(
        button: true,
        label: '$name $number',
        child: InkWell(
          borderRadius: BorderRadius.circular(Tokens.rCard),
          onTap: () => callWithFallback(context, number),
          child: Container(
            constraints: const BoxConstraints(minHeight: 64),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            decoration: BoxDecoration(
              color: Tint.support.color(dark),
              borderRadius: BorderRadius.circular(Tokens.rCard),
            ),
            child: Row(
              children: [
                Icon(LucideIcons.phone, color: on),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: Theme.of(
                          context,
                        ).textTheme.labelLarge!.copyWith(color: on),
                      ),
                      Text(
                        hours == null ? number : '$number · $hours',
                        style: Theme.of(
                          context,
                        ).textTheme.bodySmall!.copyWith(color: on),
                      ),
                    ],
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

Future<void> callWithFallback(BuildContext context, String number) async {
  final ok = await callNumber(number);
  if (!ok && context.mounted) {
    showDialog<void>(
      context: context,
      builder: (_) => AlertDialog(
        content: Text('${context.tr('calling_unavailable')} $number'),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: number));
              Navigator.pop(context);
            },
            child: Text(context.tr('copy')),
          ),
        ],
      ),
    );
  }
}

void showSnack(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// Section heading helper.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 32, bottom: 12),
    child: Text(text, style: Theme.of(context).textTheme.titleLarge),
  );
}
