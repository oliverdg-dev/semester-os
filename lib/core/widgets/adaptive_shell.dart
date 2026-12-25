import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import 'keyboard_focus.dart';
import 'undo_snackbar.dart';

/// One top-level destination (docs/UX_FLOWS.md §1) with Material and iOS
/// icons (BD6).
class ShellDestination {
  const ShellDestination({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.iosIcon,
    required this.iosSelectedIcon,
  });
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final IconData iosIcon;
  final IconData iosSelectedIcon;
}

const shellDestinations = [
  ShellDestination(
    label: 'Today',
    icon: Icons.wb_sunny_outlined,
    selectedIcon: Icons.wb_sunny,
    iosIcon: CupertinoIcons.sun_max,
    iosSelectedIcon: CupertinoIcons.sun_max_fill,
  ),
  ShellDestination(
    label: 'Plan',
    icon: Icons.calendar_month_outlined,
    selectedIcon: Icons.calendar_month,
    iosIcon: CupertinoIcons.rectangle_split_3x1,
    iosSelectedIcon: CupertinoIcons.rectangle_split_3x1_fill,
  ),
  ShellDestination(
    label: 'Tasks',
    icon: Icons.checklist_outlined,
    selectedIcon: Icons.checklist,
    iosIcon: CupertinoIcons.checkmark_square,
    iosSelectedIcon: CupertinoIcons.checkmark_square_fill,
  ),
  ShellDestination(
    label: 'Insights',
    icon: Icons.bar_chart_outlined,
    selectedIcon: Icons.bar_chart,
    iosIcon: CupertinoIcons.chart_bar,
    iosSelectedIcon: CupertinoIcons.chart_bar_fill,
  ),
];

