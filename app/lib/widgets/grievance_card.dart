import 'package:flutter/material.dart';

import '../models/grievance.dart';
import '../theme/filters.dart';
import '../theme/ye_ke.dart';

/// The A4-ratio grievance card. Tapping opens the subject menu as an overlay
/// anchored INSIDE the card at top-left + (12,12). Being an overlay it is never
/// clipped by the rectangle or the carousel's PageView, and it scrolls so every
/// subject stays reachable. It scales/fades in and reverses out (no pop-in).
/// A down-arrow floats BELOW the panel (bottom: -20) when there is more to
/// scroll; it slides in 100ms after the open transition and hides at the end.
/// Picking one emits it upward; the screen handles the location + agency gate.
class GrievanceCard extends StatefulWidget {
  const GrievanceCard({super.key, required this.onSelect});

  final ValueChanged<GrievanceSubject> onSelect;

  @override
  State<GrievanceCard> createState() => _GrievanceCardState();
}

class _GrievanceCardState extends State<GrievanceCard>
    with SingleTickerProviderStateMixin {
  static const _a4 = 1 / 1.4142; // portrait A4 width:height

  final LayerLink _link = LayerLink();
  final GlobalKey _anchorKey = GlobalKey();
  OverlayEntry? _entry;

  /// Whether the below-panel scroll arrow should show. Owned here (the arrow
  /// lives outside the panel's clip); the menu drives it from scroll state.
  final ValueNotifier<bool> _arrow = ValueNotifier<bool>(false);

  /// Where the user tapped, in card-local coords: the menu opens there.
  Offset _tap = Offset.zero;

  late final AnimationController _ctl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  );
  late final CurvedAnimation _curve = CurvedAnimation(
    parent: _ctl,
    curve: Curves.easeOutCubic,
  );

  @override
  void dispose() {
    _entry?.remove();
    _entry = null;
    _arrow.dispose();
    _curve.dispose();
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _close() {
    final entry = _entry;
    if (entry == null) return Future.value();
    _arrow.value = false;
    return _ctl.reverse().whenComplete(() {
      entry.remove();
      if (_entry == entry) _entry = null;
    });
  }

  void _open() {
    if (_entry != null) {
      _close();
      return;
    }
    final box = _anchorKey.currentContext?.findRenderObject() as RenderBox?;
    final width = (box?.size.width ?? 240) - 24;
    _arrow.value = false;

    final entry = OverlayEntry(
      builder: (_) => Stack(
        children: [
          // Near-clear but hit-testable scrim: tap outside closes.
          Positioned.fill(
            child: GestureDetector(
              onTap: _close,
              child: FadeTransition(
                opacity: _ctl,
                child: Container(color: const Color(0x01000000)),
              ),
            ),
          ),
          CompositedTransformFollower(
            link: _link,
            targetAnchor: Alignment.topLeft,
            followerAnchor: Alignment.topLeft,
            offset: _tap,
            child: SizedBox(
              width: width,
              // clip none so the arrow can sit BELOW the panel (bottom: -20).
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ScaleTransition(
                    scale: _curve,
                    alignment: Alignment.topLeft,
                    child: FadeTransition(
                      opacity: _ctl,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: BackdropFilter(
                          filter: YeKeFilters.blurMd,
                          child: Material(
                            color: YeKe.night.withValues(alpha: 0.5),
                            child: _SubjectMenu(
                              openCtl: _ctl,
                              arrow: _arrow,
                              onPick: (s) async {
                                // Overlay fully out before we navigate / toast.
                                await _close();
                                widget.onSelect(s);
                              },
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    // ~5px of clear air between the panel bottom and the arrow.
                    bottom: -27,
                    child: IgnorePointer(
                      // Fade with the panel so the arrow never outlives it.
                      child: FadeTransition(
                        opacity: _ctl,
                        child: Center(
                        child: ValueListenableBuilder<bool>(
                          valueListenable: _arrow,
                          builder: (_, show, __) => AnimatedSlide(
                            offset: show ? Offset.zero : const Offset(0, -0.6),
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: AnimatedOpacity(
                              opacity: show ? 1 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: _arrowChip(),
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
        ],
      ),
    );
    _entry = entry;
    Overlay.of(context).insert(entry);
    _ctl.forward(from: 0);
  }

  Widget _arrowChip() => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
    decoration: BoxDecoration(
      color: YeKe.abyss.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(10),
    ),
    child: const Icon(Icons.keyboard_arrow_down, color: YeKe.white, size: 18),
  );

  @override
  Widget build(BuildContext context) {
    return CompositedTransformTarget(
      link: _link,
      child: AspectRatio(
        aspectRatio: _a4,
        child: GestureDetector(
          onTapDown: (d) => _tap = d.localPosition,
          onTap: _open,
          child: Container(
            key: _anchorKey,
            // A4 paper, square corners.
            decoration: const BoxDecoration(color: YeKe.paper),
            child: const Center(
              child: Padding(
                padding: EdgeInsets.all(16),
                child: Text(
                  'Grievance',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: YeKe.dusky,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    fontFamily: 'Faculty',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The dropdown body: the curated subjects, scrollable if the panel is short.
/// Reports "more below" into [arrow] (the below-panel indicator); slides that
/// in 100ms after the open transition and hides once the list can't scroll.
class _SubjectMenu extends StatefulWidget {
  const _SubjectMenu({
    required this.onPick,
    required this.openCtl,
    required this.arrow,
  });

  final ValueChanged<GrievanceSubject> onPick;
  final AnimationController openCtl;
  final ValueNotifier<bool> arrow;

  @override
  State<_SubjectMenu> createState() => _SubjectMenuState();
}

class _SubjectMenuState extends State<_SubjectMenu> {
  final ScrollController _scroll = ScrollController();
  bool _canDown = false;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_sync);
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());
    if (widget.openCtl.status == AnimationStatus.completed) {
      _arm();
    } else {
      widget.openCtl.addStatusListener(_onOpenStatus);
    }
  }

  @override
  void dispose() {
    widget.openCtl.removeStatusListener(_onOpenStatus);
    _scroll.removeListener(_sync);
    _scroll.dispose();
    super.dispose();
  }

  void _onOpenStatus(AnimationStatus s) {
    if (s == AnimationStatus.completed) {
      widget.openCtl.removeStatusListener(_onOpenStatus);
      _arm();
    }
  }

  void _arm() {
    Future.delayed(const Duration(milliseconds: 100), () {
      if (!mounted) return;
      _ready = true;
      _sync();
    });
  }

  void _sync() {
    if (!_scroll.hasClients) return;
    _canDown = _scroll.position.extentAfter > 1;
    widget.arrow.value = _ready && _canDown;
  }

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 320),
      child: ListView.separated(
        controller: _scroll,
        shrinkWrap: true,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: kGrievanceSubjects.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, color: Color(0x33FFFFFF)),
        itemBuilder: (context, i) {
          final s = kGrievanceSubjects[i];
          return InkWell(
            onTap: () => widget.onPick(s),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              child: Text(
                s.label,
                style: const TextStyle(
                  color: YeKe.white,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
