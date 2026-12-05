import 'dart:async';
import 'dart:ui';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/agency.dart';
import '../models/grievance.dart';
import '../screens/ask_screen.dart';
import '../screens/grievance_report_screen.dart';
import '../services/account_link_state.dart';
import '../services/yeke_toast.dart';
import '../services/location_state.dart';
import '../theme/filters.dart';
import '../theme/ye_ke.dart';

import '../widgets/ask_bar.dart';
import '../theme/breakpoints.dart';
import '../theme/sway.dart';
import '../widgets/grievance_card.dart';
import '../widgets/link_account_modal.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

bool _bm = false;

String get _placeholder =>
    _bm ? 'Adakah polis mengganggu anda ?' : 'Are the cops bothering you ?';

class _ChatScreenState extends State<ChatScreen> {
  void _showToast(
    String text, {
    String actionLabel = 'Dismiss',
    VoidCallback? onAction,
  }) {
    YekeToast.show(text, actionLabel: actionLabel, onAction: onAction);
  }

  void _ask(String question) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => AskScreen(question: question)));
  }

  Future<void> _onSubjectSelected(GrievanceSubject subject) async {
    // Gate 1: a grievance is a real government submission — require a linked
    // account (handle + password), not just an anonymous id.
    await AccountLinkState.refresh();
    if (!mounted) return;
    if (!AccountLinkState.isLinked) {
      _showToast(
        'Link your account to submit a grievance.',
        actionLabel: 'Link',
        onAction: () => showLinkAccountModal(context, behindBottomBar: true),
      );
      return;
    }

    // Gate 2: we route by where the user is standing — location must be on.
    await LocationState.refresh();
    if (!mounted) return;
    if (!LocationState.granted || !LocationState.deviceLocationOn.value) {
      _showToast(
        'Enable location to submit a grievance.',
        actionLabel: kIsWeb ? 'Dismiss' : 'Settings',
        onAction: kIsWeb ? null : () => unawaited(openAppSettings()),
      );
      return;
    }

    Position? pos;
    try {
      pos = await Geolocator.getCurrentPosition();
    } catch (_) {
      pos = null;
    }
    final fix = pos;
    if (fix == null) {
      _showToast('Could not get your location.');
      return;
    }

    // Gate 3: resolve the responsible agency. Infer when we can; otherwise ask.
    await AgencyResolver.load();
    if (!mounted) return;
    GrievanceAgency? agency = await AgencyResolver.infer(
      fix.latitude,
      fix.longitude,
    );
    agency ??= await _pickAgency();
    final chosen = agency;
    if (chosen == null) return;

    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => GrievanceReportScreen(
          subject: subject,
          // cpLocation is required text; coords are honest until we
          // reverse-geocode an address for the spot.
          location:
              '${fix.latitude.toStringAsFixed(5)}, ${fix.longitude.toStringAsFixed(5)}',
          latLng: '${fix.latitude},${fix.longitude}',
          municipal: chosen.municipal,
          targetId: chosen.targetId,
          targetOri: chosen.targetOri,
          cascade: chosen.cascade,
        ),
      ),
    );
  }

  Future<GrievanceAgency?> _pickAgency() {
    final all = AgencyResolver.all;
    return showModalBottomSheet<GrievanceAgency>(
      context: context,
      backgroundColor: YeKe.cream,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.55,
        minChildSize: 0.25,
        maxChildSize: 0.9,
        builder: (_, scroll) => all.isEmpty
            ? const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'Agency data not loaded yet.',
                    style: TextStyle(color: YeKe.night),
                  ),
                ),
              )
            : ListView.builder(
                controller: scroll,
                itemCount: all.length,
                itemBuilder: (_, i) {
                  final a = all[i];
                  return ListTile(
                    title: Text(
                      a.label,
                      style: const TextStyle(color: YeKe.night),
                    ),
                    subtitle: Text(
                      a.pathLabels.join(' › '),
                      style: const TextStyle(color: YeKe.leather, fontSize: 12),
                    ),
                    onTap: () => Navigator.pop(context, a),
                  );
                },
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDesktop = Breakpoints.isDesktop(context);

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [YeKe.night, YeKe.bg1],
        ),
      ),
      child: Stack(
        children: [
          // Grain sits on the gradient, behind the input and the brain art.
          const Positioned.fill(child: GrainOverlay()),
          SafeArea(
            child: Stack(
              children: [
                // Top carousel: grievance card now, Recents later. Full-bleed
                // horizontally, padding lives inside the pages.
                Text("hi"),
                Align(
                  alignment: Alignment.topCenter,
                  child: _GrievanceCarousel(
                    showRecents: false,
                    onGrievanceSelect: _onSubjectSelected,
                  ),
                ),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isDesktop ? ContentWidth.chat : double.infinity,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 45),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.end,
                            children: [
                              const YeKeBrain(width: 120),
                              Transform.rotate(
                                angle: 0.16,
                                child: Image.asset(
                                  'assets/images/chat-descriptor-pic.webp',
                                  width: 80,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          AskBar(hint: _placeholder, onSubmit: _ask),
                        ],
                      ),
                    ),
                  ),
                ),

                Align(
                  alignment: Alignment.bottomCenter,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: isDesktop ? ContentWidth.chat : double.infinity,
                    ),
                    child: DraggableScrollableSheet(
                      minChildSize: 0.02,
                      initialChildSize: 0.03,
                      maxChildSize: 0.30,
                      snap: true,
                      builder: (context, scrollController) {
                        return ClipRRect(
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(12),
                          ),
                          child: BackdropFilter(
                            filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                            child: Container(
                              decoration: BoxDecoration(
                                color: YeKe.leather.withValues(alpha: 0.6),
                                border: const Border(
                                  top: BorderSide(color: Color(0x33FFFFFF)),
                                ),
                              ),
                              child: ListView(
                                controller: scrollController,
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          boxShadow: [
                                            BoxShadow(
                                              blurRadius: 6,
                                              offset: Offset(0, 6),
                                              blurStyle: BlurStyle.inner,
                                            ),
                                          ],
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          color: YeKe.stand,
                                        ),
                                        child: Text(
                                          "Urgent Mode",
                                          style: TextStyle(
                                            fontSize: 18,
                                            color: Color(0xFF000000),
                                            fontWeight: FontWeight.w800,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                  Padding(
                                    padding: const EdgeInsets.all(24),
                                    child: Align(
                                      alignment: Alignment.centerRight,
                                      child: Container(
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          boxShadow: [
                                            BoxShadow(
                                              blurRadius: 6,
                                              offset: Offset(0, 6),
                                              blurStyle: BlurStyle.inner,
                                            ),
                                          ],
                                          borderRadius: BorderRadius.circular(
                                            12,
                                          ),
                                          color: YeKe.rotom,
                                        ),
                                        child: Text(
                                          "Voice Mode",
                                          style: TextStyle(
                                            fontSize: 18,
                                            color: Color(0xFF000000),
                                            fontWeight: FontWeight.w800,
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
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _GrievanceCarousel extends StatefulWidget {
  const _GrievanceCarousel({
    required this.showRecents,
    required this.onGrievanceSelect,
  });

  final bool showRecents;
  final ValueChanged<GrievanceSubject> onGrievanceSelect;

  @override
  State<_GrievanceCarousel> createState() => _GrievanceCarouselState();
}

class _GrievanceCarouselState extends State<_GrievanceCarousel> {
  final _controller = PageController();
  int _page = 0;

  int get _pageCount => (widget.showRecents ? 1 : 0) + 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int delta) {
    _controller.animateToPage(
      (_page + delta).clamp(0, _pageCount - 1),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      if (widget.showRecents) const _RecentsCard(),
      GrievanceCard(onSelect: widget.onGrievanceSelect),
    ];
    // Arrows track position: leftmost shows only forward, rightmost only back,
    // middles both. With one live page (no Recents) neither shows — nothing to
    // swipe to. PageScrollPhysics gives the snap-back on a big swipe.
    final showLeft = _page > 0;
    final showRight = _page < pages.length - 1;
    final gutter = Breakpoints.isDesktop(context)
        ? ContentWidth.gutterDesktop
        : ContentWidth.gutterMobile;

    return SizedBox(
      height: 300,
      child: Stack(
        children: [
          PageView(
            controller: _controller,
            physics: const PageScrollPhysics(),
            onPageChanged: (i) => setState(() => _page = i),
            children: [
              for (final p in pages)
                Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: gutter,
                    vertical: 10,
                  ),
                  child: Align(alignment: Alignment.centerLeft, child: p),
                ),
            ],
          ),
          if (showLeft)
            Align(
              alignment: Alignment.centerLeft,
              child: _arrow(Icons.chevron_left, () => _go(-1)),
            ),
          if (showRight)
            Align(
              alignment: Alignment.centerRight,
              child: _arrow(Icons.chevron_right, () => _go(1)),
            ),
        ],
      ),
    );
  }

  Widget _arrow(IconData icon, VoidCallback onTap) => IconButton(
    onPressed: onTap,
    icon: Icon(icon, color: YeKe.white, size: 30),
    style: IconButton.styleFrom(
      backgroundColor: Colors.black.withValues(alpha: 0.28),
      shape: const CircleBorder(),
    ),
  );
}

/// Recents placeholder — the same A4 paper card shape, kept behind its flag
/// until the recents feed is wired up.
class _RecentsCard extends StatelessWidget {
  const _RecentsCard();

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1 / 1.4142,
      child: Container(
        decoration: const BoxDecoration(color: YeKe.paper),
        child: const Center(
          child: Text(
            'Recents',
            style: TextStyle(
              color: YeKe.dusky,
              fontSize: 20,
              fontWeight: FontWeight.w800,
              fontFamily: 'Faculty',
            ),
          ),
        ),
      ),
    );
  }
}
