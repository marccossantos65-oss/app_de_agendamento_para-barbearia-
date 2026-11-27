import 'dart:typed_data';

import 'package:firebase_storage/firebase_storage.dart';

import 'image_upload_service.dart';

/// Implementação de [ImageUploadService] utilizando Firebase Storage.
class FirebaseStorageUploadService implements ImageUploadService {
  FirebaseStorageUploadService({FirebaseStorage? storage})
      : _storage = storage ?? FirebaseStorage.instance;

  final FirebaseStorage _storage;

  static const int maxFileSize = 10 * 1024 * 1024; // 10 MB
  static const Set<String> allowedExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'heic',
    'heif',
  };

  @override
  Future<String> uploadImage({
    required Uint8List bytes,
    required String fileName,
    required String folder,
    String? mimeType,
    void Function(double progress)? onProgress,
  }) async {
    if (bytes.lengthInBytes > maxFileSize) {
      throw ArgumentError(
        'A imagem excede o tamanho máximo de 10 MB permitido.',
      );
    }

    final extension = _extractExtension(fileName);
    if (!allowedExtensions.contains(extension)) {
      throw ArgumentError(
        'Formato de imagem não suportado ($extension). Use JPG, PNG, WebP ou GIF.',
      );
    }

    final sanitizedContentType = mimeType ??
        (extension == 'jpg' || extension == 'jpeg'
            ? 'image/jpeg'
            : 'image/$extension');

    final destinationName =
        '${DateTime.now().microsecondsSinceEpoch}.$extension';
    final storageRef = _storage.ref().child('$folder/$destinationName');

    final task = storageRef.putData(
      bytes,
      SettableMetadata(contentType: sanitizedContentType),
    );

    if (onProgress != null) {
      task.snapshotEvents.listen((snapshot) {
        final total = snapshot.totalBytes;
        if (total > 0) {
          onProgress(snapshot.bytesTransferred / total);
        }
      });
    }

    await task;
    return await storageRef.getDownloadURL();
  }

  String _extractExtension(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return 'jpg';
    final ext = name.substring(dot + 1).toLowerCase();
    return RegExp(r'^[a-z0-9]{1,5}$').hasMatch(ext) ? ext : 'jpg';
  }
}

