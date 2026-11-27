import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:http/http.dart' as http;

import 'image_upload_service.dart';

/// Implementação de [ImageUploadService] com envio client-side seguro para o ImageKit.
/// A chave privada (privateKey) nunca é exposta no cliente Flutter; as assinaturas
/// temporárias HMAC-SHA1 são geradas no backend (Cloud Function ou Cloudflare Worker).
class ImageKitUploadService implements ImageUploadService {
  ImageKitUploadService({
    FirebaseFunctions? functions,
    http.Client? httpClient,
    this.customAuthEndpoint,
  })  : _functions = functions ??
            FirebaseFunctions.instanceFor(region: 'southamerica-east1'),
        _httpClient = httpClient ?? http.Client();

  final FirebaseFunctions _functions;
  final http.Client _httpClient;

  /// Endpoint HTTP alternativo (ex: Cloudflare Worker) caso o Firebase Blaze não esteja ativo.
  final Uri? customAuthEndpoint;

  static const String uploadUrl = 'https://upload.imagekit.io/api/v1/files/upload';
  static const int maxFileSize = 10 * 1024 * 1024; // 10 MB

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

    // 1. Obter assinatura temporária segura do backend
    final authData = await _fetchAuthSignature();
    if (authData.enabled == false ||
        authData.token.isEmpty ||
        authData.signature.isEmpty ||
        authData.publicKey.isEmpty) {
      throw StateError(
        authData.message ?? 'ImageKit não está configurado no servidor.',
      );
    }

    onProgress?.call(0.2);

    // 2. Montar multipart request direto para a API REST do ImageKit
    final request = http.MultipartRequest('POST', Uri.parse(uploadUrl));
    request.fields['token'] = authData.token;
    request.fields['expire'] = authData.expire.toString();
    request.fields['signature'] = authData.signature;
    request.fields['publicKey'] = authData.publicKey;
    request.fields['fileName'] = fileName;
    request.fields['folder'] = folder.startsWith('/') ? folder : '/$folder';
    request.fields['useUniqueFileName'] = 'true';

    request.files.add(
      http.MultipartFile.fromBytes(
        'file',
        bytes,
        filename: fileName,
      ),
    );

    onProgress?.call(0.5);

    // 3. Enviar requisição
    final streamedResponse = await _httpClient.send(request);
    final response = await http.Response.fromStream(streamedResponse);

    onProgress?.call(0.9);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      final jsonResponse = jsonDecode(response.body) as Map<String, dynamic>;
      final url = jsonResponse['url'] as String?;
      if (url == null || url.isEmpty) {
        throw StateError('O ImageKit não retornou a URL pública da imagem.');
      }
      onProgress?.call(1.0);
      return url;
    } else {
      String errorMessage;
      try {
        final errJson = jsonDecode(response.body) as Map<String, dynamic>;
        errorMessage = errJson['message']?.toString() ?? response.body;
      } catch (_) {
        errorMessage = response.body;
      }
      throw StateError('Falha no upload ImageKit (${response.statusCode}): $errorMessage');
    }
  }

  Future<_ImageKitAuthData> _fetchAuthSignature() async {
    if (customAuthEndpoint != null) {
      final response = await _httpClient.get(customAuthEndpoint!);
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        return _ImageKitAuthData.fromMap(data);
      }
    }

    try {
      final result = await _functions
          .httpsCallable('getImageKitAuth')
          .call<Map<String, dynamic>>();
      return _ImageKitAuthData.fromMap(result.data);
    } on FirebaseFunctionsException catch (e) {
      return _ImageKitAuthData(
        enabled: false,
        token: '',
        expire: 0,
        signature: '',
        publicKey: '',
        message: 'Função de assinatura ImageKit indisponível: ${e.message}',
      );
    } catch (e) {
      return _ImageKitAuthData(
        enabled: false,
        token: '',
        expire: 0,
        signature: '',
        publicKey: '',
        message: 'Não foi possível obter autenticação do ImageKit: $e',
      );
    }
  }
}

class _ImageKitAuthData {
  const _ImageKitAuthData({
    required this.token,
    required this.expire,
    required this.signature,
    required this.publicKey,
    this.enabled = true,
    this.message,
  });

  factory _ImageKitAuthData.fromMap(Map<String, dynamic> map) {
    return _ImageKitAuthData(
      enabled: map['enabled'] != false,
      token: (map['token'] ?? '').toString(),
      expire: int.tryParse(map['expire']?.toString() ?? '0') ?? 0,
      signature: (map['signature'] ?? '').toString(),
      publicKey: (map['publicKey'] ?? '').toString(),
      message: map['message']?.toString(),
    );
  }

  final bool enabled;
  final String token;
  final int expire;
  final String signature;
  final String publicKey;
  final String? message;
}

