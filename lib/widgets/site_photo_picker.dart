import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../services/app_settings_service.dart';
import '../theme/fomra_theme_context.dart';

/// Site photos per lead.
const kMaxSitePhotos = 4;

/// Asks for one site photo: camera only when Feature Controls says so,
/// otherwise camera or gallery. Returns the picked file's bytes and name, or
/// null when cancelled. Shrink the bytes with shrinkPhoto() before upload.
Future<({Uint8List bytes, String name})?> pickSitePhoto(
    BuildContext context) async {
  final cameraOnly = AppSettingsService.instance.cameraOnlySitePhotos;
  ImageSource? source;
  if (kIsWeb) {
    // The browser shows its own Take Photo / Photo Library / Choose File
    // menu, so a sheet of ours would ask twice.
    source = cameraOnly ? ImageSource.camera : ImageSource.gallery;
  } else {
    source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: context.fomraSurface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(8)),
      ),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
              child: Text(
                cameraOnly ? 'Camera only (Feature Controls)' : 'Camera or gallery',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: ctx.fomraTextSecondary,
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            if (!cameraOnly)
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.pop(ctx, ImageSource.gallery),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
  if (source == null) return null;
  // In the browser the picker scales the photo down natively (canvas).
  final picked = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2400,
    imageQuality: 90,
  );
  if (picked == null) return null;
  return (bytes: await picked.readAsBytes(), name: picked.name);
}
