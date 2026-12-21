import 'package:flutter/material.dart';

import 'theme.dart';

/// "Continue with Google". Presentation only: the caller passes the sign-in action, such as
/// `continueWithGoogle` from features/session/google_auth.dart.
class GoogleButton extends StatelessWidget {
  const GoogleButton({super.key, required this.onPressed, this.ko = false});

  final VoidCallback? onPressed;
  final bool ko;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return OutlinedButton(
      key: const ValueKey('google-sign-in'),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size.fromHeight(56),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        backgroundColor: b.panel,
        foregroundColor: b.text,
        side: BorderSide(color: b.line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          ExcludeSemantics(
            child: Text(
              'G',
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: b.text,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              ko ? 'Google로 계속하기' : 'Continue with Google',
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
