import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'package:kinetik_camera/features/photo_lab/photo_lab_screen.dart';
import '../../core/engine/camera_controller.dart';
import '../../core/engine/file_store.dart';
import '../../core/models/photo_entry.dart';

class PhotoReviewOverlay extends StatelessWidget {
  const PhotoReviewOverlay({
    super.key,
    required this.controller,
    required this.entry,
  });

  final KinetikCameraController controller;
  final PhotoEntry entry;

  Future<void> _sharePhoto(BuildContext context) async {
    try {
      final bytes = await FileStore.instance.readBytes(entry.renderedPath);
      final xfile = bytes != null
          ? XFile.fromData(
              bytes,
              mimeType: entry.isVideo ? 'video/mp4' : 'image/jpeg',
              name: '${entry.id}${entry.isVideo ? '.mp4' : '.jpg'}',
            )
          : XFile(entry.renderedPath);
      await SharePlus.instance.share(
        ShareParams(
          files: [xfile],
          text:
              '${entry.recipe.styleName} • ISO ${entry.iso} • ${entry.shutterDisplay}',
        ),
      );
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Share unavailable in this environment')),
        );
      }
    }
  }

  void _openPhotoLab(BuildContext context) {
    controller.dismissPhotoReview();
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => PhotoLabScreen(controller: controller, entry: entry),
      ),
    );
  }

  Future<void> _deleteEntry() async {
    controller.dismissPhotoReview();
    await controller.deletePhoto(entry);
  }

  @override
  Widget build(BuildContext context) {
    final colorway = controller.activeColorway;
    final accent = colorway.accentColor;
    final imageProvider = FileStore.instance.imageProviderForPath(entry.renderedPath);

    return ColoredBox(
      color: const Color(0x88050608),
      child: Center(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth.clamp(160.0, 360.0);
            final maxH = constraints.maxHeight;
            final thumbHeight = (maxH * 0.42).clamp(64.0, 210.0);

            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxW,
                maxHeight: maxH,
              ),
              child: Container(
                width: (maxW - 20).clamp(140.0, 340.0),
                margin: const EdgeInsets.all(10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xF2121418),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: accent.withValues(alpha: 0.65),
                    width: 1.2,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0xCC000000),
                      blurRadius: 20,
                      offset: Offset(0, 8),
                    ),
                  ],
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2.5,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(
                            color: accent.withValues(alpha: 0.55),
                          ),
                        ),
                        child: Text(
                          'CONTACT PRINT',
                          style: TextStyle(
                            color: accent,
                            fontSize: 9.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.9,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (entry.hasRaw)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 5,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1F242D),
                            borderRadius: BorderRadius.circular(5),
                          ),
                          child: const Text(
                            'DNG',
                            style: TextStyle(
                              color: Color(0xFF5AC8FA),
                              fontSize: 9,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      const Spacer(),
                      GestureDetector(
                        onTap: () => controller.toggleFavorite(entry),
                        child: Padding(
                          padding: const EdgeInsets.all(4),
                          child: Icon(
                            entry.isFavorite
                                ? Icons.star_rounded
                                : Icons.star_outline_rounded,
                            size: 18,
                            color: entry.isFavorite
                                ? const Color(0xFFFFD60A)
                                : const Color(0xFF9EA4B0),
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: controller.dismissPhotoReview,
                        child: const Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: Color(0xFF9EA4B0),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      height: thumbHeight,
                      color: const Color(0xFF090A0D),
                      child: imageProvider != null
                          ? Image(
                              image: imageProvider,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const _FallbackThumb(),
                            )
                          : const _FallbackThumb(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0A0B0E),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: const Color(0x1EFFFFFF)),
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        '${entry.recipe.styleName} • ISO ${entry.iso} • ${entry.shutterDisplay}',
                        maxLines: 1,
                        style: const TextStyle(
                          color: Color(0xFFE9ECF2),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.3,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 9),
                  Row(
                    children: [
                      Expanded(
                        child: _ReviewActionButton(
                          icon: Icons.check_rounded,
                          label: 'Keep',
                          color: const Color(0xFF34C759),
                          onTap: controller.dismissPhotoReview,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _ReviewActionButton(
                          icon: Icons.tune_rounded,
                          label: 'Photo Lab',
                          color: accent,
                          onTap: () => _openPhotoLab(context),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _ReviewActionButton(
                          icon: Icons.ios_share_rounded,
                          label: 'Share',
                          color: const Color(0xFF5AC8FA),
                          onTap: () => _sharePhoto(context),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _ReviewActionButton(
                          icon: Icons.delete_outline_rounded,
                          label: 'Trash',
                          color: const Color(0xFFFF453A),
                          onTap: _deleteEntry,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
          },
        ),
      ),
    );
  }
}

class _FallbackThumb extends StatelessWidget {
  const _FallbackThumb();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.camera_roll_outlined,
            color: Color(0xFF6B717D),
            size: 28,
          ),
          SizedBox(height: 4),
          Text(
            'DEVELOPED NEGATIVE',
            style: TextStyle(
              color: Color(0xFF6B717D),
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 1.0,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewActionButton extends StatelessWidget {
  const _ReviewActionButton({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1D23),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: color.withValues(alpha: 0.35)),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: color),
              const SizedBox(height: 2),
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                style: const TextStyle(
                  color: Color(0xFFF2F4F8),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