/// Top-level navigation, adapted per platform and window size
/// (docs/RESPONSIVE_DESIGN.md §1, BD6):
/// - iOS: the system tab bar at every size (HIG: sections, never actions).
/// - Android: NavigationBar on compact, NavigationRail on medium, a permanent
///   NavigationDrawer on expanded.
/// The layout class comes from the window, so split screen, rotation and
/// landscape phones re-evaluate it.
class AdaptiveShell extends StatelessWidget {
  const AdaptiveShell({
    super.key,
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.child,
    this.onQuickAdd,
    this.showCompactQuickAdd = true,
    this.sessionBar,
    this.sessionRoom = 0,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget child;

  /// The most [sessionBar] takes now (0 while it shows nothing), so a snackbar
  /// leaves room for it.
  final double sessionRoom;

  /// Quick add on Android (FAB or rail button). On iOS it lives in the
  /// navigation bar of the screen instead (PageScaffold).
  final VoidCallback? onQuickAdd;

  /// Whether the compact (bottom navigation) layout floats the quick-add button
  /// on the current page. The rail and the drawer always carry theirs.
  final bool showCompactQuickAdd;

  /// Mini session bar slot: above the bottom navigation, or at the bottom of
  /// the content area beside the rail or drawer; hidden when null.
  final Widget? sessionBar;

  @override
  Widget build(BuildContext context) {
    // The page area moves out of the way of a showing snackbar (every layout
    // wraps `child` in [SnackBarReflow]).
    final page = SnackBarReflow(child: child);
    final size = MediaQuery.sizeOf(context);
    if (isCupertinoPlatform(Theme.of(context).platform)) {
      return ShellContentWidth(
        width: size.width,
        child: SnackBarBase(
          // The tab bar's own height.
          bars: 50 + sessionRoom,
          child: _CupertinoShell(
            selectedIndex: selectedIndex,
            onDestinationSelected: onDestinationSelected,
            sessionBar: sessionBar,
            child: page,
          ),
        ),
      );
    }
    final layout = WidthClass.ofSize(size);
    return ShellContentWidth(
      // Beside the drawer: its width, the inset it covers and the divider.
      width: layout == WidthClass.expanded
          ? size.width -
                _drawerWidthFor(context) -
                MediaQuery.paddingOf(context).left -
                1
          : size.width,
      child: switch (layout) {
        WidthClass.compact => _compact(context),
        WidthClass.medium => SnackBarBase(
          bars: sessionRoom,
          child: _withSideNavigation(context, _rail()),
        ),
        WidthClass.expanded => SnackBarBase(
          bars: sessionRoom,
          child: _withSideNavigation(context, _drawer(context)),
        ),
      },
    );
  }

  Widget _compact(BuildContext context) {
    final add = showCompactQuickAdd ? onQuickAdd : null;
    // NavigationBar's own height.
    final bars = 80 + sessionRoom;
    return SnackBarBase(
      bars: bars,
      addButton: add != null,
      child: _compactScaffold(context, add, bars),
    );
  }

  Widget _compactScaffold(
    BuildContext context,
    VoidCallback? add,
    double bars,
  ) => Scaffold(
    body: SnackBarReflow(child: child),
    floatingActionButton: add == null
        ? null
        : _QuickAddButton(onPressed: add, bars: bars),
    bottomNavigationBar: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ?_aboveNavigation(context, sessionBar),
        NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onDestinationSelected,
          destinations: [
            for (final d in shellDestinations)
              NavigationDestination(
                icon: Icon(d.icon),
                selectedIcon: Icon(d.selectedIcon),
                label: d.label,
              ),
          ],
        ),
      ],
    ),
  );

  Widget _rail() => NavigationRail(
    selectedIndex: selectedIndex,
    onDestinationSelected: onDestinationSelected,
    labelType: NavigationRailLabelType.all,
    leading: onQuickAdd == null
        ? null
        : Padding(
            padding: const EdgeInsets.only(bottom: Space.lg),
            child: FloatingActionButton(
              onPressed: onQuickAdd,
              tooltip: 'Quick add',
              child: const Icon(Icons.add),
            ),
          ),
    destinations: [
      for (final d in shellDestinations)
        NavigationRailDestination(
          icon: Icon(d.icon),
          selectedIcon: Icon(d.selectedIcon),
          label: Text(d.label),
        ),
    ],
  );

  /// Expanded: a permanent drawer whose indicator spans icon and label.
  Widget _drawer(BuildContext context) => SizedBox(
    width: _drawerWidthFor(context),
    child: NavigationDrawer(
      selectedIndex: selectedIndex,
      onDestinationSelected: onDestinationSelected,
      tilePadding: const EdgeInsets.symmetric(horizontal: Space.md),
      children: [
        const SizedBox(height: Space.lg),
        if (onQuickAdd != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(Space.lg, 0, Space.lg, Space.lg),
            child: FloatingActionButton.extended(
              onPressed: onQuickAdd,
              icon: const Icon(Icons.add),
              label: const Text('Quick add'),
            ),
          ),
        for (final d in shellDestinations)
          NavigationDrawerDestination(
            icon: Icon(d.icon),
            selectedIcon: Icon(d.selectedIcon),
            label: Flexible(child: Text(d.label)),
          ),
      ],
    ),
  );

  /// Widens with the text size so labels are never cut off.
  static double _drawerWidthFor(BuildContext context) =>
      MediaQuery.textScalerOf(context)
          .scale(_drawerWidth)
          .clamp(_drawerWidth, _drawerMaxWidth);

  static const double _drawerWidth = 240;
  static const double _drawerMaxWidth = 360;

  /// The navigation surface runs edge to edge, under the status bar and the
  /// gesture bar; only its content is inset. The content area is the one
  /// Scaffold of the shell (the rail is outside it), so the app's single
  /// messenger shows every snackbar there, above the mini session bar and
  /// with the page reflowed, whichever context raised it.
  Widget _withSideNavigation(BuildContext context, Widget navigation) => Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Material(
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(right: false, child: navigation),
      ),
      const VerticalDivider(width: 1),
      Expanded(
        // The navigation already stands clear of the left inset.
        child: MediaQuery.removePadding(
          context: context,
          removeLeft: true,
          child: Scaffold(
            // Only so the body learns the height the bar really takes (the
            // body itself still ends above it, see [_clearOfBar]).
            extendBody: true,
            body: _clearOfBar(context, SnackBarReflow(child: child)),
            bottomNavigationBar: sessionBar,
          ),
        ),
      ),
    ],
  );

  /// Ends the page above the session bar, or, when the bar takes no room (no
  /// live session, or a page without one), leaves it the system's bottom
  /// inset. The bar alone decides whether it shows; a Scaffold would strip the
  /// inset for a bar that builds to nothing. [outer] is above that Scaffold.
  /// The tree is the same either way, so pages keep their state.
  Widget _clearOfBar(BuildContext outer, Widget page) => Builder(
    builder: (context) {
      final data = MediaQuery.of(context);
      final system = MediaQuery.of(outer);
      // With extendBody the body's bottom padding is the bar's height; with
      // no bar at all it is the system inset, which is not a bar.
      final bar = sessionBar == null ? 0.0 : data.padding.bottom;
      return Padding(
        padding: EdgeInsets.only(bottom: bar),
        child: MediaQuery(
          data: data.copyWith(
            padding: data.padding.copyWith(
              bottom: bar > 0 ? 0 : system.padding.bottom,
            ),
            viewPadding: data.viewPadding.copyWith(
              bottom: bar > 0 ? 0 : system.viewPadding.bottom,
            ),
          ),
          child: page,
        ),
      );
    },
  );
}

