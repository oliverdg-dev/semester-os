import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme/app_theme.dart';
import '../../app/theme/tokens.dart';
import 'reading_width_sliver.dart';
import 'undo_snackbar.dart';
import 'window_controls.dart';

/// Page frame for a top-level destination (DESIGN_SYSTEM §7 PageHeader):
/// - iOS: a large title that collapses to an inline title on scroll, with
///   Settings at the trailing edge (HIG).
/// - Android: a pinned Material top app bar with Settings as an action.
/// The page always scrolls, so content never clips at large text sizes, and
/// the body is capped at the reading width, aligned to the start edge
/// (RESPONSIVE_DESIGN §1).
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required Widget this.body,
    this.dateLine,
    this.showSettings = true,
    this.addAction,
    this.fullWidth = false,
  }) : header = null,
       sliver = null,
       itemCount = 0,
       itemBuilder = null;

  /// A page whose content is a long list: [header] first, then [itemCount]
  /// items built lazily (RESPONSIVE_DESIGN §4), all inside the same bounded
  /// column as [body] on the other constructor.
  const PageScaffold.list({
    super.key,
    required this.title,
    this.header,
    this.sliver,
    required this.itemCount,
    required IndexedWidgetBuilder this.itemBuilder,
    this.dateLine,
    this.showSettings = true,
    this.addAction,
    this.fullWidth = false,
  }) : body = null;

  final String title;
  final Widget? body;
  final Widget? header;

  /// Between [header] and the items, for content with a part that stays pinned.
  final Widget? sliver;
  final int itemCount;
  final IndexedWidgetBuilder? itemBuilder;

  /// Optional line under the title, e.g. "Monday 12 October" on Today.
  final String? dateLine;
  final bool showSettings;

  /// The page's "add" action (BD6): a "+" in the navigation bar on iOS, a FAB
  /// on Android.
  final PageAddAction? addAction;

  /// True for content that needs the whole window width (the Plan's time
  /// grids): the body is not capped at the reading width.
  final bool fullWidth;

  @override
  Widget build(BuildContext context) {
    final cupertino = isCupertinoPlatform(Theme.of(context).platform);
    final gutter = pageGutter(context);
    final add = addAction;
    // Room under the last row so a FAB never covers it: the page's own, or the
    // shell's, which floats over a compact page that has none.
    final underFab =
        add != null &&
        !cupertino &&
        (add.showFabOnAndroid ||
            WidthClass.ofSize(MediaQuery.sizeOf(context)) ==
                WidthClass.compact);
    final bottom = underFab ? Space.xxxl * 2 : Space.xxl;
    return Scaffold(
      floatingActionButton: add == null || cupertino || !add.showFabOnAndroid
          ? null
          : _PageAddButton(add),
      body: CustomScrollView(
        slivers: [
          if (cupertino) _iosBar(context) else _materialBar(context, gutter),
          SliverSafeArea(
            top: false,
            sliver: SliverPadding(
              padding: EdgeInsets.fromLTRB(gutter, 0, gutter, bottom),
              sliver: fullWidth
                  ? SliverMainAxisGroup(slivers: _content(context))
                  : SliverReadingWidth(
                      maxExtent: Space.maxContentWidth,
                      sliver: SliverMainAxisGroup(slivers: _content(context)),
                    ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _content(BuildContext context) {
    final top = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (dateLine != null)
          Padding(
            // On iOS the bar's hairline sits right above; clear of it.
            padding: EdgeInsets.only(
              top: isCupertinoPlatform(Theme.of(context).platform)
                  ? Space.sm
                  : 0,
              bottom: Space.lg,
            ),
            child: Text(dateLine!, style: context.appText.dateLine),
          ),
        ?body,
        ?header,
      ],
    );
    return [
      SliverToBoxAdapter(child: top),
      ?sliver,
      if (itemBuilder != null)
        SliverList.builder(itemCount: itemCount, itemBuilder: itemBuilder!),
    ];
  }

  Widget _iosBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // The bar shares the page color; its separator appears only once content
    // scrolls under it (HIG). The bar does that only when told the page color,
    // as a CupertinoPageScaffold would.
    final page = Theme.of(context).scaffoldBackgroundColor;
    final bar = CupertinoSliverNavigationBar(
      largeTitle: Text(title),
      backgroundColor: page,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (addAction != null)
            Semantics(
              label: addAction!.label,
              button: true,
              excludeSemantics: true,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: addAction!.onPressed,
                child: Icon(CupertinoIcons.add, color: scheme.primary),
              ),
            ),
          if (showSettings)
            Semantics(
              label: 'Settings',
              button: true,
              excludeSemantics: true,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size(44, 44),
                onPressed: () =>
                    context.pushNamed(Routes.settingsHere(context)),
                child: Icon(CupertinoIcons.gear, color: scheme.primary),
              ),
            ),
        ],
      ),
    );
    return CupertinoPageScaffoldBackgroundColor(color: page, child: bar);
  }

  Widget _materialBar(BuildContext context, double gutter) => SliverAppBar(
    pinned: true,
    title: Text(title),
    titleSpacing: gutter,
    actions: [
      if (showSettings)
        IconButton(
          icon: const Icon(Icons.settings_outlined),
          tooltip: 'Settings',
          onPressed: () => context.pushNamed(Routes.settingsHere(context)),
        ),
      const SizedBox(width: Space.sm),
    ],
  );
}

/// The page's add button. While a snackbar leaves the page too short for it,
/// it is empty rather than gone, so it leaves at once instead of animating out
/// across the top bar.
class _PageAddButton extends StatelessWidget {
  const _PageAddButton(this.action);

  final PageAddAction action;

