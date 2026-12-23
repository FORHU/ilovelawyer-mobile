import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../../design_system/theme.dart';
import 'media_library.dart';

String _length(Duration d) =>
    '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Asked before the phone's own permission prompt: why the app wants the photos, and the way
/// round it. Refusing (here or at the phone's prompt) uses the system picker instead.
class MediaAccessPage extends StatelessWidget {
  const MediaAccessPage({
    super.key,
    required this.korean,
    required this.audio,
    required this.onAllow,
    required this.onSystemPicker,
  });
  final bool korean, audio;
  final VoidCallback onAllow, onSystemPicker;
  String t(String en, String ko) => korean ? ko : en;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Column(
      key: const ValueKey('media-access'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: b.accentSoft,
              shape: BoxShape.circle,
            ),
            child: Icon(
              audio ? Icons.graphic_eq : Icons.photo_library_outlined,
              color: b.accent,
              size: 30,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Text(
          audio
              ? t('Show your recordings here?', '여기에서 녹음 파일을 보여 드릴까요?')
              : t('Show your photos here?', '여기에서 사진을 보여 드릴까요?'),
          textAlign: TextAlign.center,
          style: display(20).copyWith(color: b.text),
        ),
        const SizedBox(height: 8),
        Text(
          audio
              ? t(
                  'So you can tick the recordings to add without leaving the app. Nothing is uploaded until you choose it.',
                  '앱을 나가지 않고 추가할 녹음을 고를 수 있어요. 고른 파일만 올라가요.',
                )
              : t(
                  'So you can pick several photos and videos at once, newest first. Nothing is uploaded until you choose it, and you can allow only some photos.',
                  '최신 사진과 동영상을 한 번에 여러 개 고를 수 있어요. 고른 것만 올라가고, 일부 사진만 허용할 수도 있어요.',
                ),
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.5, height: 1.5, color: b.muted),
        ),
        const SizedBox(height: 18),
        FilledButton(
          key: const ValueKey('media-allow'),
          onPressed: onAllow,
          child: Text(t('Allow access', '접근 허용')),
        ),
        const SizedBox(height: 6),
        TextButton(
          key: const ValueKey('media-system-picker'),
          onPressed: onSystemPicker,
          child: Text(
            audio
                ? t('Choose from files instead', '대신 파일에서 고르기')
                : t('Use the phone’s picker instead', '대신 휴대폰 선택기 사용'),
          ),
        ),
      ],
    );
  }
}

/// The in-app gallery: Camera first, then the newest photos and videos, picked in order with a
/// numbered gold frame. Items already in the evidence space are faded.
class GalleryGrid extends StatefulWidget {
  const GalleryGrid({
    super.key,
    required this.selection,
    required this.onCamera,
    required this.korean,
    this.added = const {},
  });
  final ValueNotifier<List<MediaItem>> selection;
  final VoidCallback onCamera;
  final bool korean;

  /// Names already staged.
  final Set<String> added;
  @override
  State<GalleryGrid> createState() => _GalleryGridState();
}

class _GalleryGridState extends State<GalleryGrid> {
  late final Future<List<MediaItem>> items = mediaLibrary.recent();
  String t(String en, String ko) => widget.korean ? ko : en;