/// The compact layout's button. It stays in the Scaffold's slot when it has to
/// leave, so it goes at once: a button animating out would still hold the
/// snackbar up.
class _QuickAddButton extends StatelessWidget {
  const _QuickAddButton({required this.onPressed, required this.bars});

  final VoidCallback onPressed;
  final double bars;

  @override
  Widget build(BuildContext context) =>
      snackBarDropsAddButton(context, bars: bars)
      ? const SizedBox.shrink()
      : FloatingActionButton(
          onPressed: onPressed,
          tooltip: 'Quick add',
          child: const Icon(Icons.add),
        );
}

/// The width the shell leaves its pages, known while they build (a
/// `LayoutBuilder` would only tell them during layout, too late to move a
/// widget by its GlobalKey).
class ShellContentWidth extends InheritedWidget {
  const ShellContentWidth({
    super.key,
    required this.width,
    required super.child,
  });

  final double width;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ShellContentWidth>()?.width ??
      MediaQuery.sizeOf(context).width;

  @override
  bool updateShouldNotify(ShellContentWidth old) => width != old.width;
}

/// The session bar keeps clear of the bottom system inset by itself (beside
/// the rail or drawer nothing is below it). Above a bottom navigation the
/// inset is the navigation's, so the bar must not add it again.
Widget? _aboveNavigation(BuildContext context, Widget? bar) => bar == null
    ? null
    : MediaQuery.removePadding(
        context: context,
        removeBottom: true,
        child: bar,
      );

/// iOS: the system tab bar (49 pt, tint-only selection, hairline top border,
/// SF labels) under the current tab's content.
class _CupertinoShell extends StatelessWidget {
  const _CupertinoShell({
    required this.selectedIndex,
    required this.onDestinationSelected,
    required this.child,
    this.sessionBar,
  });

  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;
  final Widget child;
  final Widget? sessionBar;

  static const _tabBarMaxTextScale = 1.6;

  /// Flutter's tab bar takes no keyboard focus, so the icon of each item does.
  Widget _tabIcon(int index, IconData icon) => KeyboardTarget(
    onActivate: () => onDestinationSelected(index),
    child: Icon(icon),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      body: child,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ?_aboveNavigation(context, sessionBar),
          // The surface reaches the window edges; the items stay clear of side
          // insets (a notch in landscape).
          ColoredBox(
            // Only where there is an inset: elsewhere the bar's own hairline
            // keeps composing over what it always did.
            color: MediaQuery.paddingOf(context).horizontal == 0
                ? Colors.transparent
                : scheme.surface,
            child: SafeArea(
              top: false,
              bottom: false,
              // The bar has a fixed height: past this its labels do not fit
              // (the system's own tab bar does not grow them at all).
              child: MediaQuery.withClampedTextScaling(
                maxScaleFactor: _tabBarMaxTextScale,
                child: CupertinoTabBar(
                  currentIndex: selectedIndex,
                  onTap: onDestinationSelected,
                  activeColor: scheme.primary,
                  inactiveColor: scheme.onSurfaceVariant,
                  backgroundColor: scheme.surface,
                  border: Border(
                    top: BorderSide(color: scheme.outlineVariant, width: 0.5),
                  ),
                  items: [
                    for (final (i, d) in shellDestinations.indexed)
                      BottomNavigationBarItem(
                        icon: _tabIcon(i, d.iosIcon),
                        activeIcon: _tabIcon(i, d.iosSelectedIcon),
                        label: d.label,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
