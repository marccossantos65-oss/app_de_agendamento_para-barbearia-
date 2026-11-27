import 'package:cloud_firestore/cloud_firestore.dart';

/// Allowlisted public data copied by trusted Cloud Functions.
///
/// The owner UID and private profile are deliberately not returned here.
class PublicStoreReference {
  const PublicStoreReference({
    required this.code,
    this.companyName,
    this.description,
    this.whatsapp,
    this.logoUrl,
    this.coverUrl,
    this.address,
    this.city,
    this.deliveryInformation,
  });

  final String code;
  final String? companyName;
  final String? description;
  final String? whatsapp;
  final String? logoUrl;
  final String? coverUrl;
  final String? address;
  final String? city;
  final String? deliveryInformation;
}

/// Resolves a code against the public storefront projection, never `users/{uid}`.
class StorefrontResolver {
  StorefrontResolver({FirebaseFirestore? firestore})
      : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  Future<PublicStoreReference?> resolve(String storeCode) async {
    final code = storeCode.trim().toUpperCase();
    if (!RegExp(r'^[A-Z0-9]{8}$').hasMatch(code)) return null;

    final snapshot =
        await _firestore.collection('publicStores').doc(code).get();
    if (!snapshot.exists) return null;
    final data = snapshot.data()!;

    return PublicStoreReference(
      code: code,
      companyName: _optionalString(data['companyName']),
      description: _optionalString(data['description']),
      whatsapp: _optionalString(data['whatsapp']),
      logoUrl: _optionalString(data['logoUrl']),
      coverUrl: _optionalString(data['coverUrl']),
      address: _optionalString(data['address']),
      city: _optionalString(data['city']),
      deliveryInformation: _optionalString(data['deliveryInformation']),
    );
  }
}

String? _optionalString(Object? value) {
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}
