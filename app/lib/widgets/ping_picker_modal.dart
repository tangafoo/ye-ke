import 'package:byakugan/theme/ye_ke.dart';
import 'package:byakugan/widgets/bottom_bar.dart';
import 'package:byakugan/widgets/ping_animation.dart';
import 'package:flutter/material.dart';

import '../models/ping_option.dart';
import '../services/yeke_overlay.dart';
import '../theme/breakpoints.dart';

void showPingPicker(
  BuildContext context, {
  Future<String?>? area,
  required ValueChanged<PingOption> onPick,
}) {
  final barHeight = kBottomBarHeight + MediaQuery.viewPaddingOf(context).bottom;

  YekeOverlay.show(
    SizedBox.expand(
      child: Align(
        alignment: Alignment.bottomCenter,
        child: Padding(
          padding: EdgeInsets.fromLTRB(12, 0, 12, barHeight + 12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: ContentWidth.chat),
            child: _PingPickerSheet(area: area, onPick: onPick),
          ),
        ),
      ),
    ),
  );
}

class _PingPickerSheet extends StatelessWidget {
  const _PingPickerSheet({this.area, required this.onPick});

  final Future<String?>? area;
  final ValueChanged<PingOption> onPick;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
      decoration: BoxDecoration(
        color: YeKe.bg1,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: YeKe.stroke),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(bottom: 14),
            decoration: BoxDecoration(
              color: YeKe.white.withValues(alpha: 0.28),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _PingTile(
                  option: kPingOptions[0],
                  onTap: () {
                    onPick(kPingOptions[0]);
                    YekeOverlay.dismiss();
                  },
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _PingTile(
                  option: kPingOptions[1],
                  onTap: () {
                    onPick(kPingOptions[1]);
                    YekeOverlay.dismiss();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerLeft,
            child: _AreaLabel(area: area),
          ),
        ],
      ),
    );
  }
}

class _PingTile extends StatelessWidget {
  const _PingTile({required this.option, required this.onTap});

  final PingOption option;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(16),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: YeKe.night,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: YeKe.stroke),
              ),
              child: PingAnimation(frames: option.frames, size: 96),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          option.label,
          style: const TextStyle(
            color: YeKe.white,
            fontFamily: 'Faculty',
            fontSize: 12,
            letterSpacing: 1,
          ),
        ),
      ],
    );
  }
}

class _AreaLabel extends StatefulWidget {
  const _AreaLabel({this.area});

  final Future<String?>? area;

  @override
  State<_AreaLabel> createState() => _AreaLabelState();
}

class _AreaLabelState extends State<_AreaLabel> {
  String? _label;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    (widget.area ?? Future<String?>.value(null)).then((a) {
      if (!mounted) return;
      setState(() {
        _label = a;
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 24,
      child: Align(
        alignment: Alignment.centerLeft,
        child: _loading
            ? const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1,
                  color: YeKe.white,
                ),
              )
            : Row(
                children: [
                  Icon(Icons.emergency),
                  const SizedBox(width: 12),
                  Text(
                    _label ?? 'Somewhere near you',
                    style: const TextStyle(
                      color: YeKe.white,
                      fontFamily: 'Chelsea',
                      fontSize: 14,
                      height: 1.2,
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
