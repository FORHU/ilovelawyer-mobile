import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'theme.dart';

/// Six digit boxes backed by one hidden text field, so pasting or autofilling a code fills
/// every box at once.
class CodeBoxes extends StatefulWidget {
  const CodeBoxes({
    super.key,
    required this.controller,
    this.length = 6,
    this.enabled = true,
    this.hasError = false,
    this.autofocus = false,
    this.onCompleted,
    this.onChanged,
  });

  final TextEditingController controller;
  final int length;
  final bool enabled, hasError, autofocus;
  final ValueChanged<String>? onCompleted, onChanged;

  @override
  State<CodeBoxes> createState() => _CodeBoxesState();
}

class _CodeBoxesState extends State<CodeBoxes>
    with SingleTickerProviderStateMixin {
  final focus = FocusNode();

  /// A short side-to-side shake when the code turns out wrong.
  late final shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  @override
  void didUpdateWidget(CodeBoxes old) {
    super.didUpdateWidget(old);
    if (widget.hasError &&
        !old.hasError &&
        !(MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      shake.forward(from: 0);
    }
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
    focus.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    focus.dispose();
    shake.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final text = widget.controller.text;
    return Semantics(
      textField: true,
      label: 'Verification code',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? focus.requestFocus : null,
        child: Stack(
          children: [
            // The real input: transparent, but it owns focus, paste and autofill.
            Positioned.fill(
              child: Opacity(
                opacity: 0,
                child: TextField(
                  key: const ValueKey('code-input'),
                  controller: widget.controller,
                  focusNode: focus,
                  enabled: widget.enabled,
                  autofocus: widget.autofocus,
                  keyboardType: TextInputType.number,
                  autofillHints: const [AutofillHints.oneTimeCode],
                  maxLength: widget.length,
                  showCursor: false,
                  enableInteractiveSelection: false,
                  inputFormatters: [
                    // A pasted "123 456" or "123-456" keeps only its digits.
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(widget.length),
                  ],
                  decoration: const InputDecoration(counterText: ''),
                  onChanged: (v) {
                    widget.onChanged?.call(v);
                    if (v.length == widget.length) widget.onCompleted?.call(v);
                  },
                ),
              ),
            ),
            IgnorePointer(
              child: ExcludeSemantics(
                child: AnimatedBuilder(
                  animation: shake,
                  builder: (context, row) => Transform.translate(
                    // Three swings that die away.
                    offset: Offset(
                      math.sin(shake.value * math.pi * 6) *
                          10 *
                          (1 - shake.value),
                      0,
                    ),
                    child: row,
                  ),
                  child: Row(
                    children: [
                      for (var i = 0; i < widget.length; i++) ...[
                        if (i > 0) const SizedBox(width: 8),
                        Expanded(
                          child: _box(
                            b,
                            i < text.length ? text[i] : '',
                            current:
                                focus.hasFocus &&
                                (i == text.length ||
                                    (i == widget.length - 1 &&
                                        text.length == widget.length)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _box(Brand b, String digit, {required bool current}) => Container(
    key: const ValueKey('code-box'),
    height: 56,
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: b.panel,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(
        color: widget.hasError
            ? b.danger
            : current
            ? b.accent
            : b.line,
        width: current || widget.hasError ? 1.6 : 1,
      ),
    ),
    child: Text(digit, style: display(26).copyWith(color: b.text)),
  );
}
