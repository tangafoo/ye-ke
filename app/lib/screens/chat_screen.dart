import 'dart:async';
import 'dart:ui';

import 'package:byakugan/services/geo.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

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
import '../widgets/live_pulse_dot.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.onOpenProfile});

  final VoidCallback onOpenProfile;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  GrievanceAgency? _rulingBody;
  bool _loadingBody = false;
  bool _inMalaysia = false;

  @override
  void initState() {
    super.initState();
    AccountLinkState.refresh();
    LocationState.permission.addListener(_onLocationChanged);
    LocationState.deviceLocationOn.addListener(_onLocationChanged);
    _loadRulingBody(fromInit: true);
  }

  @override
  void dispose() {
    LocationState.permission.removeListener(_onLocationChanged);
    LocationState.deviceLocationOn.removeListener(_onLocationChanged);
    super.dispose();
  }

  void _onLocationChanged() {
    final locOn = LocationState.granted && LocationState.deviceLocationOn.value;

    if (!locOn) {
      if ((_rulingBody != null || _inMalaysia) && mounted) {
        setState(() {
          _inMalaysia = false;
          _rulingBody = null;
        });
      }
      return;
    }
    if (_rulingBody == null) {
      _loadRulingBody();
    }
  }

  Future<void> _loadRulingBody({bool fromInit = false}) async {
    if (_loadingBody) return;
    if (fromInit) {
      _loadingBody = true;
    } else {
      setState(() => _loadingBody = true);
    }

    try {
      await LocationState.refresh();
      if (!LocationState.granted || !LocationState.deviceLocationOn.value) {
        if (mounted) {
          setState(() {
            _inMalaysia = false;
            _rulingBody = null;
          });
        }
        return;
      }

      final pos = await Geolocator.getCurrentPosition();
      final inMy = MyGeo.inMalaysia(pos.latitude, pos.longitude);

      if (!inMy) {
        if (mounted) {
          setState(() {
            _inMalaysia = false;
            _rulingBody = null;
          });
        }
        return;
      }

      final agency = await AgencyResolver.infer(pos.latitude, pos.longitude);
      if (mounted) {
        setState(() {
          _inMalaysia = true;
          _rulingBody = agency;
        });
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingBody = false);
    }
  }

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
        actionLabel: 'Profile',
        onAction: widget.onOpenProfile,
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

    // Gate 3: resolve the option's ordered agencies (PBT + umbrella bodies).
    // Only fall back to the manual picker if nothing resolved at all.
    await AgencyResolver.load();
    if (!mounted) return;
    var agencies = await AgencyResolver.resolveForSubject(
      subject,
      fix.latitude,
      fix.longitude,
    );
    if (agencies.isEmpty) {
      final picked = await _pickAgency();
      if (picked == null) return;
      agencies = [picked];
    }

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
          agencies: agencies,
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
                Padding(
                  padding: EdgeInsets.only(top: 16),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: _GrievanceCarousel(
                      showRecents: false,
                      onGrievanceSelect: _onSubjectSelected,
                    ),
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
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Expanded(
                                child: ValueListenableBuilder<String>(
                                  valueListenable: AccountLinkState.handle,
                                  builder: (_, handle, _) {
                                    final hasHandle = handle.isNotEmpty;

                                    if (!hasHandle) {
                                      return const SizedBox.shrink();
                                    }

                                    return Padding(
                                      padding: const EdgeInsets.only(
                                        right: 12,
                                        bottom: 4,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            "@$handle",
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: YeKe.white.withValues(
                                                alpha: 0.7,
                                              ),
                                              fontFamily: 'Chelsea',
                                              fontSize: 16,
                                              letterSpacing: 0.7,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                              ),
                              Column(
                                children: [
                                  Row(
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
                                ],
                              ),
                            ],
                          ),

                          if (_rulingBody != null || _loadingBody) ...[
                            const SizedBox(height: 4),
                            SizedBox(
                              height: 24,
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  if (_rulingBody != null) ...[
                                    const Padding(
                                      padding: EdgeInsets.only(right: 7),
                                      child: LivePulseDot(),
                                    ),
                                    Flexible(
                                      child: Text(
                                        _rulingBody!.label,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: YeKe.white,
                                          fontFamily: 'Chelsea',
                                          fontSize: 14,
                                          height: 1.2,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                  ],
                                  SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: Center(
                                      child: _loadingBody
                                          ? const SizedBox(
                                              width: 14,
                                              height: 14,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2,
                                                color: YeKe.white,
                                              ),
                                            )
                                          : IconButton(
                                              onPressed: _loadRulingBody,
                                              style: IconButton.styleFrom(
                                                padding: EdgeInsets.zero,
                                                minimumSize: const Size(24, 24),
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                              tooltip: 'Refresh location',
                                              icon: Icon(
                                                Icons.refresh,
                                                size: 16,
                                                color: YeKe.white.withValues(
                                                  alpha: 0.7,
                                                ),
                                              ),
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],

                          const SizedBox(height: 16),
                          AskBar(
                            hint: "Are the cops bothering you?",
                            onSubmit: _ask,
                          ),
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
  @override
  Widget build(BuildContext context) {
    final cards = <Widget>[
      if (widget.showRecents) const _RecentsCard(),
      GrievanceCard(
        title: 'GRIEVANCE',
        subjects: kGrievanceSubjects,
        onSelect: widget.onGrievanceSelect,
        backgroundAsset: 'assets/images/grievance-card.webp',
      ),
      GrievanceCard(
        title: 'APPRAISAL',
        subjects: kAppraisalSubjects,
        onSelect: widget.onGrievanceSelect,
        backgroundAsset: 'assets/images/appraisal-card.webp',
      ),
    ];

    // Arrows track position: leftmost shows only forward, rightmost only back,
    // middles both. With one live page (no Recents) neither shows — nothing to
    // swipe to. PageScrollPhysics gives the snap-back on a big swipe.
    final gutter = Breakpoints.isDesktop(context)
        ? ContentWidth.gutterDesktop
        : ContentWidth.gutterMobile;

    return SizedBox(
      width: double.infinity,
      height: 220,
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: gutter),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final card in cards)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 16),
                  child: card,
                ),
            ],
          ),
        ),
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
