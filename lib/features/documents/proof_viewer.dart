import 'dart:async';
import 'dart:convert';
import 'dart:io' show File;
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../design_system/theme.dart';
import '../../l10n/app_localizations.dart';
import '../cases/evidence_card.dart' show ProofQuestion;
import 'office_preview.dart';
import 'staged_proof.dart';

/// One line of a recording's transcript, at the time it was said.
class TranscriptLine {
  const TranscriptLine(this.at, this.text);
  final Duration at;
  final String text;
}

/// What the viewer shows: the file (as bytes, or as a file on the phone for playback), and
/// what's known about it.
class ProofViewerItem {
  const ProofViewerItem({
    required this.name,
    this.source,
    this.bytes,
    this.localPath,
    this.note,
    this.question,
    this.aiDescription,
    this.transcript = const [],
    this.openElsewhere,
  });
  final String name;
  final String? source;

  /// The whole file, for a photo, text, an email or an Office document.
  final Future<Uint8List> Function()? bytes;

  /// A copy on the phone, for video and audio playback.
  final Future<String> Function()? localPath;
  final String? note, aiDescription;
  final ProofQuestion? question;

  /// Timed lines (none until the API sends timings); tapping one seeks the recording there.
  final List<TranscriptLine> transcript;

  /// Opens the original in another app.
  final Future<void> Function()? openElsewhere;

  ProofKind get kind => proofKindOf(name, source: source);
}

/// Playback for video and audio, behind a seam so tests can drive it.
abstract class ProofPlayer {
  ValueListenable<Duration> get position;
  Duration get duration;
  bool get playing;
  double get aspectRatio;
  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> seekTo(Duration to);
  Widget view();
  Future<void> dispose();
}

@visibleForTesting
ProofPlayer Function(String path) createProofPlayer = _VideoPlayerProof.new;

class _VideoPlayerProof implements ProofPlayer {
  _VideoPlayerProof(String path)
    : controller = VideoPlayerController.file(File(path));
  final VideoPlayerController controller;
  final _position = ValueNotifier(Duration.zero);

  @override
  ValueListenable<Duration> get position => _position;
  @override
  Duration get duration => controller.value.duration;
  @override
  bool get playing => controller.value.isPlaying;
  @override
  double get aspectRatio =>
      controller.value.aspectRatio == 0 ? 16 / 9 : controller.value.aspectRatio;

  void _tick() => _position.value = controller.value.position;

  @override
  Future<void> initialize() async {
    await controller.initialize();
    controller.addListener(_tick);
  }

  @override
  Future<void> play() => controller.play();
  @override
  Future<void> pause() => controller.pause();
  @override
  Future<void> seekTo(Duration to) async {
    await controller.seekTo(to);
    _position.value = to;
  }

  @override
  Widget view() => VideoPlayer(controller);
  @override
  Future<void> dispose() async {
    controller.removeListener(_tick);
    await controller.dispose();
    _position.dispose();
  }
}

/// Word and Excel are read on a background isolate; tests read them in place.
@visibleForTesting
bool parseOfficeInBackground = !kIsWeb;

Future<Object> readOffice(OfficeKind kind, Uint8List bytes) {
  Object read(Uint8List b) =>
      kind == OfficeKind.word ? parseDocx(b) : parseXlsx(b);
  if (!parseOfficeInBackground) return Future.sync(() => read(bytes));
  return kind == OfficeKind.word
      ? compute(parseDocx, bytes)
      : compute(parseXlsx, bytes);
}

/// Whether the viewer can show this file itself; anything else opens in another app.
bool viewableHere(String name, {String? source}) {
  final extension = name.split('.').last.toLowerCase();
  return switch (proofKindOf(name, source: source)) {
    ProofKind.photo ||
    ProofKind.video ||
    ProofKind.audio ||
    ProofKind.email => true,
    ProofKind.document => extension == 'txt' || officeKindOf(name) != null,
  };
}