  @override
  Widget build(BuildContext context) => SnackBarReflow.crowds(context)
      ? const SizedBox.shrink()
      : FloatingActionButton(
          onPressed: action.onPressed,
          tooltip: action.label,
          child: const Icon(Icons.add),
        );
}

/// The "add" action of a page (a new task, a new subject).
class PageAddAction {
  const PageAddAction({
    required this.label,
    required this.onPressed,
    this.showFabOnAndroid = true,
  });

  /// Accessible name and tooltip, e.g. "Add task".
  final String label;
  final VoidCallback onPressed;

  /// False when Android reaches this action elsewhere (the shell's quick-add
  /// button: on Today and Plan, and for tasks on Tasks from 600 dp), so the
  /// page adds only the iOS "+". On a compact window the shell's button floats
  /// over the page, so the page still leaves room for it.
  final bool showFabOnAndroid;
}

/// Page gutter for the current window (RESPONSIVE_DESIGN §1). On iOS it
/// matches the navigation bar's 16 pt inset at every size so content lines up
/// with the large title.
double pageGutter(BuildContext context) =>
    isCupertinoPlatform(Theme.of(context).platform) ||
        WidthClass.ofSize(MediaQuery.sizeOf(context)) == WidthClass.compact
    ? Space.gutterCompact
    : Space.xl;

/// Pops the page it is on once [close] is true: its own route in its own
/// navigator, never a dialog or page above it. While something is above it,
/// or its tab is hidden, it waits.
class CloseOwnPage extends StatefulWidget {
  const CloseOwnPage({super.key, required this.close, required this.child});

  final bool close;
  final Widget child;

  @override
  State<CloseOwnPage> createState() => _CloseOwnPageState();
}

class _CloseOwnPageState extends State<CloseOwnPage> {
  bool _closed = false;

  @override
  Widget build(BuildContext context) {
    final current = ModalRoute.isCurrentOf(context) ?? false;
    final shown = TickerMode.valuesOf(context).enabled;
    if (widget.close && !_closed && current && shown) {
      _closed = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) Navigator.of(context).pop();
      });
    }
    return widget.child;
  }
}

/// Marks what is drawn beside another part of the screen (master-detail): its
/// pushed pages close instead of going back.
class PaneScope extends InheritedWidget {
  const PaneScope({super.key, required this.inPane, required super.child});

  final bool inPane;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaneScope>()?.inPane ?? false;

  @override
  bool updateShouldNotify(PaneScope old) => inPane != old.inPane;
}

/// Frame for a pushed screen (Settings, details). iOS gets the system
/// navigation bar with a centered title and the back chevron; Android a
/// Material top app bar. The body is responsible for its own scrolling.
class DetailScaffold extends StatelessWidget {
  const DetailScaffold({
    super.key,
    required this.title,
    required this.body,
    this.actions = const [],
    this.bottomBar,
  });

  final String title;
  final Widget body;

  /// A bar pinned under the body (a Continue button). It is the Scaffold's
  /// own bottom bar, so a snackbar rests above it instead of covering it.
  final Widget? bottomBar;

  /// Bar actions at the trailing edge (e.g. Save on a form): a trailing row in
  /// the iOS navigation bar, app bar actions on Android.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final bar = bottomBar;
    if (bar == null) return _scaffold(context, null);
    return SnackBarAboveBar(
      bar: bar,
      builder: (bar) => _scaffold(context, bar),
    );
  }

  Widget _scaffold(BuildContext context, Widget? bottomBar) {
    final theme = Theme.of(context);
    final pane = PaneScope.of(context);
    final canPop = ModalRoute.of(context)?.canPop ?? false;
    if (isCupertinoPlatform(theme.platform)) {
      // A pane's page sits beside the list, away from the window's corner.
      final inset = pane ? 0.0 : windowControlsInset(context);
      return Scaffold(
        appBar: CupertinoNavigationBar(
          automaticallyImplyLeading: false,
          leading: !canPop
              ? null
              : Padding(
                  padding: EdgeInsets.only(left: inset),
                  child: pane
                      ? const _IosCloseButton()
                      : const _IosBackButton(),
                ),
          middle: barTitle(title, inset: inset),
          trailing: actions.isEmpty
              ? null
              : Row(mainAxisSize: MainAxisSize.min, children: actions),
          backgroundColor: theme.scaffoldBackgroundColor,
          border: Border(
            bottom: BorderSide(
              color: theme.colorScheme.outlineVariant,
              width: 0.5,
            ),
          ),
        ),
        body: body,
        bottomNavigationBar: bottomBar,
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        // In a pane the page is closed, not gone back from.
        leading: pane && canPop ? const CloseButton() : null,
        // With no Back button the title starts at the content's margin.
        titleSpacing: canPop ? null : pageGutter(context),
        actions: actions,
      ),
      body: body,
      bottomNavigationBar: bottomBar,
    );
  }
}

/// The iOS back chevron, announced as one "Back" button. Flutter's own
/// implied back button has a tappable outer node with no label (the label
/// sits on an inner node), which fails the labeled-tap-target guideline.
class _IosBackButton extends StatelessWidget {
  const _IosBackButton();

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: 'Back',
    excludeSemantics: true,
    onTap: () => Navigator.of(context).maybePop(),
    child: CupertinoNavigationBarBackButton(
      onPressed: () => Navigator.of(context).maybePop(),
    ),
  );
}

/// The iOS close button of a page shown in a pane.
class _IosCloseButton extends StatelessWidget {
  const _IosCloseButton();

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    button: true,
    label: 'Close',
    excludeSemantics: true,
    onTap: () => Navigator.of(context).maybePop(),
    child: CupertinoButton(
      padding: EdgeInsets.zero,
      minimumSize: const Size(44, 44),
      onPressed: () => Navigator.of(context).maybePop(),
      child: const Icon(CupertinoIcons.xmark),
    ),
  );
}
