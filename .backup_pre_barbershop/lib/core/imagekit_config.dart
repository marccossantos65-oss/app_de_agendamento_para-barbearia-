/// Configuração de integração com o ImageKit para upload de imagens.
///
/// O ImageKit requer uma assinatura HMAC-SHA1 temporária gerada no backend.
/// Esta assinatura pode ser obtida de duas formas, sem expor a Private Key
/// no cliente Flutter:
///
/// 1. Cloud Function `getImageKitAuth` (requer Firebase Blaze, não implantado
///    neste estágio, sem custos enquanto não publicado).
/// 2. Cloudflare Worker gratuito (backend_alternatives/imagekit_auth_worker.js),
///    que não exige cartão de crédito. Requer implantação manual no Cloudflare
///    com as secrets IMAGEKIT_PRIVATE_KEY e IMAGEKIT_PUBLIC_KEY.
///
/// Em nenhum momento a Private Key do ImageKit é usada no código Dart do
/// cliente. Ela permanece exclusivamente no backend.
class ImageKitConfig {
  ImageKitConfig._();

  /// Endpoint HTTP alternativo para obtenção da assinatura ImageKit.
  ///
  /// Quando `null`, o cliente usa a Cloud Function `getImageKitAuth` do
  /// Firebase. Quando informado (ex: URL do Cloudflare Worker), o cliente
  /// consulta esse endpoint externo primeiro.
  ///
  /// Defina este valor apenas após implantar o Worker no Cloudflare e
  /// configurar as secrets correspondentes. Não insira chaves privadas aqui.
  static const Uri? customAuthEndpoint = null;

  /// Tamanho máximo de arquivo permitido para upload (10 MB).
  static const int maxFileSize = 10 * 1024 * 1024;

  /// Pasta padrão no ImageKit para imagens de produtos.
  static const String productsFolder = '/products';
}
