import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/ye_ke.dart';

class AskBar extends StatefulWidget {
  final String hint;
  final bool? useIcon;
  final ValueChanged<String> onSubmit;

  const AskBar({
    super.key,
    required this.hint,
    this.useIcon = false,
    required this.onSubmit,
  });

  @override
  State<AskBar> createState() => _AskBarState();
}

class _AskBarState extends State<AskBar> {
  final _controller = TextEditingController();

  void _submit() {
    final q = _controller.text.trim();
    if (q.isEmpty) return;

    HapticFeedback.lightImpact();
    widget.onSubmit(q);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  minLines: 1,
                  maxLines: 3,
                  controller: _controller,
                  textInputAction: TextInputAction.search,
                  onSubmitted: (_) => _submit(),
                  style: const TextStyle(color: YeKe.night, fontSize: 14),
                  cursorColor: YeKe.rotom,
                  decoration: InputDecoration(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 9,
                    ),
                    suffixIconConstraints: const BoxConstraints(
                      minWidth: 36,
                      minHeight: 36,
                    ),
                    suffixIcon: ValueListenableBuilder(
                      valueListenable: _controller,
                      builder: (context, value, _) => value.text.isEmpty
                          ? const SizedBox.shrink()
                          : IconButton(
                              icon: const Icon(
                                Icons.close,
                                size: 18,
                                color: YeKe.leather,
                              ),
                              onPressed: _controller.clear,
                              style: IconButton.styleFrom(
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                            ),
                    ),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(22),
                      borderSide: BorderSide.none,
                    ),
                    filled: true,
                    fillColor: YeKe.white,
                    hintText: widget.hint,
                    hintStyle: const TextStyle(
                      color: YeKe.leather,
                      fontSize: 14,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              GestureDetector(
                onTap: _submit,
                child: Container(
                  height: 50,
                  padding: EdgeInsets.symmetric(horizontal: 11),
                  decoration: BoxDecoration(
                    boxShadow: [
                      BoxShadow(
                        blurRadius: 6,
                        offset: Offset(0, 6),
                        blurStyle: BlurStyle.inner,
                      ),
                    ],
                    borderRadius: BorderRadius.circular(12),
                    color: YeKe.rotom,
                  ),
                  alignment: Alignment.center,
                  child: widget.useIcon!
                      ? Icon(Icons.message, color: YeKe.white)
                      : const Text(
                          "Check",
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'Chelsea',
                            letterSpacing: 1.2,
                            color: Colors.white,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }
}