Future<void> showProofViewer(BuildContext context, ProofViewerItem item) =>
    Navigator.of(context).push<void>(
      // A page with a back arrow, as the original preview was, so back works the same everywhere.
      MaterialPageRoute(
        builder: (_) => ProofViewer(item: item),
      ),
    );

/// One full-screen viewer for every kind of proof: photo (zoom), video (scrubber), audio
/// (waveform and the transcript, where tapping a line seeks), email (sender, subject,
/// attachments), Word and Excel (their pages), then the client's note, the assistant's
/// question and the AI's description.
class ProofViewer extends StatefulWidget {
  const ProofViewer({super.key, required this.item});
  final ProofViewerItem item;
  @override
  State<ProofViewer> createState() => _ProofViewerState();
}

class _ProofViewerState extends State<ProofViewer> {
  ProofPlayer? player;
  Object? failure;
  late final Future<Uint8List>? bytes = _needsBytes
      ? widget.item.bytes?.call()
      : null;
  late final Future<Object>? office = () {
    final kind = officeKindOf(widget.item.name);
    final loaded = bytes;
    if (kind == null || loaded == null) return null;
    final read = loaded.then((b) => readOffice(kind, b));
    read.ignore();
    return read;
  }();

  bool get _needsBytes =>
      widget.item.kind != ProofKind.video &&
      widget.item.kind != ProofKind.audio;
  bool get korean => Localizations.localeOf(context).languageCode == 'ko';
  String t(String en, String ko) => korean ? ko : en;

  @override
  void initState() {
    super.initState();
    bytes?.ignore();
    if (!_needsBytes) _startPlayer();
  }

