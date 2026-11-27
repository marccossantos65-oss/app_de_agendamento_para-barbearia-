import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:image_picker/image_picker.dart';

import '../models/store_access.dart';
import '../core/theme/app_colors.dart';
import '../services/image_upload_factory.dart';
import 'customer_storefront_screen.dart';

/// Perfil comercial privado do vendedor, com projeção pública allowlistada.
class SellerBusinessProfileScreen extends StatefulWidget {
  const SellerBusinessProfileScreen({
    super.key,
    required this.access,
  });

  final StoreAccess access;

  @override
  State<SellerBusinessProfileScreen> createState() =>
      _SellerBusinessProfileScreenState();
}

class _SellerBusinessProfileScreenState
    extends State<SellerBusinessProfileScreen> {
  final _formKey = GlobalKey<FormState>();
  final _companyNameController = TextEditingController();
  final _whatsappController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _addressController = TextEditingController();
  final _cityController = TextEditingController();
  final _deliveryInfoController = TextEditingController();
  _ProfileStatus _status = _ProfileStatus.loading;
  String? _statusMessage;
  String? _ownerUid;
  String? _storeCode;
  String? _storeCodeMessage;
  bool _requestingStoreCode = false;
  String? _logoUrl;
  String? _coverUrl;
  _SelectedProfileImage? _selectedLogo;
  _SelectedProfileImage? _selectedCover;
  bool _uploadingImages = false;
  double _uploadProgress = 0;

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  DocumentReference<Map<String, dynamic>> _profileReference(String uid) {
    return FirebaseFirestore.instance
        .collection('users')
        .doc(uid)
        .collection('businessProfile')
        .doc('data');
  }

  Future<bool> _canEditProfile(User user) async {
    final access = await StoreAccess.forUser(user, forceRefresh: true);
    return widget.access.isOwner &&
        access.isOwner &&
        widget.access.allows(StorePermission.editBusinessProfile) &&
        access.allows(StorePermission.editBusinessProfile);
  }

  Future<void> _loadProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() {
        _status = _ProfileStatus.loadError;
        _statusMessage =
            'Entre em uma conta de vendedor para carregar o perfil.';
      });
      return;
    }

    _ownerUid = user.uid;
    try {
      if (!await _canEditProfile(user)) {
        throw StateError(
            'Esta conta não tem permissão para editar o perfil comercial.');
      }

      final profile = await _profileReference(user.uid).get();
      final data = profile.data();
      if (data != null) {
        _companyNameController.text = data['companyName'] as String? ?? '';
        _whatsappController.text = data['whatsapp'] as String? ?? '';
        _descriptionController.text = data['description'] as String? ?? '';
        _addressController.text = data['address'] as String? ?? '';
        _cityController.text = data['city'] as String? ?? '';
        _deliveryInfoController.text =
            data['deliveryInformation'] as String? ?? '';
        _logoUrl = data['logoUrl'] as String?;
        _coverUrl = data['coverUrl'] as String?;
      }
      if (!mounted) return;
      setState(() {
        _status = _ProfileStatus.ready;
        _statusMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _status = _ProfileStatus.loadError;
        _statusMessage = _errorMessage(error, loading: true);
      });
    }
  }

  Future<void> _saveProfile() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      setState(() {
        _status = _ProfileStatus.loadError;
        _statusMessage = 'Entre em uma conta de vendedor antes de salvar.';
      });
      return;
    }
    if (user.uid != _ownerUid) {
      setState(() {
        _status = _ProfileStatus.loadError;
        _statusMessage =
            'A conta ativa mudou. Reabra a tela para carregar o perfil.';
      });
      return;
    }

    setState(() {
      _status = _ProfileStatus.saving;
      _statusMessage = null;
    });

    var textSaved = false;
    try {
      if (!await _canEditProfile(user)) {
        throw StateError(
            'Esta conta não tem permissão para editar o perfil comercial.');
      }
      final profile = _profileReference(user.uid);
      await profile.set({
        'companyName': _companyNameController.text.trim(),
        'whatsapp': _whatsappController.text.trim(),
        'description': _descriptionController.text.trim(),
        'address': _addressController.text.trim(),
        'city': _cityController.text.trim(),
        'deliveryInformation': _deliveryInfoController.text.trim(),
        'logoUrl': _logoUrl ?? '',
        'coverUrl': _coverUrl ?? '',
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true));
      textSaved = true;

      final imagesToUpload = [
        if (_selectedLogo != null) ('logoUrl', _selectedLogo!),
        if (_selectedCover != null) ('coverUrl', _selectedCover!),
      ];
      if (imagesToUpload.isNotEmpty) {
        setState(() {
          _uploadingImages = true;
          _uploadProgress = 0;
        });
        for (var index = 0; index < imagesToUpload.length; index++) {
          final (field, image) = imagesToUpload[index];
          await _uploadProfileImage(
            uid: user.uid,
            profile: profile,
            field: field,
            image: image,
            index: index,
            count: imagesToUpload.length,
          );
        }
      }

      if (!mounted) return;
      setState(() {
        _uploadingImages = false;
        _status = _ProfileStatus.saved;
        _statusMessage = 'Perfil comercial salvo com sucesso.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _uploadingImages = false;
        _status = _ProfileStatus.saveError;
        _statusMessage = _errorMessage(error, textSaved: textSaved);
      });
    }
  }

  Future<void> _pickProfileImage({required bool isLogo}) async {
    try {
      final file = await ImagePicker().pickImage(source: ImageSource.gallery);
      if (file == null) return;
      final image = _SelectedProfileImage(
        file: file,
        bytes: await file.readAsBytes(),
      );
      if (!mounted) return;
      setState(() {
        if (isLogo) {
          _selectedLogo = image;
        } else {
          _selectedCover = image;
        }
        _statusMessage = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _status = _ProfileStatus.saveError;
        _statusMessage =
            error is FirebaseException && error.code == 'permission-denied'
                ? 'O acesso à seleção ou ao armazenamento da imagem foi negado.'
                : 'Não foi possível selecionar esta imagem.';
      });
    }
  }

  Future<void> _uploadProfileImage({
    required String uid,
    required DocumentReference<Map<String, dynamic>> profile,
    required String field,
    required _SelectedProfileImage image,
    required int index,
    required int count,
  }) async {
    final uploadService = SmartImageUploadService();
    final downloadUrl = await uploadService.uploadImage(
      bytes: image.bytes,
      fileName: image.file.name,
      mimeType: image.file.mimeType,
      folder: 'users/$uid/businessProfile',
      onProgress: (fraction) {
        if (mounted) {
          setState(() {
            _uploadProgress = (index + fraction) / count;
          });
        }
      },
    );
    await profile.set({
      field: downloadUrl,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
    if (!mounted) return;
    setState(() {
      if (field == 'logoUrl') {
        _logoUrl = downloadUrl;
        _selectedLogo = null;
      } else {
        _coverUrl = downloadUrl;
        _selectedCover = null;
      }
    });
  }

  String? _validateCompanyName(String? value) {
    final name = value?.trim() ?? '';
    if (name.isEmpty) return 'Informe o nome comercial da loja.';
    if (name.length > 100) return 'Use até 100 caracteres.';
    return null;
  }

  String? _validateWhatsApp(String? value) {
    final number = value?.trim() ?? '';
    if (number.isEmpty) return null;
    if (!RegExp(r'^\+?[0-9\s().-]+$').hasMatch(number)) {
      return 'Use somente números, espaços e sinais de telefone.';
    }
    final digits = number.replaceAll(RegExp(r'\D'), '');
    if (!RegExp(r'^[1-9][0-9]{7,14}$').hasMatch(digits)) {
      return 'Informe de 8 a 15 dígitos, incluindo o código do país.';
    }
    return null;
  }

  Future<void> _requestStoreCode() async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null || user.uid != _ownerUid) {
      setState(() => _storeCodeMessage =
          'Entre novamente na conta proprietária desta loja.');
      return;
    }
    setState(() {
      _requestingStoreCode = true;
      _storeCodeMessage = null;
    });
    try {
      final result = await FirebaseFunctions.instanceFor(
        region: 'southamerica-east1',
      ).httpsCallable('requestStoreCode').call<Map<String, dynamic>>();
      final code = (result.data as Map?)?['code'];
      if (code is! String || !RegExp(r'^[A-Z0-9]{8}$').hasMatch(code)) {
        throw StateError('A função não retornou um código válido.');
      }
      if (!mounted) return;
      setState(() {
        _storeCode = code;
        _storeCodeMessage = 'Este é o código exclusivo da sua loja.';
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() {
        _storeCodeMessage = switch (error.code) {
          'unauthenticated' => 'Entre na conta proprietária da loja.',
          'permission-denied' ||
          'failed-precondition' =>
            'A conta ainda não tem a autorização de vendedor emitida pelo servidor. Peça a configuração segura da função antes de solicitar o código.',
          'unavailable' ||
          'not-found' =>
            'A função ainda não está implantada ou configurada neste projeto.',
          _ => 'Não foi possível reservar o código da loja (${error.code}).',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _storeCodeMessage =
          'Não foi possível obter o código exclusivo da loja.');
    } finally {
      if (mounted) setState(() => _requestingStoreCode = false);
    }
  }

  String _errorMessage(
    Object error, {
    bool loading = false,
    bool textSaved = false,
  }) {
    if (error is FirebaseException && error.code == 'permission-denied') {
      if (error.plugin == 'firebase_storage') {
        return textSaved
            ? 'Os dados comerciais foram salvos, mas o Firebase Storage negou o envio de uma imagem. Imagens não concluídas continuam associadas à versão anterior; verifique o bucket e as regras de Storage.'
            : 'O Firebase Storage negou o upload da imagem. Verifique o bucket e as regras de Storage.';
      }
      if (textSaved) {
        return 'Os dados comerciais foram salvos, mas o Firestore negou a gravação do endereço da imagem. O arquivo pode ter sido enviado sem ser associado ao perfil.';
      }
      return 'O Firestore não autorizou ${loading ? 'a leitura' : 'a gravação'} '
          'deste perfil. Verifique as regras de segurança.';
    }
    if (error is FirebaseException && error.plugin == 'firebase_storage') {
      return textSaved
          ? 'Os dados comerciais foram salvos, mas o upload de uma imagem falhou (${error.code}). Imagens não concluídas continuam associadas à versão anterior.'
          : 'O upload da imagem falhou (${error.code}).';
    }
    if (error is StateError) return error.message;
    if (textSaved) {
      return 'Os dados comerciais foram salvos, mas não foi possível concluir a atualização da imagem. Tente novamente.';
    }
    return loading
        ? 'Não foi possível carregar o perfil comercial. Tente novamente.'
        : 'Não foi possível salvar o perfil comercial. Tente novamente.';
  }

  @override
  void dispose() {
    _companyNameController.dispose();
    _whatsappController.dispose();
    _descriptionController.dispose();
    _addressController.dispose();
    _cityController.dispose();
    _deliveryInfoController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Perfil comercial')),
      body: SafeArea(
        child: _status == _ProfileStatus.loading
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(24),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_statusMessage != null) ...[
                            _StatusBanner(
                              message: _statusMessage!,
                              isSuccess: _status == _ProfileStatus.saved,
                            ),
                            const SizedBox(height: 16),
                          ],
                          Text(
                            'Identidade da empresa',
                            style: Theme.of(context).textTheme.displayMedium,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Apresente as informações comerciais da sua loja.',
                            style: Theme.of(context).textTheme.bodyMedium,
                          ),
                          const SizedBox(height: 24),
                          LayoutBuilder(
                            builder: (context, constraints) {
                              final logo = _ProfileImageCard(
                                title: 'Logo da loja',
                                icon: Icons.storefront_outlined,
                                imageUrl: _logoUrl,
                                selectedImage: _selectedLogo?.bytes,
                                height: constraints.maxWidth < 520 ? 148 : 180,
                                onSelect: _status == _ProfileStatus.saving
                                    ? null
                                    : () => _pickProfileImage(isLogo: true),
                                onRemoveSelection: _status ==
                                            _ProfileStatus.saving ||
                                        _selectedLogo == null
                                    ? null
                                    : () =>
                                        setState(() => _selectedLogo = null),
                              );
                              final cover = _ProfileImageCard(
                                title: 'Imagem de capa',
                                icon: Icons.image_outlined,
                                imageUrl: _coverUrl,
                                selectedImage: _selectedCover?.bytes,
                                height: constraints.maxWidth < 520 ? 148 : 180,
                                onSelect: _status == _ProfileStatus.saving
                                    ? null
                                    : () => _pickProfileImage(isLogo: false),
                                onRemoveSelection: _status ==
                                            _ProfileStatus.saving ||
                                        _selectedCover == null
                                    ? null
                                    : () =>
                                        setState(() => _selectedCover = null),
                              );
                              if (constraints.maxWidth < 520) {
                                return Column(
                                  children: [
                                    logo,
                                    const SizedBox(height: 16),
                                    cover,
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(flex: 2, child: logo),
                                  const SizedBox(width: 16),
                                  Expanded(flex: 3, child: cover),
                                ],
                              );
                            },
                          ),
                          const SizedBox(height: 24),
                          TextFormField(
                            controller: _companyNameController,
                            textCapitalization: TextCapitalization.words,
                            maxLength: 100,
                            validator: _validateCompanyName,
                            decoration: const InputDecoration(
                              labelText: 'Nome da empresa',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.business_outlined),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _whatsappController,
                            keyboardType: TextInputType.phone,
                            validator: _validateWhatsApp,
                            decoration: const InputDecoration(
                              labelText: 'WhatsApp comercial',
                              hintText: 'Código do país e número',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.chat_outlined),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _descriptionController,
                            minLines: 3,
                            maxLines: 5,
                            maxLength: 240,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Descrição do negócio',
                              hintText: 'Escreva uma apresentação curta.',
                              alignLabelWithHint: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _addressController,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Endereço da loja',
                              hintText: 'Rua, número, complemento',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.location_on_outlined),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _cityController,
                            textCapitalization: TextCapitalization.words,
                            decoration: const InputDecoration(
                              labelText: 'Localidade / Cidade',
                              hintText: 'Bairro, Cidade - UF',
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.map_outlined),
                            ),
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _deliveryInfoController,
                            minLines: 2,
                            maxLines: 4,
                            textCapitalization: TextCapitalization.sentences,
                            decoration: const InputDecoration(
                              labelText: 'Configurações de entrega',
                              hintText: 'Informe opções, taxas e prazos de entrega.',
                              alignLabelWithHint: true,
                              border: OutlineInputBorder(),
                              prefixIcon: Icon(Icons.local_shipping_outlined),
                            ),
                          ),
                          const SizedBox(height: 16),
                          if (_uploadingImages) ...[
                            LinearProgressIndicator(value: _uploadProgress),
                            const SizedBox(height: 8),
                            Text(
                              'Enviando imagens: ${(_uploadProgress * 100).round()}%',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                          ],
                          ElevatedButton.icon(
                            onPressed: _status == _ProfileStatus.saving
                                ? null
                                : _status == _ProfileStatus.loadError
                                    ? _loadProfile
                                    : _saveProfile,
                            icon: _status == _ProfileStatus.saving
                                ? const SizedBox(
                                    height: 18,
                                    width: 18,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2),
                                  )
                                : const Icon(Icons.save_outlined),
                            label: Text(
                              _status == _ProfileStatus.saving
                                  ? 'Salvando…'
                                  : _status == _ProfileStatus.loadError
                                      ? 'Tentar carregar novamente'
                                      : 'Salvar perfil',
                            ),
                          ),
                          const SizedBox(height: 24),
                          if (widget.access.isOwner) ...[
                            Text(
                              'Código da loja',
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            const SizedBox(height: 8),
                            if (_storeCode != null) ...[
                              SelectableText(
                                _storeCode!,
                                style:
                                    Theme.of(context).textTheme.headlineSmall,
                              ),
                              const SizedBox(height: 8),
                              FilledButton.tonalIcon(
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => CustomerStorefrontScreen(
                                        storeCode: _storeCode!,
                                      ),
                                    ),
                                  );
                                },
                                icon: const Icon(Icons.storefront_outlined),
                                label: const Text('Visualizar vitrine pública'),
                              ),
                            ] else
                              Text(
                                'Solicite um código exclusivo para compartilhar a vitrine.',
                                style: Theme.of(context).textTheme.bodyMedium,
                              ),
                            if (_storeCodeMessage != null) ...[
                              const SizedBox(height: 8),
                              Text(
                                _storeCodeMessage!,
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ],
                            const SizedBox(height: 12),
                            OutlinedButton.icon(
                              onPressed: _requestingStoreCode
                                  ? null
                                  : _requestStoreCode,
                              icon: _requestingStoreCode
                                  ? const SizedBox(
                                      height: 18,
                                      width: 18,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.qr_code_2_outlined),
                              label: Text(_requestingStoreCode
                                  ? 'Solicitando…'
                                  : _storeCode == null
                                      ? 'Gerar código da loja'
                                      : 'Carregar meu código'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

enum _ProfileStatus { loading, ready, saving, saved, loadError, saveError }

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

class _SelectedProfileImage {
  const _SelectedProfileImage({required this.file, required this.bytes});

  final XFile file;
  final Uint8List bytes;
}

class _ProfileImageCard extends StatelessWidget {
  const _ProfileImageCard({
    required this.title,
    required this.icon,
    required this.height,
    required this.imageUrl,
    required this.selectedImage,
    required this.onSelect,
    required this.onRemoveSelection,
  });

  final String title;
  final IconData icon;
  final double height;
  final String? imageUrl;
  final Uint8List? selectedImage;
  final VoidCallback? onSelect;
  final VoidCallback? onRemoveSelection;

  @override
  Widget build(BuildContext context) {
    final savedUrl = imageUrl?.trim();
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            height: height,
            color: AppColors.surface,
            child: selectedImage != null
                ? Image.memory(selectedImage!, fit: BoxFit.cover)
                : savedUrl != null && savedUrl.isNotEmpty
                    ? Image.network(
                        savedUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => _emptyPreview(context),
                      )
                    : _emptyPreview(context),
          ),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title, style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    OutlinedButton.icon(
                      onPressed: onSelect,
                      icon: const Icon(Icons.photo_library_outlined),
                      label: Text(savedUrl != null && savedUrl.isNotEmpty
                          ? 'Escolher outra'
                          : 'Selecionar imagem'),
                    ),
                    if (onRemoveSelection != null)
                      TextButton(
                        onPressed: onRemoveSelection,
                        child: const Text('Desfazer seleção'),
                      ),
                  ],
                ),
                Text(
                  selectedImage == null
                      ? savedUrl != null && savedUrl.isNotEmpty
                          ? 'Imagem salva'
                          : 'Nenhuma imagem adicionada'
                      : 'Prévia local; será enviada ao salvar.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _emptyPreview(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: AppColors.textSecondary),
            const SizedBox(height: 8),
            Text(
              'Imagem ainda não adicionada',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      );
}
