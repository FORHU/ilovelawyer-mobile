import 'package:flutter/material.dart';
import '../../design_system/theme.dart';
import 'intake_copy.dart';

class IntakeTag extends StatelessWidget {
  const IntakeTag(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Text(
    text,
    style: TextStyle(
      color: Theme.of(context).colorScheme.primary,
      fontWeight: FontWeight.w700,
      fontSize: 12,
    ),
  );
}

class IntakeHeading extends StatelessWidget {
  const IntakeHeading(this.text, {super.key});
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 11, bottom: 16),
    child: FolderCover(text),
  );
}

class IntakePrimary extends StatelessWidget {
  const IntakePrimary({
    super.key,
    required this.label,
    required this.onPressed,
  });
  final String label;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style: FilledButton.styleFrom(
      minimumSize: const Size.fromHeight(52),
      backgroundColor: Brand.of(context).inverse,
      foregroundColor: Brand.of(context).onInverse,
    ),
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 16),
    ),
  );
}

class IntakeLink extends StatelessWidget {
  const IntakeLink({super.key, required this.label, required this.onPressed});
  final String label;
  final VoidCallback onPressed;
  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    child: Text(
      label,
      textAlign: TextAlign.center,
      style: const TextStyle(
        decoration: TextDecoration.underline,
        fontWeight: FontWeight.w500,
      ),
    ),
  );
}

class ReviewLabel extends StatelessWidget {
  const ReviewLabel(
    this.title,
    this.edit,
    this.actionKey,
    this.onEdit, {
    super.key,
  });
  final String title, edit;
  final Key actionKey;
  final VoidCallback onEdit;
  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      IntakeLink(key: actionKey, label: edit, onPressed: onEdit),
    ],
  );
}

class IntakeSteps extends StatelessWidget {
  const IntakeSteps({super.key, required this.copy, required this.wide});
  final IntakeCopy copy;
  final bool wide;
  @override
  Widget build(BuildContext context) {
    final rows = [
      (Icons.chat_outlined, copy.tell, copy.tellNote),
      (Icons.photo_camera_outlined, copy.proof, copy.proofNote),
      (Icons.description_outlined, copy.review, copy.reviewNote),
    ];
    return Container(
      decoration: BoxDecoration(
        color: Brand.of(context).panel,
        border: Border.all(color: Brand.of(context).line),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: wide ? 20 : 16,
                vertical: wide ? 18 : 15,
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Brand.of(context).accent.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      row.$1,
                      size: 21,
                      color: Brand.of(context).accent,
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          row.$2,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          row.$3,
                          style: const TextStyle(fontSize: 14, height: 1.38),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