  Future<void> _startPlayer() async {
    try {
      final path = await widget.item.localPath!.call();
      final next = createProofPlayer(path);
      await next.initialize();
      if (!mounted) {
        await next.dispose();
        return;
      }
      setState(() => player = next);
    } catch (e) {
      if (mounted) setState(() => failure = e);
    }
  }

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  Future<void> openElsewhere() async {
    try {
      await widget.item.openElsewhere?.call();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(AppLocalizations.of(context)!.docOpenFail)),
        );
      }
    }
  }

  Widget fallback() {
    final strings = AppLocalizations.of(context)!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(strings.docOpenFail),
            if (widget.item.openElsewhere != null)
              TextButton(
                onPressed: openElsewhere,
                child: Text(strings.openOriginal),
              ),
          ],
        ),
      ),
    );
  }

  Widget loading() => const Center(child: CircularProgressIndicator());

  Widget media() {
    final item = widget.item;
    switch (item.kind) {
      case ProofKind.video:
      case ProofKind.audio:
        if (failure != null) return fallback();
        final p = player;
        if (p == null) return loading();
        return item.kind == ProofKind.video
            ? _VideoPane(player: p, korean: korean)
            : _AudioPane(
                player: p,
                name: item.name,
                transcript: item.transcript,
                korean: korean,
              );
      case ProofKind.photo:
      case ProofKind.email:
      case ProofKind.document:
        final loaded = bytes;
        if (loaded == null) return fallback();
        final read = office;
        if (read != null) {
          return FutureBuilder<Object>(
            future: read,
            builder: (context, snapshot) {
              if (snapshot.hasError) return fallback();
              return switch (snapshot.data) {
                WordDocument d => WordView(d),
                Workbook w => WorkbookView(w),
                _ => loading(),
              };
            },
          );
        }
        return FutureBuilder<Uint8List>(
          future: loaded,
          builder: (context, snapshot) {
            if (snapshot.hasError) return fallback();
            final data = snapshot.data;
            if (data == null) return loading();
            if (item.kind == ProofKind.photo) {
              return Center(
                child: InteractiveViewer(
                  maxScale: 6,
                  child: Image.memory(
                    data,
                    key: const ValueKey('viewer-photo'),
                    cacheWidth: 2400,
                    errorBuilder: (_, _, _) => fallback(),
                  ),
                ),
              );
            }
            final text = utf8.decode(data, allowMalformed: true);
            if (item.kind == ProofKind.email) {
              return _EmailPane(email: ParsedEmail.parse(text), korean: korean);
            }
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: SelectableText(text),
            );
          },
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final item = widget.item;
    final dark = item.kind == ProofKind.photo || item.kind == ProofKind.video;
    final details = <Widget>[
      if (item.note != null && item.note!.trim().isNotEmpty) ...[
        _Label(t('Your note', '내 메모')),
        Text(
          item.note!,
          key: const ValueKey('viewer-note'),
          style: TextStyle(fontSize: 15, height: 1.5, color: b.text),
        ),
      ],
      if (item.question case final q?) ...[
        _Label('✦ ${t('The assistant asks', '어시스턴트의 질문')}'),
        Text(q.text, style: TextStyle(fontSize: 14.5, color: b.text)),
        if (q.answer != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              q.answer!,
              style: TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                color: b.text,
              ),
            ),
          ),
      ],
      if (item.aiDescription != null &&
          item.aiDescription!.trim().isNotEmpty) ...[
        _Label('✦ ${t('AI description', 'AI 설명')}'),
        Text(
          item.aiDescription!,
          key: const ValueKey('viewer-ai'),
          style: TextStyle(fontSize: 14.5, height: 1.5, color: b.text),
        ),
        Text(
          t(
            'Written by AI from the file. It can be wrong.',
            'AI가 파일을 보고 쓴 설명이에요. 틀릴 수 있어요.',
          ),
          style: TextStyle(fontSize: 12, color: b.muted),
        ),
      ],
    ];
    final office = officeKindOf(item.name) != null;
    return Scaffold(
      key: const ValueKey('proof-viewer'),
      backgroundColor: dark ? const Color(0xff0e0e0d) : b.paper,
      appBar: AppBar(
        backgroundColor: dark ? const Color(0xff0e0e0d) : b.paper,
        foregroundColor: dark ? Colors.white : b.text,
        title: Text(item.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          if (item.openElsewhere != null)
            IconButton(
              key: ValueKey(
                office ? 'preview-open-original' : 'viewer-open-original',
              ),
              tooltip: AppLocalizations.of(context)!.openOriginal,
              icon: const Icon(Icons.open_in_new),
              onPressed: openElsewhere,
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: media()),
            if (details.isNotEmpty)
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * .38,
                ),
                child: Container(
                  key: const ValueKey('viewer-details'),
                  decoration: BoxDecoration(
                    color: b.canvas,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(24),
                    ),
                  ),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: details,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: b.accent,
        ),
      ),
    );
  }
}

String _clock(Duration d) {
  final m = d.inMinutes;
  final s = d.inSeconds % 60;
  return '$m:${s.toString().padLeft(2, '0')}';
}

class _PlayButton extends StatefulWidget {
  const _PlayButton({
    required this.player,
    required this.korean,
    this.light = false,
  });
  final ProofPlayer player;
  final bool korean, light;
  @override
  State<_PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<_PlayButton> {
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final player = widget.player;
    return ValueListenableBuilder<Duration>(
      valueListenable: player.position,
      builder: (context, _, _) => IconButton.filled(
        key: const ValueKey('viewer-play'),
        tooltip: player.playing
            ? (widget.korean ? '일시 정지' : 'Pause')
            : (widget.korean ? '재생' : 'Play'),
        style: IconButton.styleFrom(
          backgroundColor: b.highlight,
          foregroundColor: ink,
        ),
        icon: Icon(player.playing ? Icons.pause : Icons.play_arrow),
        onPressed: () async {
          player.playing ? await player.pause() : await player.play();
          if (mounted) setState(() {});
        },
      ),
    );
  }
}

