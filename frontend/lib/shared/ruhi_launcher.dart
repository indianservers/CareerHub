part of '../main.dart';

/// Keeps the chat launcher out of controls, with a reserved place to dock.
class RuhiLauncherLayer extends StatefulWidget {
  final Widget child;
  final bool enabled;
  final String page;
  final VoidCallback onOpen;
  const RuhiLauncherLayer({
    super.key,
    required this.child,
    required this.enabled,
    required this.page,
    required this.onOpen,
  });
  @override
  State<RuhiLauncherLayer> createState() => _RuhiLauncherLayerState();
}

class _RuhiLauncherLayerState extends State<RuhiLauncherLayer> {
  static const size = 44.0, lane = 56.0, margin = 6.0;
  final surface = GlobalKey(), content = GlobalKey();
  Offset? position;
  Offset dragAnchor = Offset.zero;
  Size bounds = Size.zero;
  bool wide = true, dragging = false, scheduled = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(observeFrame);
  }

  void observeFrame(Duration _) {
    if (!mounted) return;
    // Observe naturally occurring frames without requesting an animation loop.
    // Newly loaded controls and tab changes must not appear beneath the bot.
    if (widget.enabled && position != null && !dragging) {
      final docked = wide
          ? position!.dx >= bounds.width - lane
          : position!.dy >= bounds.height - lane;
      if (!docked) settle();
    }
    WidgetsBinding.instance.addPostFrameCallback(observeFrame);
  }

  Offset clamp(Offset point) => Offset(
    point.dx.clamp(margin, math.max(margin, bounds.width - size - margin)),
    point.dy.clamp(margin, math.max(margin, bounds.height - size - margin)),
  );
  Offset get dock => wide
      ? Offset(
          bounds.width - lane + (lane - size) / 2,
          bounds.height - size - 18,
        )
      : Offset(
          bounds.width - size - 18,
          bounds.height - lane + (lane - size) / 2,
        );
  List<Rect> controls() {
    final origin = surface.currentContext?.findRenderObject();
    if (origin is! RenderBox || !origin.attached || !origin.hasSize) return [];
    final rectangles = <Rect>[];
    void visit(Element element) {
      if (!element.mounted) return;
      final w = element.widget;
      // Retained detail tabs keep old child sizes even when their ancestors
      // have no current layout. Hidden controls must not be measured or dodged.
      if (w is Offstage && w.offstage ||
          w is Visibility && !w.visible ||
          w is TickerMode && !w.enabled) {
        return;
      }
      if (w is ButtonStyleButton ||
          w is IconButton ||
          w is FloatingActionButton ||
          w is InkResponse ||
          w is TextField ||
          w is Checkbox ||
          w is Switch ||
          w is Slider ||
          w is Text ||
          w is RichText ||
          w is SelectableText) {
        final render = element.findRenderObject();
        bool laidOut(RenderObject? node) {
          while (node != null) {
            if (node is RenderBox && !node.hasSize) return false;
            if (node is RenderSliver && node.geometry == null) return false;
            if (node == origin) return true;
            node = node.parent;
          }
          return false;
        }

        if (render is RenderBox &&
            render.attached &&
            render.hasSize &&
            laidOut(render)) {
          final offset = origin.globalToLocal(
            render.localToGlobal(Offset.zero),
          );
          if (!offset.dx.isFinite || !offset.dy.isFinite) return;
          final rect = offset & render.size;
          if (rect.overlaps(Offset.zero & bounds)) {
            rectangles.add(rect.inflate(5));
          }
        }
      }
      element.visitChildren(visit);
    }

    content.currentContext?.visitChildElements(visit);
    return rectangles;
  }

  void settle() {
    if (!mounted || dragging || !widget.enabled || bounds.isEmpty) return;
    final blocked = controls();
    bool free(Offset point) =>
        !blocked.any((rect) => rect.overlaps(point & const Size(size, size)));
    final wanted = clamp(position ?? dock);
    Offset target = wanted;
    if (!free(wanted)) {
      target = clamp(dock);
      // Search locally before falling back to the guaranteed empty dock lane.
      outer:
      for (double distance = 12; distance <= 180; distance += 12) {
        for (final delta in [
          Offset(distance, 0),
          Offset(-distance, 0),
          Offset(0, distance),
          Offset(0, -distance),
          Offset(distance, distance),
          Offset(-distance, distance),
          Offset(distance, -distance),
          Offset(-distance, -distance),
        ]) {
          final candidate = clamp(wanted + delta);
          if (free(candidate)) {
            target = candidate;
            break outer;
          }
        }
      }
    }
    if (position != target) setState(() => position = target);
  }

  void checkAfterLayout() {
    if (scheduled) return;
    scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      scheduled = false;
      settle();
    });
  }

  @override
  void didUpdateWidget(covariant RuhiLauncherLayer old) {
    super.didUpdateWidget(old);
    if (old.page != widget.page || old.enabled != widget.enabled) {
      position = null;
      checkAfterLayout();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return LayoutBuilder(
      builder: (context, box) {
        if (!box.hasBoundedWidth || !box.hasBoundedHeight) return widget.child;
        final next = Size(box.maxWidth, box.maxHeight);
        wide = box.maxWidth >= 700;
        if (bounds != next) {
          bounds = next;
          checkAfterLayout();
        }
        final point = clamp(position ?? dock);
        final body = NotificationListener<ScrollNotification>(
          onNotification: (notice) {
            if (notice is ScrollEndNotification) checkAfterLayout();
            return false;
          },
          child: SizedBox.expand(key: content, child: widget.child),
        );
        return Stack(
          key: surface,
          children: [
            Positioned.fill(
              child: wide
                  ? Row(
                      children: [
                        Expanded(child: body),
                        const SizedBox(width: lane),
                      ],
                    )
                  : Column(
                      children: [
                        Expanded(child: body),
                        const SizedBox(height: lane),
                      ],
                    ),
            ),
            Positioned(
              left: point.dx,
              top: point.dy,
              child: MouseRegion(
                cursor: dragging
                    ? SystemMouseCursors.grabbing
                    : SystemMouseCursors.grab,
                child: GestureDetector(
                  key: const ValueKey('ruhi-draggable-launcher'),
                  behavior: HitTestBehavior.opaque,
                  onPanDown: (event) => dragAnchor = event.localPosition,
                  onPanStart: (_) => setState(() => dragging = true),
                  onPanUpdate: (event) {
                    final render = surface.currentContext?.findRenderObject();
                    if (render is RenderBox &&
                        render.attached &&
                        render.hasSize) {
                      setState(
                        () => position = clamp(
                          render.globalToLocal(event.globalPosition) -
                              dragAnchor,
                        ),
                      );
                    }
                  },
                  onPanEnd: (_) {
                    setState(() => dragging = false);
                    settle();
                  },
                  onPanCancel: () {
                    setState(() => dragging = false);
                    settle();
                  },
                  child: SizedBox(
                    width: size,
                    height: size,
                    child: FloatingActionButton.small(
                      heroTag: 'ruhi-bot',
                      tooltip: 'Chat with Ruhi Robo · drag to move',
                      onPressed: widget.onOpen,
                      child: const Icon(Icons.support_agent_rounded),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
