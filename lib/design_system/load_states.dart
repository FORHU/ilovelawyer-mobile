import 'package:flutter/material.dart';

import 'theme.dart';

/// Shared loading and error states (Talk & Snap design screens 48-57).

/// A calm spinner with a short line under it, read out by screen readers.
class LoadingNote extends StatelessWidget {
  const LoadingNote({super.key, required this.message});
  final String message;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Semantics(
          liveRegion: true,
          label: message,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.6,
                  color: b.accent,
                ),
              ),
              const SizedBox(height: 12),
              ExcludeSemantics(
                child: Text(
                  message,
                  key: const Key('loading-note'),
                  style: TextStyle(fontSize: 13.5, color: b.muted),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Something didn't load: what happened, what to check, and a way to try again.
class LoadError extends StatelessWidget {
  const LoadError({
    super.key,
    required this.title,
    required this.hint,
    required this.retryLabel,
    required this.onRetry,
  });
  final String title, hint, retryLabel;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Center(
      child: Padding(
        key: const Key('load-error'),
        padding: const EdgeInsets.fromLTRB(28, 32, 28, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: b.danger.withValues(alpha: 0.1),
              ),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Icon(
                  Icons.cloud_off_outlined,
                  size: 28,
                  color: b.danger,
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: b.text,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              hint,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13.5, color: b.muted),
            ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              key: const Key('load-retry'),
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: Text(retryLabel),
            ),
          ],
        ),
      ),
    );
  }
}
