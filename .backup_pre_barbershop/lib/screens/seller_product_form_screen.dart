import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../models/store_access.dart';
import '../core/theme/app_colors.dart';
import '../services/seller_product_form_service.dart';

class SellerProductFormScreen extends StatefulWidget {
  const SellerProductFormScreen({
    super.key,
    required this.access,
    this.productId,
  });

  final StoreAccess access;

  /// When supplied, saves to that product and preserves its existing images.
  final String? productId;

  @override
  State<SellerProductFormScreen> createState() =>
      _SellerProductFormScreenState();
}

class _SellerProductFormScreenState extends State<SellerProductFormScreen> {
  static const _maxImageBytes = 10 * 1024 * 1024;
  static const _allowedImageExtensions = {
    'jpg',
    'jpeg',
    'png',
    'webp',
    'gif',
    'heic',
    'heif',
  };
  static const _allowedImageContentTypes = {
    'image/jpeg',
    'image/jpg',
    'image/png',
    'image/webp',
    'image/gif',
    'image/heic',
    'image/heif',
  };

  final _formKey = GlobalKey<FormState>();
  final _productService = SellerProductFormService();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _priceController = TextEditingController();
  final _stockController = TextEditingController();
  final _deliveryController = TextEditingController();

  bool? _isAvailable;
  bool _isSaving = false;
  bool _isLoadingImages = false;
  bool _savedImagesLoaded = false;
  String? _productOwnerUid;
  double _uploadProgress = 0;
  final List<String> _savedImageUrls = [];
  final List<_SelectedImage> _selectedImages = [];
  _SaveStatus _saveStatus = _SaveStatus.idle;
  String? _statusMessage;

  int get _imageCount => _savedImageUrls.length + _selectedImages.length;

  @override
  void initState() {
    super.initState();
    if (widget.productId != null) {
      _loadSavedImages();
    } else {
      _savedImagesLoaded = true;
    }
  }

  Future<void> _loadSavedImages() async {
    final user = FirebaseAuth.instance.currentUser;
    if (widget.productId == null) return;
    if (user == null) {
      if (mounted) {
        setState(() {
          _saveStatus = _SaveStatus.error;
          _statusMessage = 'Entre na conta do lojista para carregar o produto.';
        });
      }
      return;
    }
    setState(() => _isLoadingImages = true);
    try {
      final data = await _productService.loadProduct(
        ownerUid: user.uid,
        productId: widget.productId!,
      );
      if (data == null) {
        throw StateError('Este produto não existe mais. Atualize a listagem.');
      }
      final urls = data['imageUrls'];
      if (mounted) {
        setState(() {
          _productOwnerUid = user.uid;
          _nameController.text = data['name'] as String? ?? '';
          _descriptionController.text = data['description'] as String? ?? '';
          _priceController.text = data['price']?.toString() ?? '';
          _stockController.text = data['stockQuantity']?.toString() ?? '';
          _deliveryController.text =
              data['deliveryInformation'] as String? ?? '';
          _isAvailable = data['isAvailable'] as bool?;
          _savedImageUrls
            ..clear()
            ..addAll(urls is List
                ? urls.whereType<String>().take(5)
                : const <String>[]);
          _savedImagesLoaded = true;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _saveStatus = _SaveStatus.error;
          _statusMessage = _errorMessage(error, loadingImages: true);
        });
      }
    } finally {
      if (mounted) setState(() => _isLoadingImages = false);
    }
  }

  Future<void> _pickImages() async {
    final remaining = 5 - _imageCount;
    if (remaining <= 0) return;
    try {
      final files = await ImagePicker().pickMultiImage(limit: remaining);
      final picked = <_SelectedImage>[];
      for (final file in files.take(remaining)) {
        final extensionSeparator = file.name.lastIndexOf('.');
        final hasFileExtension = extensionSeparator >= 0;
        final extension = hasFileExtension
            ? file.name.substring(extensionSeparator + 1).toLowerCase()
            : '';
        final contentType = (file.mimeType ?? 'image/$extension').toLowerCase();
        if (!hasFileExtension ||
            !_allowedImageExtensions.contains(extension) ||
            !_allowedImageContentTypes.contains(contentType)) {
          throw StateError(
            'Use imagens JPEG, PNG, WebP, GIF, HEIC ou HEIF.',
          );
        }
        if (await file.length() > _maxImageBytes) {
          throw StateError('Cada imagem pode ter no máximo 10 MiB.');
        }
        picked.add(_SelectedImage(file: file, bytes: await file.readAsBytes()));
      }
      if (!mounted || picked.isEmpty) return;
      setState(() {
        _selectedImages.addAll(picked);
        _saveStatus = _SaveStatus.idle;
        _statusMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saveStatus = _SaveStatus.error;
        _statusMessage = _errorMessage(error);
      });
    }
  }

