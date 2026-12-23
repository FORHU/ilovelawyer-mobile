import 'package:flutter/material.dart';

import 'theme.dart';

/// One screen of a [BrandSheet]: its title, its scrolling body and an optional
/// footer (picked chips and one primary button, as the design draws it).
@immutable
class SheetPage {
  const SheetPage({required this.title, required this.body, this.footer});
  final String title;
  final WidgetBuilder body;
  final WidgetBuilder? footer;
}

/// Opens the Talk & Snap bottom sheet: a grip, a title row with a round ×, a
/// scrolling body and a footer slot. Pages pushed with [BrandSheet.push] swap
/// in place and show a back chevron that returns to the page before.
Future<T?> showBrandSheet<T>(
  BuildContext context, {
  required SheetPage page,
  bool isDismissible = true,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  isDismissible: isDismissible,
  showDragHandle: false,
  sheetAnimationStyle: const AnimationStyle(
    duration: Duration(milliseconds: 220),
    reverseDuration: Duration(milliseconds: 180),
  ),
  builder: (_) => BrandSheet(page: page),
);

/// The sheet's frame. Usually opened through [showBrandSheet]; it can also be
/// placed directly, e.g. inside a test or a wide-screen side panel.
class BrandSheet extends StatefulWidget {
  const BrandSheet({super.key, required this.page, this.onClose});
  final SheetPage page;

  /// Called by the ×. Defaults to closing the route the sheet is in.
  final VoidCallback? onClose;

  /// The nearest sheet, to push or pop a page from inside its body.
  static BrandSheetState of(BuildContext context) =>
      context.findAncestorStateOfType<BrandSheetState>()!;

  @override
  State<BrandSheet> createState() => BrandSheetState();
}

class BrandSheetState extends State<BrandSheet> {
  late final List<SheetPage> _pages = [widget.page];

  /// Whether the back chevron shows.
  bool get canGoBack => _pages.length > 1;

  /// Shows [page] in place of the current one.
  void push(SheetPage page) => setState(() => _pages.add(page));

  /// Returns to the page before. Does nothing on the first page.
  void back() {
    if (canGoBack) setState(_pages.removeLast);
  }

  void _close() {
    if (widget.onClose != null) return widget.onClose!();
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final page = _pages.last;
    final words = MaterialLocalizations.of(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return PopScope(
      // The system back steps back through pages before it closes the sheet.
      canPop: !canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) back();
      },
      child: Padding(
        padding: EdgeInsets.only(bottom: inset),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                key: const Key('brand-sheet-grip'),
                margin: const EdgeInsets.only(top: 8, bottom: 4),
                width: 38,
                height: 5,
                decoration: BoxDecoration(
                  color: Theme.of(context).bottomSheetTheme.dragHandleColor,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                child: Row(
                  children: [
                    if (canGoBack)
                      _RoundButton(
                        key: const Key('brand-sheet-back'),
                        icon: Icons.chevron_left,
                        tooltip: words.backButtonTooltip,
                        onPressed: back,
                        filled: false,
                      )
                    else
                      const SizedBox(width: 8),
                    Expanded(
                      child: Semantics(
                        header: true,
                        child: Text(
                          page.title,
                          key: const Key('brand-sheet-title'),
                          style: display(20).copyWith(color: b.text),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                    _RoundButton(
                      key: const Key('brand-sheet-close'),
                      icon: Icons.close,
                      tooltip: words.closeButtonTooltip,
                      onPressed: _close,
                    ),
                  ],
                ),
              ),
            ),
            Flexible(
              child: AnimatedSwitcher(
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: KeyedSubtree(
                  key: ValueKey(_pages.length),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 16),
                    child: Builder(builder: page.body),
                  ),
                ),
              ),
            ),
            if (page.footer != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: b.line)),
                ),
                child: SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                    child: Builder(builder: page.footer!),
                  ),
                ),
              )
            else
              SizedBox(height: MediaQuery.paddingOf(context).bottom),
          ],
        ),
      ),
    );
  }
}

/// The sheet's round 40px header button (×, back).
class _RoundButton extends StatelessWidget {
  const _RoundButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.filled = true,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: filled ? 20 : 26),
      style: IconButton.styleFrom(
        backgroundColor: filled ? b.sunk : Colors.transparent,
        foregroundColor: b.text,
        fixedSize: const Size.square(40),
        minimumSize: const Size.square(40),
        // 40px drawn, 48px to touch.
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: const CircleBorder(),
      ),
    );
  }
}
