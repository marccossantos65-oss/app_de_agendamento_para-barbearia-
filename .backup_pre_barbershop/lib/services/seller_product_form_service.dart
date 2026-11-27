import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';

import '../core/imagekit_config.dart';
import 'firebase_storage_upload_service.dart';
import 'image_upload_factory.dart';
import 'image_upload_service.dart';
import 'imagekit_upload_service.dart';

class ProductImageUpload {
  const ProductImageUpload({
    required this.fileName,
    required this.bytes,
    this.mimeType,
  });

  final String fileName;
  final Uint8List bytes;
  final String? mimeType;
}

/// Firebase data access used by the seller product form.
class SellerProductFormService {
  SellerProductFormService({
    FirebaseFirestore? firestore,
    FirebaseStorage? storage,
    ImageUploadService? uploadService,
  })  : _firestore = firestore ?? FirebaseFirestore.instance,
        _uploadService = uploadService ??
            (storage != null
                ? FirebaseStorageUploadService(storage: storage)
                : SmartImageUploadService(
                    primaryService: ImageKitUploadService(
                      customAuthEndpoint: ImageKitConfig.customAuthEndpoint,
                    ),
                    fallbackService: FirebaseStorageUploadService(
                      storage: storage,
                    ),
                  ));

  final FirebaseFirestore _firestore;
  final ImageUploadService _uploadService;

  Future<Map<String, dynamic>?> loadProduct({
    required String ownerUid,
    required String productId,
  }) async {
    final snapshot = await _firestore
        .collection('users')
        .doc(ownerUid)
        .collection('products')
        .doc(productId)
        .get();
    return snapshot.data();
  }

  Future<void> saveProduct({
    required String ownerUid,
    required String? productId,
    required Map<String, dynamic> fields,
    required List<String> savedImageUrls,
    required List<ProductImageUpload> newImages,
    void Function(double progress)? onUploadProgress,
  }) async {
    if (savedImageUrls.length + newImages.length > 5) {
      throw StateError('Um produto pode ter no máximo cinco imagens.');
    }

    final productReference = _firestore
        .collection('users')
        .doc(ownerUid)
        .collection('products')
        .doc(productId);
    final imageUrls = List<String>.from(savedImageUrls);
    for (var index = 0; index < newImages.length; index++) {
      final image = newImages[index];
      final url = await _uploadService.uploadImage(
        bytes: image.bytes,
        fileName: image.fileName,
        mimeType: image.mimeType,
        folder: 'users/$ownerUid/products/${productReference.id}/images',
        onProgress: (progress) {
          onUploadProgress?.call(
            (index + progress) / newImages.length,
          );
        },
      );
      imageUrls.add(url);
    }

    final productData = <String, dynamic>{
      ...fields,
      'imageUrls': imageUrls,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (productId == null) {
      productData['createdAt'] = FieldValue.serverTimestamp();
      await productReference.set(productData);
    } else {
      await productReference.update(productData);
    }
  }
}