  void _removeSelectedImage(_SelectedImage image) {
    setState(() => _selectedImages.remove(image));
  }

  void _removeSavedImage(String url) {
    setState(() => _savedImageUrls.remove(url));
  }

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _priceController.dispose();
    _stockController.dispose();
    _deliveryController.dispose();
    super.dispose();
  }

  void _clearStatus() {
    if (_saveStatus == _SaveStatus.idle) return;
    setState(() {
      _saveStatus = _SaveStatus.idle;
      _statusMessage = null;
    });
  }

  String? _validateRequired(String? value, String label) {
    if (value == null || value.trim().isEmpty) return 'Informe $label.';
    return null;
  }

  String? _validatePrice(String? value) {
    final required = _validateRequired(value, 'o preço');
    if (required != null) return required;
    final normalized = value!.trim().replaceAll(',', '.');
    final price = double.tryParse(normalized);
    if (price == null || !price.isFinite || price <= 0) {
      return 'Informe um preço válido maior que zero.';
    }
    return null;
  }

  String? _validateStock(String? value) {
    final required = _validateRequired(value, 'a quantidade em estoque');
    if (required != null) return required;
    final quantity = int.tryParse(value!.trim());
    if (quantity == null || quantity < 0) {
      return 'Informe uma quantidade inteira igual ou maior que zero.';
    }
    return null;
  }

  Future<void> _saveProduct() async {
    if (!_savedImagesLoaded || !_formKey.currentState!.validate()) return;

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() {
        _saveStatus = _SaveStatus.error;
        _statusMessage =
            'Entre em uma conta de vendedor para cadastrar produtos.';
      });
      return;
    }
    if (widget.productId != null && user.uid != _productOwnerUid) {
      setState(() {
        _saveStatus = _SaveStatus.error;
        _statusMessage =
            'A conta ativa mudou. Reabra o formulário pela conta proprietária do produto.';
      });
      return;
    }

    setState(() {
      _isSaving = true;
      _saveStatus = _SaveStatus.idle;
      _statusMessage = null;
    });

    try {
      final access = await StoreAccess.forUser(user, forceRefresh: true);
      final canSave = widget.access.isOwner &&
          access.isOwner &&
          (widget.productId == null
              ? widget.access.allows(StorePermission.createProducts) &&
                  access.allows(StorePermission.createProducts)
              : widget.access.allows(StorePermission.editProducts) &&
                  widget.access.allows(StorePermission.manageStock) &&
                  access.allows(StorePermission.editProducts) &&
                  access.allows(StorePermission.manageStock));
      if (!canSave) {
        throw StateError(
          'Esta conta não tem permissão para salvar este produto.',
        );
      }

      final price =
          double.parse(_priceController.text.trim().replaceAll(',', '.'));
      final stockQuantity = int.parse(_stockController.text.trim());

      final productFields = <String, dynamic>{
        'name': _nameController.text.trim(),
        'description': _descriptionController.text.trim(),
        'price': price,
        'currency': 'BRL',
        'stockQuantity': stockQuantity,
        'isAvailable': _isAvailable,
        'deliveryInformation': _deliveryController.text.trim(),
      };
      _uploadProgress = 0;
      await _productService.saveProduct(
        ownerUid: user.uid,
        productId: widget.productId,
        fields: productFields,
        savedImageUrls: _savedImageUrls,
        newImages: _selectedImages
            .map((image) => ProductImageUpload(
                  fileName: image.file.name,
                  bytes: image.bytes,
                  mimeType: image.file.mimeType,
                ))
            .toList(growable: false),
        onUploadProgress: (progress) {
          if (mounted) setState(() => _uploadProgress = progress);
        },
      );

      if (!mounted) return;
      setState(() {
        _saveStatus = _SaveStatus.success;
        _statusMessage = widget.productId == null
            ? 'Produto cadastrado com sucesso.'
            : 'Produto salvo com sucesso.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saveStatus = _SaveStatus.error;
        _statusMessage = _errorMessage(error);
      });
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  String _errorMessage(Object error, {bool loadingImages = false}) {
    if (error is FirebaseException && error.code == 'permission-denied') {
      if (error.plugin == 'firebase_storage') {
        return 'O Firebase Storage negou o envio da imagem. Verifique se o bucket está ativo e se as regras permitem gravação para este vendedor.';
      }
      return loadingImages
          ? 'O Firestore não autorizou a leitura das imagens já salvas.'
          : 'O Firestore não autorizou o salvamento deste produto. Verifique as regras de segurança.';
    }
    if (error is FirebaseException && error.plugin == 'firebase_storage') {
      return 'Falha ao enviar a imagem para o Firebase Storage (${error.code}). O produto não foi informado como concluído.';
    }
    if (error is StateError) return error.message;
    if (loadingImages) return 'Não foi possível carregar as imagens já salvas.';
    return 'Não foi possível salvar o produto. Tente novamente.';
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(
            widget.productId == null ? 'Cadastrar produto' : 'Editar produto'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.all(24),
                children: [
                  if (_statusMessage != null) ...[
                    _StatusBanner(
                      message: _statusMessage!,
                      isSuccess: _saveStatus == _SaveStatus.success,
                    ),
                    const SizedBox(height: 16),
                  ],
                  Text(
                    'Informações do produto',
                    style: Theme.of(context).textTheme.displayMedium,
                  ),
                  const SizedBox(height: 20),
                  TextFormField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Nome do produto *',
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) => _validateRequired(value, 'o nome'),
                    onChanged: (_) => _clearStatus(),
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _descriptionController,
                    minLines: 3,
                    maxLines: 5,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Descrição *',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                    validator: (value) =>
                        _validateRequired(value, 'a descrição'),
                    onChanged: (_) => _clearStatus(),
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, constraints) {
                      final priceField = TextFormField(
                        controller: _priceController,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Preço (BRL) *',
                          prefixText: 'R\$ ',
                          border: OutlineInputBorder(),
                        ),
                        validator: _validatePrice,
                        onChanged: (_) => _clearStatus(),
                      );
                      final stockField = TextFormField(
                        controller: _stockController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Quantidade em estoque *',
                          border: OutlineInputBorder(),
                        ),
                        validator: _validateStock,
                        onChanged: (_) => _clearStatus(),
                      );
                      if (constraints.maxWidth < 480) {
                        return Column(
                          children: [
                            priceField,
                            const SizedBox(height: 16),
                            stockField,
                          ],
                        );
                      }
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: priceField),
                          const SizedBox(width: 16),
                          Expanded(child: stockField),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 16),
                  DropdownButtonFormField<bool>(
                    value: _isAvailable,
                    decoration: const InputDecoration(
                      labelText: 'Disponibilidade *',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: true, child: Text('Disponível')),
                      DropdownMenuItem(
                        value: false,
                        child: Text('Indisponível'),
                      ),
                    ],
                    validator: (value) => value == null
                        ? 'Selecione a disponibilidade do produto.'
                        : null,
                    onChanged: (value) {
                      setState(() {
                        _isAvailable = value;
                        _saveStatus = _SaveStatus.idle;
                        _statusMessage = null;
                      });
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _deliveryController,
                    minLines: 2,
                    maxLines: 4,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(
                      labelText: 'Informações sobre entrega',
                      hintText: 'Informe opções ou condições de entrega.',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (_) => _clearStatus(),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'Imagens do produto',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 8),
                  Text('Selecione até cinco imagens para este produto.',
                      style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 12),
                  _ProductImagePicker(
                    savedUrls: _savedImageUrls,
                    selectedImages: _selectedImages,
                    onAdd: _pickImages,
                    onRemoveSaved: _removeSavedImage,
                    onRemoveSelected: _removeSelectedImage,
                    isLoading: _isLoadingImages,
                    canRetry: !_savedImagesLoaded && !_isLoadingImages,
                    onRetry: _loadSavedImages,
                    isBusy: _isSaving,
                  ),
                  if (_isSaving && _selectedImages.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(value: _uploadProgress),
                    const SizedBox(height: 6),
                    Text(
                      'Enviando imagens… ${(_uploadProgress * 100).round()}%',
                    ),
                  ],
                  const SizedBox(height: 28),
                  ElevatedButton.icon(
                    onPressed:
                        _isSaving || _isLoadingImages || !_savedImagesLoaded
                            ? null
                            : _saveProduct,
                    icon: _isSaving
                        ? const SizedBox(
                            height: 18,
                            width: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.save_outlined),
                    label: Text(_isSaving
                        ? 'Enviando e salvando…'
                        : widget.productId == null
                            ? 'Cadastrar produto'
                            : 'Salvar produto'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    '* Campos obrigatórios',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _SaveStatus { idle, success, error }

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({required this.message, required this.isSuccess});

  final String message;
  final bool isSuccess;

  @override
  Widget build(BuildContext context) {
    final color = isSuccess
        ? AppColors.textSecondary
        : Theme.of(context).colorScheme.error;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: isSuccess ? AppColors.divider : color),
      ),
      child: Row(
        children: [
          Icon(
            isSuccess ? Icons.check_circle_outline : Icons.error_outline,
            color: color,
          ),
          const SizedBox(width: 10),
          Expanded(child: Text(message)),
        ],
      ),
    );
  }
}

