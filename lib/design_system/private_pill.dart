import 'package:flutter/material.dart';

import 'theme.dart';

/// "Private until you share · Learn more", the small reassurance under sign-up choices.
class PrivatePill extends StatelessWidget {
  const PrivatePill({super.key, this.onLearnMore, this.ko = false});

  final VoidCallback? onLearnMore;
  final bool ko;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Center(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
        decoration: BoxDecoration(
          color: b.panel,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: b.line),
        ),
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Icon(Icons.lock_outline, size: 14, color: b.accent),
            ),
            Text(
              ko ? '공유하기 전까지 비공개 · ' : 'Private until you share · ',
              style: TextStyle(fontSize: 12.5, color: b.muted),
            ),
            TextButton(
              key: const ValueKey('private-learn-more'),
              onPressed: onLearnMore,
              style: TextButton.styleFrom(
                foregroundColor: b.accent,
                minimumSize: const Size(44, 36),
                padding: const EdgeInsets.symmetric(horizontal: 8),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                ko ? '자세히 보기' : 'Learn more',
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