  void toggle(MediaItem item) {
    final picked = [...widget.selection.value];
    picked.any((p) => p.id == item.id)
        ? picked.removeWhere((p) => p.id == item.id)
        : picked.add(item);
    widget.selection.value = picked;
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return FutureBuilder<List<MediaItem>>(
      future: items,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <MediaItem>[];
        return ValueListenableBuilder<List<MediaItem>>(
          valueListenable: widget.selection,
          builder: (context, picked, _) => GridView.count(
            key: const ValueKey('gallery-grid'),
            crossAxisCount: 3,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              Material(
                color: b.inverse,
                borderRadius: BorderRadius.circular(10),
                child: InkWell(
                  key: const ValueKey('gallery-camera'),
                  borderRadius: BorderRadius.circular(10),
                  onTap: widget.onCamera,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(Icons.photo_camera_outlined, color: b.onInverse),
                      const SizedBox(height: 4),
                      Text(
                        t('Camera', '카메라'),
                        style: TextStyle(color: b.onInverse, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ),
              for (final item in rows)
                _Tile(
                  key: ValueKey('gallery-item-${item.id}'),
                  item: item,
                  order: picked.indexWhere((p) => p.id == item.id) + 1,
                  added: widget.added.contains(item.name),
                  onTap: () => toggle(item),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _Tile extends StatefulWidget {
  const _Tile({
    super.key,
    required this.item,
    required this.order,
    required this.added,
    required this.onTap,
  });
  final MediaItem item;
  final int order;
  final bool added;
  final VoidCallback onTap;
  @override
  State<_Tile> createState() => _TileState();
}

class _TileState extends State<_Tile> {
  late final Future<Uint8List?>? thumb = widget.item.thumbnail?.call();
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final picked = widget.order > 0;
    return Semantics(
      selected: picked,
      button: true,
      label: widget.item.name,
      child: GestureDetector(
        onTap: widget.onTap,
        child: Opacity(
          opacity: widget.added && !picked ? .4 : 1,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: FutureBuilder<Uint8List?>(
                  future: thumb,
                  builder: (context, snapshot) => snapshot.data == null
                      ? ColoredBox(color: b.sunk)
                      : Image.memory(snapshot.data!, fit: BoxFit.cover),
                ),
              ),
              if (picked)
                DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: b.highlight, width: 3),
                  ),
                ),
              Positioned(
                top: 6,
                right: 6,
                child: Container(
                  width: 24,
                  height: 24,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: picked ? b.highlight : Colors.black26,
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  child: picked
                      ? Text(
                          '${widget.order}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        )
                      : null,
                ),
              ),
              if (widget.item.video)
                Positioned(
                  left: 6,
                  bottom: 6,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black54,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      _length(widget.item.duration),
                      style: const TextStyle(color: Colors.white, fontSize: 11),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The footer under a picker: what's picked, and the add button counting it.
class PickFooter extends StatelessWidget {
  const PickFooter({
    super.key,
    required this.selection,
    required this.label,
    required this.onAdd,
    required this.buttonKey,
  });
  final ValueNotifier<List<MediaItem>> selection;
  final String Function(List<MediaItem>) label;
  final void Function(List<MediaItem>) onAdd;
  final Key buttonKey;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ValueListenableBuilder<List<MediaItem>>(
      valueListenable: selection,
      builder: (context, picked, _) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (picked.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                picked.map((p) => p.name).join(', '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, color: b.muted),
              ),
            ),
          FilledButton(
            key: buttonKey,
            onPressed: picked.isEmpty ? null : () => onAdd(picked),
            child: Text(label(picked)),
          ),
        ],
      ),
    );
  }
}

/// The phone's recordings as a tick list: name, date and length.
class AudioList extends StatefulWidget {
  const AudioList({super.key, required this.selection, required this.korean});
  final ValueNotifier<List<MediaItem>> selection;
  final bool korean;
  @override
  State<AudioList> createState() => _AudioListState();
}

class _AudioListState extends State<AudioList> {
  late final Future<List<MediaItem>> items = mediaLibrary.recent(
    audio: true,
    count: 30,
  );
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return FutureBuilder<List<MediaItem>>(
      future: items,
      builder: (context, snapshot) {
        final rows = snapshot.data ?? const <MediaItem>[];
        if (snapshot.connectionState == ConnectionState.done && rows.isEmpty) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              widget.korean
                  ? '휴대폰에서 녹음 파일을 찾지 못했어요.'
                  : 'No recordings found on this phone.',
              style: TextStyle(color: b.muted),
            ),
          );
        }
        return ValueListenableBuilder<List<MediaItem>>(
          valueListenable: widget.selection,
          builder: (context, picked, _) => Column(
            children: [
              for (final item in rows)
                CheckboxListTile(
                  key: ValueKey('audio-item-${item.id}'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: picked.any((p) => p.id == item.id),
                  onChanged: (on) {
                    final next = [...picked]
                      ..removeWhere((p) => p.id == item.id);
                    if (on == true) next.add(item);
                    widget.selection.value = next;
                  },
                  title: Text(
                    item.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    [
                      if (item.date != null)
                        '${item.date!.year}-${item.date!.month.toString().padLeft(2, '0')}-${item.date!.day.toString().padLeft(2, '0')}',
                      _length(item.duration),
                    ].join(' · '),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