class _SelectedImage {
  const _SelectedImage({required this.file, required this.bytes});

  final XFile file;
  final Uint8List bytes;
}

class _ProductImagePicker extends StatelessWidget {
  const _ProductImagePicker({
    required this.savedUrls,
    required this.selectedImages,
    required this.onAdd,
    required this.onRemoveSaved,
    required this.onRemoveSelected,
    required this.isLoading,
    required this.canRetry,
    required this.onRetry,
    required this.isBusy,
  });

  final List<String> savedUrls;
  final List<_SelectedImage> selectedImages;
  final VoidCallback onAdd;
  final ValueChanged<String> onRemoveSaved;
  final ValueChanged<_SelectedImage> onRemoveSelected;
  final bool isLoading;
  final bool canRetry;
  final VoidCallback onRetry;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    if (isLoading) return const Center(child: CircularProgressIndicator());
    if (canRetry) {
      return OutlinedButton.icon(
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
        label: const Text('Tentar carregar imagens salvas novamente'),
      );
    }
    final count = savedUrls.length + selectedImages.length;
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 600 ? 5 : 3;
        return GridView.builder(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: count < 5 ? count + 1 : count,
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: columns,
            crossAxisSpacing: 8,
            mainAxisSpacing: 8,
            childAspectRatio: 1,
          ),
          itemBuilder: (context, index) {
            if (index == count && count < 5) {
              return OutlinedButton(
                onPressed: isBusy ? null : onAdd,
                child: const Icon(Icons.add_photo_alternate_outlined, size: 32),
              );
            }
            final isSaved = index < savedUrls.length;
            final child = isSaved
                ? Image.network(savedUrls[index],
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) =>
                        const Icon(Icons.broken_image_outlined))
                : Image.memory(selectedImages[index - savedUrls.length].bytes,
                    fit: BoxFit.cover);
            return Stack(
              fit: StackFit.expand,
              children: [
                ClipRRect(
                    borderRadius: BorderRadius.circular(10), child: child),
                Positioned(
                  top: 4,
                  right: 4,
                  child: IconButton.filledTonal(
                    tooltip: 'Remover imagem',
                    onPressed: isBusy
                        ? null
                        : () => isSaved
                            ? onRemoveSaved(savedUrls[index])
                            : onRemoveSelected(
                                selectedImages[index - savedUrls.length]),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ),
                if (!isSaved)
                  const Positioned(
                    left: 6,
                    bottom: 6,
                    child: Chip(label: Text('Selecionada')),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}