/// The scrubber under a video or a waveform.
class _Scrubber extends StatelessWidget {
  const _Scrubber({required this.player, this.light = false});
  final ProofPlayer player;
  final bool light;
  @override
  Widget build(BuildContext context) {
    final color = light ? Colors.white : Brand.of(context).text;
    return ValueListenableBuilder<Duration>(
      valueListenable: player.position,
      builder: (context, at, _) {
        final total = player.duration.inMilliseconds;
        return Row(
          children: [
            Text(_clock(at), style: TextStyle(color: color, fontSize: 12.5)),
            Expanded(
              child: Slider(
                key: const ValueKey('viewer-scrubber'),
                value: total == 0
                    ? 0
                    : (at.inMilliseconds / total).clamp(0, 1).toDouble(),
                onChanged: total == 0
                    ? null
                    : (v) => player.seekTo(
                        Duration(milliseconds: (v * total).round()),
                      ),
              ),
            ),
            Text(
              _clock(player.duration),
              style: TextStyle(color: color, fontSize: 12.5),
            ),
          ],
        );
      },
    );
  }
}

class _VideoPane extends StatelessWidget {
  const _VideoPane({required this.player, required this.korean});
  final ProofPlayer player;
  final bool korean;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: Center(
          child: AspectRatio(
            aspectRatio: player.aspectRatio,
            child: player.view(),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
        child: Row(
          children: [
            _PlayButton(player: player, korean: korean, light: true),
            Expanded(child: _Scrubber(player: player, light: true)),
          ],
        ),
      ),
    ],
  );
}

