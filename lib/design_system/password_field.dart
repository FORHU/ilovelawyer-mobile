import 'package:flutter/material.dart';

import 'theme.dart';

/// One line of a password checklist.
class PasswordRule {
  const PasswordRule(this.label, this.test);
  final String label;
  final bool Function(String) test;

  /// The rule the API enforces on sign-up. Anything looser would pass here and fail there.
  static List<PasswordRule> standard({bool ko = false}) => [
    PasswordRule(ko ? '10자 이상' : '10+ characters', (v) => v.length >= 10),
    PasswordRule(
      ko ? '대문자와 소문자' : 'Upper and lower case',
      (v) => RegExp('[a-z]').hasMatch(v) && RegExp('[A-Z]').hasMatch(v),
    ),
    PasswordRule(ko ? '숫자' : 'A number', (v) => RegExp(r'\d').hasMatch(v)),
    PasswordRule(
      ko ? '특수문자' : 'A symbol',
      (v) => RegExp('[^a-zA-Z0-9]').hasMatch(v),
    ),
  ];
}

/// A password input with Show / Hide and, when [rules] is given, a live checklist.
class PasswordField extends StatefulWidget {
  const PasswordField({
    super.key,
    required this.controller,
    this.label = 'Password',
    this.hint,
    this.rules,
    this.validator,
    this.errorText,
    this.enabled = true,
    this.ko = false,
    this.autofillHints = const [AutofillHints.password],
    this.textInputAction,
    this.onSubmitted,
    this.onChanged,
    this.trailingLabel,
    this.hasError = false,
  });

  final TextEditingController controller;
  final String label;
  final String? hint;
  final List<PasswordRule>? rules;
  final String? Function(String?)? validator;
  final String? errorText;
  final bool enabled, ko, hasError;
  final Iterable<String> autofillHints;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted, onChanged;

  /// Shown on the label line, such as "Forgot password?".
  final Widget? trailingLabel;

  @override
  State<PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<PasswordField> {
  bool shown = false;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final value = widget.controller.text;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.trailingLabel != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  widget.label,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: b.text,
                  ),
                ),
                widget.trailingLabel!,
              ],
            ),
          ),
        TextFormField(
          key: const ValueKey('password-input'),
          controller: widget.controller,
          enabled: widget.enabled,
          obscureText: !shown,
          enableSuggestions: false,
          autocorrect: false,
          autofillHints: widget.autofillHints,
          textInputAction: widget.textInputAction,
          onFieldSubmitted: widget.onSubmitted,
          validator: widget.validator,
          onChanged: (v) {
            setState(() {});
            widget.onChanged?.call(v);
          },
          decoration: InputDecoration(
            labelText: widget.trailingLabel == null ? widget.label : null,
            hintText: widget.hint,
            errorText: widget.errorText,
            enabledBorder: widget.hasError
                ? OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide(color: b.danger),
                  )
                : null,
            suffixIcon: TextButton(
              key: const ValueKey('password-toggle'),
              onPressed: widget.enabled
                  ? () => setState(() => shown = !shown)
                  : null,
              style: TextButton.styleFrom(
                foregroundColor: b.accent,
                minimumSize: const Size(56, 44),
              ),
              child: Text(
                shown
                    ? (widget.ko ? '숨기기' : 'Hide')
                    : (widget.ko ? '보기' : 'Show'),
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ),
        if (widget.rules != null && widget.rules!.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 10, 4, 4),
            child: Wrap(
              spacing: 14,
              runSpacing: 6,
              children: [
                for (final rule in widget.rules!)
                  _Check(
                    rule.label,
                    met: rule.test(value),
                    empty: value.isEmpty,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _Check extends StatelessWidget {
  const _Check(this.label, {required this.met, required this.empty});
  final String label;
  final bool met, empty;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final colour = met ? b.successInk : b.muted;
    return Semantics(
      label: '$label, ${met ? 'met' : 'not met'}',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            met ? Icons.check_circle : Icons.radio_button_unchecked,
            size: 15,
            color: colour,
          ),
          const SizedBox(width: 5),
          Text(label, style: TextStyle(fontSize: 12.5, color: colour)),
        ],
      ),
    );
  }
}
