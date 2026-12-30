import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../app/theme/app_theme.dart';
import '../../../app/theme/tokens.dart';
import '../../../core/time/civil_time.dart';
import '../../../core/widgets/app_button.dart';
import '../domain/plan_days.dart';
import 'plan_copy.dart';

/// What the strip shows for one day.
final class DayLoad {
  const DayLoad({required this.sessions, required this.plannedMinutes});

  final int sessions;
  final int plannedMinutes;
}

/// The day range with Previous, Next and (away from today) Today buttons,
/// above the strip or the grid. Each button is a full tap target.
class PlanRangeBar extends StatelessWidget {
  const PlanRangeBar({
    super.key,
    required this.title,
    required this.step,
    required this.showToday,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
  });

  final String title;

  /// Days one step moves: 3 or 7 (names the buttons).
  final int step;
  final bool showToday;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ios = isCupertinoPlatform(theme.platform);
    return Row(
      children: [
        _Step(
          label: PlanCopy.previous(step),
          icon: ios ? CupertinoIcons.chevron_left : Icons.chevron_left,
          onPressed: onPrevious,
        ),
        Expanded(
          child: Semantics(
            header: true,
            container: true,
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleSmall,
            ),
          ),
        ),
        _Step(
          label: PlanCopy.next(step),
          icon: ios ? CupertinoIcons.chevron_right : Icons.chevron_right,
          onPressed: onNext,
        ),
        if (showToday)
          AppButton.text(
            label: PlanCopy.todayButton,
            onPressed: onToday,
            flush: false,
          ),
      ],
    );
  }
}

class _Step extends StatelessWidget {
  const _Step({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final target = isCupertinoPlatform(theme.platform)
        ? Space.iosMinTarget
        : Space.minTarget;
    return Semantics(
      label: label,
      button: true,
      excludeSemantics: true,
      onTap: onPressed,
      child: Tooltip(
        message: label,
        // Its own ink surface: a pinned header's fill would hide the keyboard
        // focus highlight.
        child: Material(
          type: MaterialType.transparency,
          child: InkResponse(
            onTap: onPressed,
            radius: target / 2,
            child: SizedBox.square(
              dimension: target,
              child: Icon(icon, color: theme.colorScheme.primary),
            ),
          ),
        ),
      ),
    );
  }
}

/// Seven selectable days (compact Plan): weekday, date, a load bar of the
/// planned minutes against the daily limit, today ringed, the chosen day
/// filled. Each chip is a button that says its date, whether it is today and
/// what is planned; Tab moves between chips and Enter or Space chooses one.
class DayStrip extends StatelessWidget {
  const DayStrip({
    super.key,
    required this.days,
    required this.selected,
    required this.today,
    required this.loads,
    required this.dailyLimitMinutes,
    required this.onSelect,
  });

  final List<CivilDate> days;
  final CivilDate selected;
  final CivilDate today;
  final Map<CivilDate, DayLoad> loads;
  final int dailyLimitMinutes;
  final ValueChanged<CivilDate> onSelect;

  @override
  Widget build(BuildContext context) {
    final target = isCupertinoPlatform(Theme.of(context).platform)
        ? Space.iosMinTarget
        : Space.minTarget;
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: PlanCopy.dayStripLabel,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = (constraints.maxWidth / days.length).clamp(
            target,
            double.infinity,
          );
          return SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final d in days)
                  SizedBox(
                    width: width,
                    child: _DayChip(
                      date: d,
                      selected: d == selected,
                      isToday: d == today,
                      load:
                          loads[d] ??
                          const DayLoad(sessions: 0, plannedMinutes: 0),
                      dailyLimitMinutes: dailyLimitMinutes,
                      onTap: () => onSelect(d),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DayChip extends StatelessWidget {
  const _DayChip({
    required this.date,
    required this.selected,
    required this.isToday,
    required this.load,
    required this.dailyLimitMinutes,
    required this.onTap,
  });

  final CivilDate date;
  final bool selected;
  final bool isToday;
  final DayLoad load;
  final int dailyLimitMinutes;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final over = isOverDailyLimit(load.plannedMinutes, dailyLimitMinutes);
    final fraction = dailyLimitMinutes <= 0
        ? 0.0
        : (load.plannedMinutes / dailyLimitMinutes).clamp(0.0, 1.0);
    final weekday = DateFormat.E().format(
      DateTime(date.year, date.month, date.day),
    );
    return Semantics(
      button: true,
      selected: selected,
      excludeSemantics: true,
      label: PlanCopy.dayChipLabel(
        date: date,
        isToday: isToday,
        sessions: load.sessions,
        plannedMinutes: load.plannedMinutes,
        dailyLimitMinutes: dailyLimitMinutes,
      ),
      onTap: onTap,
      child: InkWell(
        onTap: onTap,
        borderRadius: const BorderRadius.all(Radii.block),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: Space.minTarget),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: Space.sm),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  weekday,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: isToday ? FontWeight.w700 : null,
                  ),
                ),
                const SizedBox(height: Space.xs),
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: isToday ? scheme.primary : Colors.transparent,
                      width: Space.xxs,
                    ),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(Space.xxs),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? scheme.primary : null,
                      ),
                      child: SizedBox.square(
                        dimension: 28,
                        child: Center(
                          child: Text(
                            '${date.day}',
                            style: context.appText.numeric.copyWith(
                              color: selected
                                  ? scheme.onPrimary
                                  : scheme.onSurface,
                              fontWeight: selected ? FontWeight.w700 : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: Space.xs),
                ExcludeSemantics(
                  child: SizedBox(
                    width: Space.xl,
                    height: Space.sm,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surfaceContainerHighest,
                        borderRadius: const BorderRadius.all(Radii.chip),
                      ),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: FractionallySizedBox(
                          widthFactor: fraction,
                          // Without a height the childless fill is 0 dp tall
                          // (the bar was invisible on devices).
                          heightFactor: 1,
                          // Over the limit is a broken bar too, not only
                          // another color.
                          child: CustomPaint(
                            foregroundPainter: over
                                ? _Breaks(scheme.surface)
                                : null,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: over
                                    ? context.semantic.capacity
                                    : scheme.primary,
                                borderRadius: const BorderRadius.all(
                                  Radii.chip,
                                ),
                              ),
                            ),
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
      ),
    );
  }
}

/// Two gaps that cut a bar into three.
class _Breaks extends CustomPainter {
  const _Breaks(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final third in const [1, 2]) {
      canvas.drawRect(
        Rect.fromLTWH(size.width * third / 3 - 1, 0, 2, size.height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Breaks old) => old.color != color;
}
