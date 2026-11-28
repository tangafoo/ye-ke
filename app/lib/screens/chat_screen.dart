import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/material.dart';
import '../theme/filters.dart';
import '../theme/ye_ke.dart';

import '../screens/ask_screen.dart';
import '../widgets/ask_bar.dart';
import '../theme/breakpoints.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key});

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

bool _bm = false;

String get _placeholder =>
    _bm ? 'Adakah polis mengganggu anda ?' : 'Are the cops bothering you ?';

class _ChatScreenState extends State<ChatScreen>
    with SingleTickerProviderStateMixin {
  /// 3 s of sway, 8 s of rest, repeat. The sine runs to zero by t=1 so the
  /// resting stretch is genuinely still, not a paused mid-sway.
  static const _swayCycle = Duration(seconds: 11);
  static const _swayActive = 3.0;
  late final AnimationController _sway = AnimationController(
    vsync: this,
    duration: _swayCycle,
  )..repeat();

  @override
  void dispose() {
    _sway.dispose();
    super.dispose();
  }

  void _ask(String question) {
    Navigator.of(
      context,
    ).push(MaterialPageRoute(builder: (_) => AskScreen(question: question)));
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
                              AnimatedBuilder(
                                animation: _sway,
                                builder: (_, brain) {
                                  final t =
                                      (_sway.value *
                                              _swayCycle.inSeconds /
                                              _swayActive)
                                          .clamp(0.0, 1.0);
                                  // Left arc then right, tiny amplitude — the
                                  // x drift is only a couple of pixels.
                                  final wave = -math.sin(t * 2 * math.pi);
                                  return Transform.translate(
                                    offset: Offset(wave * 2, 0),
                                    child: Transform.rotate(
                                      angle: -0.06 + wave * 0.045,
                                      child: brain,
                                    ),
                                  );
                                },
                                child: Image.asset(
                                  'assets/images/yeke-brain.webp',
                                  width: 120,
                                ),
                              ),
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
