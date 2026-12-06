import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import 'package:kinetik_camera/features/photo_lab/photo_lab_screen.dart';
import '../../core/engine/camera_controller.dart';
import '../../core/engine/file_store.dart';
import '../../core/models/photo_entry.dart';

/// Clean Apple-style floating darkroom preview card shown immediately after
/// capture when Quick Photo Review is enabled.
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
              '${entry.shutterDisplay} · ISO ${entry.iso} · ${entry.recipe.styleName}',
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
    final accent = controller.activeColorway.accentColor;
    final imageProvider =
        FileStore.instance.imageProviderForPath(entry.renderedPath);

    return ColoredBox(
      color: const Color(0xB8000000),
      child: Center(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final maxW = constraints.maxWidth.clamp(180.0, 390.0);
            final maxH = constraints.maxHeight;
            final previewHeight = (maxH * 0.48).clamp(96.0, 310.0);

            return ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: maxW,
                maxHeight: maxH,
              ),
              child: Container(
                width: (maxW - 24).clamp(160.0, 360.0),
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                decoration: BoxDecoration(
                  color: const Color(0xF5141518),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: const Color(0x1EFFFFFF),
                    width: 1.0,
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0xD9000000),
                      blurRadius: 28,
                      offset: Offset(0, 12),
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
                              horizontal: 9,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(0xFF1F2126),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              entry.isVideo ? 'Video Saved' : 'Just Captured',
                              style: const TextStyle(
                                color: Color(0xFFF5F5F7),
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                          if (entry.hasRaw) ...[
                            const SizedBox(width: 6),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0x1F5AC8FA),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: const Color(0x555AC8FA),
                                ),
                              ),
                              child: const Text(
                                'RAW',
                                style: TextStyle(
                                  color: Color(0xFF5AC8FA),
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                          const Spacer(),
                          IconButton(
                            onPressed: () => controller.toggleFavorite(entry),
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            tooltip: 'Favorite',
                            icon: Icon(
                              entry.isFavorite
                                  ? Icons.star_rounded
                                  : Icons.star_outline_rounded,
                              size: 20,
                              color: entry.isFavorite
                                  ? const Color(0xFFFFD60A)
                                  : const Color(0xFF9EA4B0),
                            ),
                          ),
                          IconButton(
                            onPressed: controller.dismissPhotoReview,
                            visualDensity: VisualDensity.compact,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(
                              minWidth: 32,
                              minHeight: 32,
                            ),
                            tooltip: 'Close',
                            icon: const Icon(
                              Icons.close_rounded,
                              size: 20,
                              color: Color(0xFF9EA4B0),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          height: previewHeight,
                          color: const Color(0xFF000000),
                          child: imageProvider != null
                              ? Image(
                                  image: imageProvider,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, _, _) =>
                                      const _FallbackPreview(),
                                )
                              : const _FallbackPreview(),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1C1D22),
                            borderRadius: BorderRadius.circular(999),
                            border: Border.all(
                              color: const Color(0x16FFFFFF),
                            ),
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${entry.shutterDisplay} · ISO ${entry.iso} · ${entry.recipe.styleName}',
                              maxLines: 1,
                              style: const TextStyle(
                                color: Color(0xFFE5E5EA),
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: _ReviewActionButton(
                              key: const Key('review_keep_button'),
                              icon: Icons.check_rounded,
                              label: 'Keep',
                              color: const Color(0xFF34C759),
                              onTap: controller.dismissPhotoReview,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ReviewActionButton(
                              key: const Key('review_photo_lab_button'),
                              icon: Icons.tune_rounded,
                              label: 'Photo Lab',
                              color: accent,
                              onTap: () => _openPhotoLab(context),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ReviewActionButton(
                              key: const Key('review_share_button'),
                              icon: Icons.ios_share_rounded,
                              label: 'Share',
                              color: const Color(0xFF5AC8FA),
                              onTap: () => _sharePhoto(context),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ReviewActionButton(
                              key: const Key('review_delete_button'),
                              icon: Icons.delete_outline_rounded,
                              label: 'Delete',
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

class _FallbackPreview extends StatelessWidget {
  const _FallbackPreview();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.photo_outlined,
            color: Color(0xFF6B717D),
            size: 30,
          ),
          SizedBox(height: 6),
          Text(
            'Preview Ready',
            style: TextStyle(
              color: Color(0xFF8E8E93),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewActionButton extends StatelessWidget {
  const _ReviewActionButton({
    super.key,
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
    return Material(
      color: const Color(0xFF1F2127),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: const Color(0x16FFFFFF),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: const TextStyle(
                    color: Color(0xFFF5F5F7),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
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