/// A recording: its waveform (drawn from the name, since the file isn't decoded here) with the
/// played part in gold, play, the scrubber, and the transcript where tapping a line seeks.
class _AudioPane extends StatelessWidget {
  const _AudioPane({
    required this.player,
    required this.name,
    required this.transcript,
    required this.korean,
  });
  final ProofPlayer player;
  final String name;
  final List<TranscriptLine> transcript;
  final bool korean;

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        ValueListenableBuilder<Duration>(
          valueListenable: player.position,
          builder: (context, at, _) {
            final total = player.duration.inMilliseconds;
            return SizedBox(
              height: 80,
              child: CustomPaint(
                key: const ValueKey('viewer-waveform'),
                painter: _Waveform(
                  seed: name.hashCode,
                  played: total == 0 ? 0 : at.inMilliseconds / total,
                  ink: b.text.withValues(alpha: .25),
                  gold: b.highlight,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _PlayButton(player: player, korean: korean),
            Expanded(child: _Scrubber(player: player)),
          ],
        ),
        if (transcript.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            korean ? '녹취록' : 'Transcript',
            style: TextStyle(fontWeight: FontWeight.w700, color: b.text),
          ),
          ValueListenableBuilder<Duration>(
            valueListenable: player.position,
            builder: (context, at, _) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, line) in transcript.indexed)
                  InkWell(
                    key: ValueKey('transcript-$i'),
                    onTap: () => player.seekTo(line.at),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            width: 48,
                            child: Text(
                              _clock(line.at),
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: b.accent,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              line.text,
                              style: TextStyle(
                                fontSize: 15,
                                height: 1.45,
                                color:
                                    at >= line.at &&
                                        (i + 1 == transcript.length ||
                                            at < transcript[i + 1].at)
                                    ? b.text
                                    : b.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _Waveform extends CustomPainter {
  const _Waveform({
    required this.seed,
    required this.played,
    required this.ink,
    required this.gold,
  });
  final int seed;
  final double played;
  final Color ink, gold;

  @override
  void paint(Canvas canvas, Size size) {
    const bars = 48;
    final random = math.Random(seed);
    final step = size.width / bars;
    for (var i = 0; i < bars; i++) {
      final h = size.height * (.2 + .8 * random.nextDouble());
      final x = i * step + step / 2;
      canvas.drawLine(
        Offset(x, (size.height - h) / 2),
        Offset(x, (size.height + h) / 2),
        Paint()
          ..color = i / bars <= played ? gold : ink
          ..strokeWidth = step * .55
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(_Waveform old) => old.played != played || old.seed != seed;
}

/// An email file's head and body: who sent it, the subject and date, how many messages the
/// thread quotes, its attachments and its plain text.
class ParsedEmail {
  const ParsedEmail({
    this.from,
    this.subject,
    this.date,
    this.body = '',
    this.attachments = const [],
    this.thread = 1,
  });
  final String? from, subject, date;
  final String body;
  final List<String> attachments;
  final int thread;

  static ParsedEmail parse(String raw) {
    final text = raw.replaceAll('\r\n', '\n');
    final split = text.indexOf('\n\n');
    final head = split < 0 ? text : text.substring(0, split);
    final rest = split < 0 ? '' : text.substring(split + 2);
    final headers = <String, String>{};
    String? last;
    for (final line in head.split('\n')) {
      if ((line.startsWith(' ') || line.startsWith('\t')) && last != null) {
        headers[last] = '${headers[last]} ${line.trim()}';
        continue;
      }
      final colon = line.indexOf(':');
      if (colon <= 0) continue;
      last = line.substring(0, colon).trim().toLowerCase();
      headers[last] = line.substring(colon + 1).trim();
    }
    if (!headers.containsKey('from') && !headers.containsKey('subject')) {
      return ParsedEmail(body: raw);
    }
    final attachments = RegExp(
      r'filename="?([^"\n;]+)"?',
      caseSensitive: false,
    ).allMatches(rest).map((m) => m.group(1)!.trim()).toSet().toList();
    var body = rest;
    final boundary = RegExp(
      r'boundary="?([^";\n]+)"?',
      caseSensitive: false,
    ).firstMatch(headers['content-type'] ?? '')?.group(1);
    if (boundary != null) {
      final parts = rest.split('--$boundary');
      body =
          parts
              .where(
                (p) => p.toLowerCase().contains('content-type: text/plain'),
              )
              .map((p) {
                final i = p.indexOf('\n\n');
                return i < 0 ? p : p.substring(i + 2);
              })
              .firstOrNull ??
          '';
    }
    final quoted = RegExp(
      r'^On .+ wrote:$|^-+ ?Original Message ?-+$',
      multiLine: true,
    ).allMatches(body).length;
    return ParsedEmail(
      from: headers['from'],
      subject: headers['subject'],
      date: headers['date'],
      body: body.trim(),
      attachments: attachments,
      thread: 1 + quoted,
    );
  }
}

class _EmailPane extends StatelessWidget {
  const _EmailPane({required this.email, required this.korean});
  final ParsedEmail email;
  final bool korean;
  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    return ListView(
      key: const ValueKey('viewer-email'),
      padding: const EdgeInsets.all(16),
      children: [
        if (email.subject != null)
          Text(email.subject!, style: display(22).copyWith(color: b.text)),
        if (email.from != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              email.from!,
              style: TextStyle(fontWeight: FontWeight.w600, color: b.text),
            ),
          ),
        Wrap(
          spacing: 8,
          children: [
            if (email.date != null)
              Text(
                email.date!,
                style: TextStyle(fontSize: 12.5, color: b.muted),
              ),
            if (email.thread > 1)
              Text(
                korean ? '메일 ${email.thread}개' : '${email.thread} messages',
                style: TextStyle(fontSize: 12.5, color: b.muted),
              ),
          ],
        ),
        if (email.attachments.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final a in email.attachments)
                  Chip(
                    avatar: const Icon(Icons.attach_file, size: 16),
                    label: Text(a),
                  ),
              ],
            ),
          ),
        const Divider(height: 28),
        SelectableText(
          email.body,
          style: TextStyle(height: 1.5, color: b.text),
        ),
      ],
    );
  }
}
