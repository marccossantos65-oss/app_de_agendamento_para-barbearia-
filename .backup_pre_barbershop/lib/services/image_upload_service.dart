import 'dart:typed_data';

/// Interface abstrata para serviços de upload de imagem da loja.
/// Suporta ImageKit e Firebase Storage com a mesma interface.
abstract class ImageUploadService {
  /// Envia os bytes de uma imagem e retorna a URL pública acessível.
  ///
  /// [bytes]: Conteúdo binário da imagem.
  /// [fileName]: Nome original do arquivo (usado para extrair extensão).
  /// [folder]: Caminho lógico de armazenamento (ex: 'users/123/products/abc').
  /// [mimeType]: Tipo MIME opcional (ex: 'image/jpeg', 'image/png').
  /// [onProgress]: Callback de progresso variando de 0.0 a 1.0.
  Future<String> uploadImage({
    required Uint8List bytes,
    required String fileName,
    required String folder,
    String? mimeType,
    void Function(double progress)? onProgress,
  });
}

