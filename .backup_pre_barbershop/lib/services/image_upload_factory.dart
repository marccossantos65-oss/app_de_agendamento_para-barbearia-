import 'dart:typed_data';

import 'firebase_storage_upload_service.dart';
import 'image_upload_service.dart';
import 'imagekit_upload_service.dart';

/// Provedor / Fachada para upload de imagens que suporta ImageKit com fallback automático para Firebase Storage.
class SmartImageUploadService implements ImageUploadService {
  SmartImageUploadService({
    ImageUploadService? primaryService,
    ImageUploadService? fallbackService,
  })  : _primaryService = primaryService ?? ImageKitUploadService(),
        _fallbackService = fallbackService ?? FirebaseStorageUploadService();

  final ImageUploadService _primaryService;
  final ImageUploadService _fallbackService;

  @override
  Future<String> uploadImage({
    required Uint8List bytes,
    required String fileName,
    required String folder,
    String? mimeType,
    void Function(double progress)? onProgress,
  }) async {
    try {
      return await _primaryService.uploadImage(
        bytes: bytes,
        fileName: fileName,
        folder: folder,
        mimeType: mimeType,
        onProgress: onProgress,
      );
    } catch (_) {
      // Se o ImageKit falhar ou não estiver configurado, usa o Firebase Storage como fallback seguro
      return await _fallbackService.uploadImage(
        bytes: bytes,
        fileName: fileName,
        folder: folder,
        mimeType: mimeType,
        onProgress: onProgress,
      );
    }
  }
}

