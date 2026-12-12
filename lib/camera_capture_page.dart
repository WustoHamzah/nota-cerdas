import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';

class CameraCapturePage extends StatefulWidget {
  const CameraCapturePage({super.key});

  @override
  State<CameraCapturePage> createState() => _CameraCapturePageState();
}

class _CameraCapturePageState extends State<CameraCapturePage>
    with SingleTickerProviderStateMixin {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  String? _error;
  bool _initializing = true;
  bool _capturing = false;
  int _cameraIndex = 0;

  late AnimationController _animationController;
  late Animation<double> _scanAnimation;

  // ── Palette ──────────────────────────────────────────────
  static const Color _bg         = Color(0xFF080D1A); // deep navy
  static const Color _surface    = Color(0xFF111827); // card surface
  static const Color _accent     = Color(0xFF22D3EE); // cyan-400
  static const Color _accentDim  = Color(0xFF0E7490); // cyan-700
  static const Color _muted      = Color(0xFF64748B); // slate-500
  static const Color _onSurface  = Color(0xFFE2E8F0); // slate-200

  @override
  void initState() {
    super.initState();
    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    )..repeat(reverse: true);

    _scanAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(parent: _animationController, curve: Curves.easeInOut),
    );

    _initializeCamera();
  }

  Future<void> _initializeCamera() async {
    if (mounted) {
      setState(() {
        _initializing = true;
        _error = null;
      });
    }
    try {
      _cameras = await availableCameras();
      if (_cameras.isEmpty) {
        throw CameraException(
          'camera_not_found',
          'Tidak ada kamera yang terdeteksi pada perangkat ini.',
        );
      }
      final preferred = _cameras.indexWhere(
        (c) => c.lensDirection == CameraLensDirection.back,
      );
      _cameraIndex = preferred >= 0 ? preferred : 0;
      await _openCamera(_cameraIndex);
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _cameraErrorMessage(e);
        _initializing = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Kamera tidak dapat dibuka: $e';
        _initializing = false;
      });
    }
  }

  Future<void> _openCamera(int index) async {
    final prev = _controller;
    _controller = null;
    await prev?.dispose();

    final controller = CameraController(
      _cameras[index],
      ResolutionPreset.high,
      enableAudio: false,
    );
    _controller = controller;
    await controller.initialize();
    if (!mounted) {
      await controller.dispose();
      return;
    }
    setState(() {
      _initializing = false;
      _error = null;
    });
  }

  String _cameraErrorMessage(CameraException e) {
    final desc = (e.description ?? '').toLowerCase();
    if (desc.contains('permission') || e.code.toLowerCase().contains('permission')) {
      return 'Izin kamera ditolak. Aktifkan akses kamera di Pengaturan perangkat, lalu coba lagi.';
    }
    if (e.code.toLowerCase().contains('cameraaccess') || desc.contains('in use')) {
      return 'Kamera sedang dipakai aplikasi lain. Tutup aplikasi tersebut lalu coba lagi.';
    }
    return 'Kamera gagal dibuka: ${e.description ?? e.code}';
  }

  Future<void> _switchCamera() async {
    if (_cameras.length < 2 || _capturing) return;
    final next = (_cameraIndex + 1) % _cameras.length;
    setState(() {
      _cameraIndex = next;
      _initializing = true;
    });
    try {
      await _openCamera(next);
    } on CameraException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = _cameraErrorMessage(e);
        _initializing = false;
      });
    }
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) return;

    setState(() => _capturing = true);
    _animationController.stop();

    try {
      final photo = await controller.takePicture();
      final bytes = await photo.readAsBytes();
      if (bytes.isEmpty) throw StateError('Foto yang dihasilkan kosong.');
      if (!mounted) return;
      Navigator.of(context).pop<Uint8List>(bytes);
    } catch (e) {
      if (!mounted) return;
      setState(() => _capturing = false);
      _animationController.repeat(reverse: true);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Gagal mengambil foto: $e'),
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          backgroundColor: const Color(0xFFEF4444),
        ),
      );
    }
  }

  @override
  void dispose() {
    _animationController.dispose();
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final isReady =
        !_initializing && controller != null && controller.value.isInitialized;
    final size = MediaQuery.sizeOf(context);

    // Frame area — receipt proportions
    final frameW = size.width * 0.80;
    final frameH = size.height * 0.52;
    final frameTop = (size.height - frameH) / 2;
    final frameLeft = (size.width - frameW) / 2;

    return Scaffold(
      backgroundColor: _bg,
      body: Stack(
        children: [
          // ── 1. Camera feed ──────────────────────────────
          if (isReady)
            Positioned.fill(child: CameraPreview(controller)),

          // ── 2. Dark vignette overlay ────────────────────
          if (isReady)
            Positioned.fill(
              child: ColorFiltered(
                colorFilter: ColorFilter.mode(
                  Colors.black.withValues(alpha: 0.65),
                  BlendMode.srcOut,
                ),
                child: Stack(
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        color: Colors.black,
                        backgroundBlendMode: BlendMode.dstOut,
                      ),
                    ),
                    Center(
                      child: Container(
                        width: frameW,
                        height: frameH,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

          // ── 3. Corner brackets ──────────────────────────
          if (isReady) ...[
            _bracket(top: frameTop - 1,       left: frameLeft - 1,              isTop: true,  isLeft: true),
            _bracket(top: frameTop - 1,       left: frameLeft + frameW - 29,    isTop: true,  isLeft: false),
            _bracket(top: frameTop + frameH - 29, left: frameLeft - 1,          isTop: false, isLeft: true),
            _bracket(top: frameTop + frameH - 29, left: frameLeft + frameW - 29, isTop: false, isLeft: false),
          ],

          // ── 4. Scan line ────────────────────────────────
          if (isReady)
            AnimatedBuilder(
              animation: _scanAnimation,
              builder: (context, _) {
                final lineY = frameTop + _scanAnimation.value * frameH;
                return Positioned(
                  top: lineY.clamp(frameTop, frameTop + frameH - 3),
                  left: frameLeft + 12,
                  right: size.width - frameLeft - frameW + 12,
                  child: Container(
                    height: 2,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          _accent.withValues(alpha: 0.0),
                          _accent,
                          _accent.withValues(alpha: 0.0),
                        ],
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: _accent.withValues(alpha: 0.5),
                          blurRadius: 8,
                          spreadRadius: 1,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),

          // ── 5. Loading / Error ──────────────────────────
          if (!isReady)
            Center(
              child: _error != null
                  ? _buildErrorState()
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 36,
                          height: 36,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: _accent,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Text(
                          'Memuat kamera…',
                          style: TextStyle(color: _muted, fontSize: 13),
                        ),
                      ],
                    ),
            ),

          // ── 6. Top bar ──────────────────────────────────
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: AppBar(
              backgroundColor: Colors.transparent,
              elevation: 0,
              foregroundColor: _onSurface,
              leading: IconButton(
                icon: Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.4),
                    shape: BoxShape.circle,
                    border: Border.all(color: _muted.withValues(alpha: 0.3)),
                  ),
                  child: const Icon(Icons.arrow_back_ios_new_rounded, size: 16),
                ),
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              title: Column(
                children: [
                  const Text(
                    'Pindai Nota',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 16,
                      letterSpacing: 0.3,
                    ),
                  ),
                  Text(
                    'Posisikan struk dalam bingkai',
                    style: TextStyle(
                      fontSize: 11,
                      color: _muted,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ],
              ),
              centerTitle: true,
              actions: [
                if (_cameras.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: GestureDetector(
                      onTap: _initializing || _capturing ? null : _switchCamera,
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.4),
                          shape: BoxShape.circle,
                          border: Border.all(color: _muted.withValues(alpha: 0.3)),
                        ),
                        child: Icon(
                          Icons.flip_camera_android_rounded,
                          size: 20,
                          color: (_initializing || _capturing) ? _muted : _onSurface,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),

          // ── 7. Bottom controls ──────────────────────────
          if (isReady)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: Container(
                padding: EdgeInsets.only(
                  top: 28,
                  bottom: MediaQuery.paddingOf(context).bottom + 36,
                  left: 24,
                  right: 24,
                ),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.transparent,
                      _bg.withValues(alpha: 0.85),
                      _bg,
                    ],
                    stops: const [0.0, 0.4, 1.0],
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Tip badge — left
                    _TipBadge(accent: _accent, accentDim: _accentDim),

                    // Shutter — center
                    GestureDetector(
                      onTap: _capturing ? null : _capture,
                      child: _ShutterButton(
                        capturing: _capturing,
                        accent: _accent,
                      ),
                    ),

                    // Spacer — right (balances layout)
                    const SizedBox(width: 72),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ── Corner bracket widget ─────────────────────────────────
  Widget _bracket({
    required double top,
    required double left,
    required bool isTop,
    required bool isLeft,
  }) {
    const len = 28.0;
    const thick = 2.5;
    return Positioned(
      top: top,
      left: left,
      child: SizedBox(
        width: len,
        height: len,
        child: CustomPaint(
          painter: _CornerPainter(
            color: _accent,
            isTop: isTop,
            isLeft: isLeft,
            len: len,
            thick: thick,
          ),
        ),
      ),
    );
  }

  // ── Error state ───────────────────────────────────────────
  Widget _buildErrorState() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 36),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(
              color: _surface,
              shape: BoxShape.circle,
              border: Border.all(color: _muted.withValues(alpha: 0.2)),
            ),
            child: const Icon(
              Icons.no_photography_outlined,
              color: _muted,
              size: 48,
            ),
          ),
          const SizedBox(height: 24),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: _onSurface,
              height: 1.6,
              fontSize: 14,
              fontWeight: FontWeight.w400,
            ),
          ),
          const SizedBox(height: 28),
          GestureDetector(
            onTap: _initializeCamera,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 14),
              decoration: BoxDecoration(
                color: _accent,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                'Coba Lagi',
                style: TextStyle(
                  color: _bg,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                  letterSpacing: 0.2,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Corner bracket painter ────────────────────────────────────
class _CornerPainter extends CustomPainter {
  final Color color;
  final bool isTop;
  final bool isLeft;
  final double len;
  final double thick;

  const _CornerPainter({
    required this.color,
    required this.isTop,
    required this.isLeft,
    required this.len,
    required this.thick,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = thick
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final x = isLeft ? 0.0 : len;
    final y = isTop ? 0.0 : len;
    final dx = isLeft ? len : -len;
    final dy = isTop ? len : -len;

    canvas.drawLine(Offset(x, y), Offset(x + dx, y), paint);
    canvas.drawLine(Offset(x, y), Offset(x, y + dy), paint);
  }

  @override
  bool shouldRepaint(_CornerPainter old) => false;
}

// ── Shutter button ────────────────────────────────────────────
class _ShutterButton extends StatelessWidget {
  final bool capturing;
  final Color accent;

  const _ShutterButton({required this.capturing, required this.accent});

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: 72,
      height: 72,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: capturing ? accent.withValues(alpha: 0.4) : accent,
          width: 2.5,
        ),
      ),
      child: Center(
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          width: capturing ? 56 : 52,
          height: capturing ? 56 : 52,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: capturing
                ? accent.withValues(alpha: 0.3)
                : accent,
          ),
          child: capturing
              ? Padding(
                  padding: const EdgeInsets.all(14),
                  child: CircularProgressIndicator(
                    strokeWidth: 2.5,
                    color: accent,
                  ),
                )
              : const Icon(
                  Icons.camera_alt_rounded,
                  color: Color(0xFF080D1A),
                  size: 26,
                ),
        ),
      ),
    );
  }
}

// ── Tip badge ─────────────────────────────────────────────────
class _TipBadge extends StatelessWidget {
  final Color accent;
  final Color accentDim;

  const _TipBadge({required this.accent, required this.accentDim});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 72,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: accentDim.withValues(alpha: 0.15),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.2)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.wb_sunny_outlined, size: 16, color: accent),
          const SizedBox(height: 4),
          Text(
            'Pastikan\nterang',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 9,
              height: 1.4,
              color: accent.withValues(alpha: 0.85),
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}