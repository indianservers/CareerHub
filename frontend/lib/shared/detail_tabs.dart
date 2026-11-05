part of '../main.dart';

String detailTabId(String label) => label
    .toLowerCase()
    .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
    .replaceAll(RegExp(r'-$'), '');

class DetailPane {
  final String label;
  final IconData icon;
  final List<Widget> children;
  const DetailPane(this.label, this.icon, this.children);
}

/// URL-backed tabs with lazy mounting. Visited panels retain their controllers,
/// requests and selection, but are excluded from focus/semantics when hidden.
class DetailTabbedPage extends StatefulWidget {
  final List<Widget> header;
  final List<DetailPane> panes;
  final String? selected;
  final ValueChanged<String>? onSelected;
  final bool retainPanels;
  final int cacheVersion;
  const DetailTabbedPage({
    super.key,
    required this.header,
    required this.panes,
    this.selected,
    this.onSelected,
    this.retainPanels = true,
    this.cacheVersion = 0,
  });
  @override
  State<DetailTabbedPage> createState() => _DetailTabbedPageState();
}

class _DetailTabbedPageState extends State<DetailTabbedPage> {
  final visited = <String>{};
  final requests = <String, Future<dynamic>>{};
  @override
  void didUpdateWidget(DetailTabbedPage old) {
    super.didUpdateWidget(old);
    if (old.cacheVersion != widget.cacheVersion) requests.clear();
  }

  final offsets = <String, double>{};
  final scroll = ScrollController();
  String? previous;
  String? localSelection;
  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    final uri = router == null ? Uri(path: '/') : GoRouterState.of(context).uri;
    final active = widget.panes.firstWhere(
      (p) =>
          widget.selected == p.label ||
          (widget.selected == null &&
              (localSelection ?? uri.queryParameters['tab']) ==
                  detailTabId(p.label)),
      orElse: () => widget.panes.first,
    );
    visited.add(active.label);
    if (previous != active.label) {
      if (previous != null && scroll.hasClients) {
        offsets[previous!] = scroll.offset;
      }
      previous = active.label;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && scroll.hasClients) {
          scroll.jumpTo(
            (offsets[active.label] ?? 0).clamp(
              0,
              scroll.position.maxScrollExtent,
            ),
          );
        }
      });
    }
    final inset = MediaQuery.sizeOf(context).width < 700 ? 12.0 : 20.0;
    return DetailRequestScope(
      requests: requests,
      child: CustomScrollView(
        controller: scroll,
        slivers: [
          SliverPadding(
            padding: EdgeInsets.fromLTRB(inset, 8, inset, 8),
            sliver: SliverList.list(children: widget.header),
          ),
          SliverPersistentHeader(
            pinned: true,
            delegate: _DetailTabsHeader(
              height:
                  (UiLayout.mobile(context) ? 48 : 52) *
                  MediaQuery.textScalerOf(context).scale(1).clamp(1, 1.7),
              child: CampusDetailTabs(
                panes: widget.panes,
                selected: active.label,
                onSelected: (label) async {
                  if (label == active.label) return;
                  if (!await confirmDetailExit(context)) return;
                  if (!context.mounted) return;
                  if (widget.onSelected != null) {
                    widget.onSelected!(label);
                    return;
                  }
                  if (router == null) {
                    setState(() => localSelection = detailTabId(label));
                    return;
                  }
                  context.go(
                    uri
                        .replace(
                          queryParameters: {
                            ...uri.queryParameters,
                            'tab': detailTabId(label),
                          },
                        )
                        .toString(),
                  );
                },
              ),
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              inset,
              UiLayout.mobile(context) ? 10 : 16,
              inset,
              UiLayout.mobile(context) ? 16 : 24,
            ),
            sliver: SliverToBoxAdapter(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final pane in widget.panes)
                    if (widget.retainPanels
                        ? visited.contains(pane.label)
                        : pane.label == active.label)
                      Offstage(
                        key: ValueKey(pane.label),
                        offstage: pane.label != active.label,
                        child: ExcludeFocus(
                          excluding: pane.label != active.label,
                          child: ExcludeSemantics(
                            excluding: pane.label != active.label,
                            child: TickerMode(
                              enabled: pane.label == active.label,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: pane.children,
                              ),
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailTabsHeader extends SliverPersistentHeaderDelegate {
  final Widget child;
  final double height;
  _DetailTabsHeader({required this.child, required this.height});
  @override
  double get minExtent => height;
  @override
  double get maxExtent => height;
  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => SizedBox(
    height: height,
    child: Material(
      color: Colors.white,
      elevation: overlapsContent ? 2 : 0,
      child: child,
    ),
  );
  @override
  bool shouldRebuild(_DetailTabsHeader old) => true;
}

class CampusDetailTabs extends StatefulWidget {
  final List<DetailPane> panes;
  final String selected;
  final FutureOr<void> Function(String) onSelected;
  const CampusDetailTabs({
    super.key,
    required this.panes,
    required this.selected,
    required this.onSelected,
  });
  @override
  State<CampusDetailTabs> createState() => _CampusDetailTabsState();
}

class _CampusDetailTabsState extends State<CampusDetailTabs>
    with SingleTickerProviderStateMixin {
  late final TabController controller = TabController(
    length: widget.panes.length,
    vsync: this,
    initialIndex: widget.panes
        .indexWhere((p) => p.label == widget.selected)
        .clamp(0, widget.panes.length - 1),
  );
  @override
  void didUpdateWidget(CampusDetailTabs old) {
    super.didUpdateWidget(old);
    final index = widget.panes.indexWhere((p) => p.label == widget.selected);
    if (index >= 0 && index != controller.index) controller.animateTo(index);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onKeyEvent: (node, event) {
      if (event is! KeyDownEvent) return KeyEventResult.ignored;
      final current = widget.panes.indexWhere(
        (p) => p.label == widget.selected,
      );
      int? next;
      if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
        next = (current + 1) % widget.panes.length;
      }
      if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
        next = (current - 1 + widget.panes.length) % widget.panes.length;
      }
      if (event.logicalKey == LogicalKeyboardKey.home) next = 0;
      if (event.logicalKey == LogicalKeyboardKey.end) {
        next = widget.panes.length - 1;
      }
      if (next == null) return KeyEventResult.ignored;
      widget.onSelected(widget.panes[next].label);
      return KeyEventResult.handled;
    },
    child: TabBar(
      controller: controller,
      isScrollable: true,
      tabAlignment: TabAlignment.start,
      labelColor: blue,
      unselectedLabelColor: muted,
      indicatorColor: blue,
      indicatorWeight: 3,
      dividerColor: const Color(0xFFE3EAF5),
      labelStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
      onTap: (index) async {
        await Future.sync(() => widget.onSelected(widget.panes[index].label));
        if (!mounted) return;
        final selected = widget.panes.indexWhere(
          (p) => p.label == widget.selected,
        );
        if (selected >= 0 && controller.index != selected) {
          controller.animateTo(selected);
        }
      },
      tabs: [
        for (final pane in widget.panes)
          Tab(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(pane.icon, size: 17),
                const SizedBox(width: 8),
                Text(pane.label),
              ],
            ),
          ),
      ],
    ),
  );
}

class DetailRequestScope extends InheritedWidget {
  final Map<String, Future<dynamic>> requests;
  const DetailRequestScope({
    super.key,
    required this.requests,
    required super.child,
  });
  @override
  bool updateShouldNotify(DetailRequestScope old) => old.requests != requests;
}
