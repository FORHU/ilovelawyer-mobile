import 'package:ilovelawyer_mobile/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import '../../design_system/theme.dart';

class ReturnPreview extends StatelessWidget {
  const ReturnPreview({super.key});
  @override
  Widget build(BuildContext context) => PageFrame(
    children: [
      const BackLine(),
      const SizedBox(height: 20),
      Text(
        AppLocalizations.of(context)!.returning,
        style: eyebrowStyle(context),
      ),
      const SizedBox(height: 8),
      FolderCover(AppLocalizations.of(context)!.myCases),
      const SizedBox(height: 12),
      Text(
        AppLocalizations.of(context)!.fictional,
        style: bodyStyle.copyWith(color: Brand.of(context).muted),
      ),
      const SizedBox(height: 20),
      Card(
        color: Brand.of(context).panel,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.all(16),
          leading: Icon(Icons.folder_outlined, color: Brand.of(context).accent),
          title: Text(AppLocalizations.of(context)!.rental),
          subtitle: Text(AppLocalizations.of(context)!.oneDocument),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const SampleCase()),
          ),
        ),
      ),
    ],
  );
}

class BackLine extends StatelessWidget {
  const BackLine({super.key});
  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      onPressed: () => Navigator.maybePop(context),
      icon: const Icon(Icons.arrow_back, size: 18),
      label: Text(AppLocalizations.of(context)!.back),
    ),
  );
}

class SampleCase extends StatefulWidget {
  const SampleCase({super.key});
  @override
  State<SampleCase> createState() => _SampleCaseState();
}

class _SampleCaseState extends State<SampleCase> {
  bool documents = false;
  @override
  Widget build(BuildContext context) => PageFrame(
    children: [
      const BackLine(),
      const SizedBox(height: 16),
      Text(
        AppLocalizations.of(context)!.exampleCase,
        style: eyebrowStyle(context),
      ),
      const SizedBox(height: 8),
      FolderCover(AppLocalizations.of(context)!.rental),
      const SizedBox(height: 10),
      Text(
        AppLocalizations.of(context)!.fictional,
        style: bodyStyle.copyWith(color: Brand.of(context).muted),
      ),
      const SizedBox(height: 22),
      Wrap(
        spacing: 8,
        runSpacing: 6,
        children: [
          for (final item in [false, true])
            ChoiceChip(
              showCheckmark: false,
              selected: documents == item,
              selectedColor: Brand.of(context).accent.withValues(alpha: .2),
              label: Text(
                item
                    ? AppLocalizations.of(context)!.documents
                    : AppLocalizations.of(context)!.overview,
              ),
              onSelected: (_) => setState(() => documents = item),
            ),
        ],
      ),
      const SizedBox(height: 30),
      Semantics(
        header: true,
        child: Text(
          documents
              ? AppLocalizations.of(context)!.documents
              : AppLocalizations.of(context)!.timeline,
          style: display(28).copyWith(color: Brand.of(context).text),
        ),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Brand.of(context).panel,
          border: Border.all(color: Brand.of(context).line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!documents) ...[
              Text(
                AppLocalizations.of(context)!.sampleDate,
                style: eyebrowStyle(context),
              ),
              const SizedBox(height: 9),
              Text(
                AppLocalizations.of(context)!.sampleEvent,
                style: TextStyle(
                  color: Brand.of(context).text,
                  fontSize: 20,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Divider(height: 26),
            ],
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                Icons.description_outlined,
                color: Brand.of(context).accent,
              ),
              title: const Text(fileName),
              subtitle: Text(AppLocalizations.of(context)!.originalFile),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const OriginalReceipt()),
              ),
            ),
          ],
        ),
      ),
      TextButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute<void>(builder: (_) => const ReturnPreview()),
        ),
        child: Text(AppLocalizations.of(context)!.preview),
      ),
    ],
  );
}

class OriginalReceipt extends StatelessWidget {
  const OriginalReceipt({super.key});
  @override
  Widget build(BuildContext context) => PageFrame(
    children: [
      const BackLine(),
      const SizedBox(height: 16),
      Text(
        AppLocalizations.of(context)!.exampleOriginal,
        style: eyebrowStyle(context),
      ),
      const SizedBox(height: 8),
      Semantics(
        header: true,
        child: Text(
          fileName,
          style: display(30).copyWith(color: Brand.of(context).text),
        ),
      ),
      const SizedBox(height: 22),
      Image.asset(
        'assets/payment-receipt.jpg',
        fit: BoxFit.fitWidth,
        semanticLabel: AppLocalizations.of(context)!.receiptDescription,
      ),
      const SizedBox(height: 16),
      Text(
        AppLocalizations.of(context)!.linkedEvent,
        style: eyebrowStyle(context),
      ),
      const SizedBox(height: 6),
      Text(
        AppLocalizations.of(context)!.linkedSample,
        style: bodyStyle.copyWith(color: Brand.of(context).muted),
      ),
    ],
  );
}
