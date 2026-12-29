import 'dart:io' show File;

import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart' show ImagePicker, ImageSource;
import 'package:path_provider/path_provider.dart';

import '../../design_system/theme.dart';

/// Where the gold corners sit in the viewfinder, as fractions of it: the photo is cropped to
/// this frame.
const proofFrame = Rect.fromLTRB(.07, .1, .93, .86);

/// Crops a photo to [frame] after turning it upright (its EXIF orientation applied).
@visibleForTesting
Uint8List cropToFrame(Uint8List bytes, [Rect frame = proofFrame]) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return bytes;
  final upright = img.bakeOrientation(decoded);
  final x = (upright.width * frame.left).round();
  final y = (upright.height * frame.top).round();
  final w = (upright.width * frame.width).round();
  final h = (upright.height * frame.height).round();
  final cropped = img.copyCrop(upright, x: x, y: y, width: w, height: h);
  return Uint8List.fromList(img.encodeJpg(cropped, quality: 90));
}

Future<XFile?> openProofCamera(BuildContext context, {required bool korean}) =>
    Navigator.of(context).push<XFile>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => ProofCamera(korean: korean),
      ),
    );

/// The cropping camera: a viewfinder with gold corner marks, "Hold steady", Take photo, or a
/// photo already on the phone. The photo is turned upright and cropped to the corners before it
/// goes to the evidence space.
class ProofCamera extends StatefulWidget {
  const ProofCamera({super.key, required this.korean});
  final bool korean;
  @override
  State<ProofCamera> createState() => _ProofCameraState();
}

class _ProofCameraState extends State<ProofCamera> with WidgetsBindingObserver {
  CameraController? camera;
  bool unavailable = false, busy = false;
  String t(String en, String ko) => widget.korean ? ko : en;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    start();
  }

  Future<void> start() async {
    try {
      final cameras = await availableCameras();
      if (cameras.isEmpty) throw StateError('no camera');
      final back = cameras.firstWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final next = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
      );
      await next.initialize();
      if (!mounted) {
        await next.dispose();
        return;
      }
      setState(() => camera = next);
    } catch (_) {
      if (mounted) setState(() => unavailable = true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final current = camera;
    if (current == null) return;
    if (state == AppLifecycleState.inactive) {
      camera = null;
      current.dispose();
      if (mounted) setState(() {});
    } else if (state == AppLifecycleState.resumed) {
      start();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    camera?.dispose();
    super.dispose();
  }

  Future<void> take() async {
    final current = camera;
    if (current == null || busy) return;
    setState(() => busy = true);
    try {
      final shot = await current.takePicture();
      final cropped = await compute(cropToFrame, await shot.readAsBytes());
      final folder = await getTemporaryDirectory();
      final stamp = DateTime.now();
      final name =
          'Photo ${stamp.year}-${stamp.month.toString().padLeft(2, '0')}-${stamp.day.toString().padLeft(2, '0')} ${stamp.hour.toString().padLeft(2, '0')}${stamp.minute.toString().padLeft(2, '0')}${stamp.second.toString().padLeft(2, '0')}.jpg';
      final file = File('${folder.path}/$name');
      await file.writeAsBytes(cropped, flush: true);
      if (mounted) {
        Navigator.of(
          context,
        ).pop(XFile(file.path, name: name, mimeType: 'image/jpeg'));
      }
    } catch (_) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              t(
                'Couldn’t take the photo. Try again.',
                '사진을 찍지 못했어요. 다시 시도해 주세요.',
              ),
            ),
          ),
        );
      }
    }
  }

  Future<void> fromDevice() async {
    final image = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (image != null && mounted) Navigator.of(context).pop(image);
  }

  @override
  Widget build(BuildContext context) {
    final b = Brand.of(context);
    final current = camera;
    return Scaffold(
      key: const ValueKey('proof-camera'),
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(t('Take a photo', '사진 찍기')),
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Center(
                child: unavailable
                    ? Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          t(
                            'The camera isn’t available. You can still use a photo from this device.',
                            '카메라를 사용할 수 없어요. 휴대폰에 있는 사진은 쓸 수 있어요.',
                          ),
                          textAlign: TextAlign.center,
                          style: const TextStyle(color: Colors.white70),
                        ),
                      )
                    : current == null
                    ? const CircularProgressIndicator()
                    : AspectRatio(
                        aspectRatio: 1 / current.value.aspectRatio,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CameraPreview(current),
                            CustomPaint(painter: _Corners(b.highlight)),
                          ],
                        ),
                      ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 12, 24, 4),
              child: Text(
                t(
                  'Hold steady. We crop it to the gold corners for you.',
                  '흔들리지 않게 들어 주세요. 금색 모서리에 맞춰 잘라 드려요.',
                ),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  FilledButton.icon(
                    key: const ValueKey('camera-shutter'),
                    onPressed: current == null || busy ? null : take,
                    style: FilledButton.styleFrom(
                      backgroundColor: b.highlight,
                      foregroundColor: ink,
                      minimumSize: const Size.fromHeight(54),
                    ),
                    icon: busy
                        ? const SizedBox.square(
                            dimension: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.camera_alt),
                    label: Text(t('Take photo', '사진 찍기')),
                  ),
                  TextButton(
                    key: const ValueKey('camera-from-device'),
                    onPressed: busy ? null : fromDevice,
                    style: TextButton.styleFrom(foregroundColor: Colors.white),
                    child: Text(
                      t('Use a photo from this device', '휴대폰에 있는 사진 사용'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Corners extends CustomPainter {
  const _Corners(this.color);
  final Color color;
  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTRB(
      size.width * proofFrame.left,
      size.height * proofFrame.top,
      size.width * proofFrame.right,
      size.height * proofFrame.bottom,
    );
    final paint = Paint()
      ..color = color
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    const l = 28.0;
    for (final (corner, dx, dy) in [
      (r.topLeft, 1.0, 1.0),
      (r.topRight, -1.0, 1.0),
      (r.bottomLeft, 1.0, -1.0),
      (r.bottomRight, -1.0, -1.0),
    ]) {
      canvas.drawLine(corner, corner + Offset(l * dx, 0), paint);
      canvas.drawLine(corner, corner + Offset(0, l * dy), paint);
    }
  }

  @override
  bool shouldRepaint(_Corners old) => old.color != color;
}
