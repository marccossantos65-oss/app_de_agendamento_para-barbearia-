import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

import '../models/store_access.dart';

class SellerEmployeesScreen extends StatefulWidget {
  const SellerEmployeesScreen({super.key, required this.access});

  final StoreAccess access;

  @override
  State<SellerEmployeesScreen> createState() => _SellerEmployeesScreenState();
}

class _SellerEmployeesScreenState extends State<SellerEmployeesScreen> {
  final _functions =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');
  List<_Employee> _employees = const [];
  String? _storeCode;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  static const _permissionLabels = <StorePermission, String>{
    StorePermission.viewProducts: 'Visualizar produtos',
    StorePermission.createProducts: 'Cadastrar produtos',
    StorePermission.editProducts: 'Editar produtos',
    StorePermission.deleteProducts: 'Excluir produtos',
    StorePermission.manageStock: 'Gerenciar estoque',
    StorePermission.viewOrders: 'Visualizar pedidos',
    StorePermission.updateOrderStatus: 'Atualizar status dos pedidos',
    StorePermission.editBusinessProfile: 'Editar perfil comercial',
  };

  @override
  void initState() {
    super.initState();
    if (!widget.access.isOwner) {
      _loading = false;
      _error = 'Somente o proprietário autorizado pode gerenciar funcionários.';
    } else {
      _loadEmployees();
    }
  }

  Future<void> _loadEmployees() async {
    if (!widget.access.isOwner) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result =
          await _functions.httpsCallable('listStoreEmployees').call();
      final data = Map<String, dynamic>.from(result.data as Map);
      final rawEmployees = data['employees'];
      final employees = rawEmployees is List
          ? rawEmployees
              .whereType<Map>()
              .map((item) => _Employee.fromMap(
                    Map<String, dynamic>.from(item),
                  ))
              .toList(growable: false)
          : const <_Employee>[];
      if (!mounted) return;
      setState(() {
        _storeCode =
            data['storeCode'] is String ? data['storeCode'] as String : null;
        _employees = employees;
        _loading = false;
      });
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _functionError(error);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Não foi possível carregar os funcionários.';
      });
    }
  }

  Future<void> _addEmployee() async {
    final input = await showDialog<_EmployeeInput>(
      context: context,
      builder: (_) => const _EmployeeDialog(
        title: 'Adicionar funcionário',
        actionLabel: 'Atribuir acesso',
        permissionLabels: _permissionLabels,
        requiresEmail: true,
      ),
    );
    if (input == null || !mounted) return;
    await _performMutation(
      () => _functions.httpsCallable('addStoreEmployee').call({
        'email': input.email,
        'permissions':
            input.permissions.map((permission) => permission.name).toList(),
      }),
      successMessage:
          'Acesso atribuído à conta existente. Peça para entrar novamente; nenhum e-mail foi enviado.',
    );
  }

  Future<void> _editPermissions(_Employee employee) async {
    final input = await showDialog<_EmployeeInput>(
      context: context,
      builder: (_) => _EmployeeDialog(
        title: 'Permissões de ${employee.email}',
        actionLabel: 'Salvar permissões',
        permissionLabels: _permissionLabels,
        initialPermissions: employee.permissions,
      ),
    );
    if (input == null || !mounted) return;
    await _performMutation(
      () => _functions.httpsCallable('updateStoreEmployeePermissions').call({
        'employeeUid': employee.uid,
        'permissions':
            input.permissions.map((permission) => permission.name).toList(),
      }),
      successMessage: 'Permissões atualizadas.',
    );
  }

  Future<void> _revoke(_Employee employee) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Revogar acesso?'),
        content:
            Text('O acesso de ${employee.email} a esta loja será revogado.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Revogar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _performMutation(
      () => _functions.httpsCallable('revokeStoreEmployee').call({
        'employeeUid': employee.uid,
      }),
      successMessage: 'Acesso revogado.',
    );
  }

  Future<void> _performMutation(
    Future<HttpsCallableResult<dynamic>> Function() action, {
    required String successMessage,
  }) async {
    setState(() => _saving = true);
    try {
      await action();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(successMessage)),
      );
      await _loadEmployees();
    } on FirebaseFunctionsException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(_functionError(error))),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível concluir a operação.')),
      );
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.access.isOwner) {
      return Scaffold(
        appBar: AppBar(title: const Text('Funcionários')),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Somente o proprietário autorizado pode gerenciar funcionários.',
              textAlign: TextAlign.center,
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Funcionários'),
        actions: [
          IconButton(
            onPressed: _loading || _saving ? null : _loadEmployees,
            icon: const Icon(Icons.refresh),
            tooltip: 'Atualizar lista',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _loading || _saving ? null : _addEmployee,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Adicionar funcionário'),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: _buildBody(context),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) {
      return _Message(
        message: _error!,
        action: OutlinedButton.icon(
          onPressed: _loadEmployees,
          icon: const Icon(Icons.refresh),
          label: const Text('Tentar novamente'),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_saving) const LinearProgressIndicator(),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'Esta tela não libera acesso direto aos dados da loja. Produtos, estoque e perfil para funcionários ainda dependem de integração e regras do Firebase revisadas.',
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(
            _storeCode == null
                ? 'Código da loja indisponível'
                : 'Loja ${_storeCode!} · ${_employees.length} vínculo(s)',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        Expanded(
          child: _employees.isEmpty
              ? const _Message(
                  icon: Icons.group_outlined,
                  message: 'Ainda não há funcionários vinculados a esta loja.',
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                  itemCount: _employees.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final employee = _employees[index];
                    return _EmployeeCard(
                      employee: employee,
                      permissionLabels: _permissionLabels,
                      enabled: !_saving,
                      onEdit: () => _editPermissions(employee),
                      onRevoke: () => _revoke(employee),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _Employee {
  const _Employee({
    required this.uid,
    required this.email,
    required this.permissions,
    required this.status,
  });

  final String uid;
  final String email;
  final Set<StorePermission> permissions;
  final String status;

  factory _Employee.fromMap(Map<String, dynamic> data) {
    final rawPermissions = data['permissions'];
    return _Employee(
      uid: data['uid'] is String ? data['uid'] as String : '',
      email: data['email'] is String ? data['email'] as String : '',
      permissions: rawPermissions is List
          ? rawPermissions
              .whereType<String>()
              .map(_permissionFromName)
              .whereType<StorePermission>()
              .toSet()
          : const {},
      status: data['status'] is String ? data['status'] as String : 'unknown',
    );
  }
}

class _EmployeeCard extends StatelessWidget {
  const _EmployeeCard({
    required this.employee,
    required this.permissionLabels,
    required this.enabled,
    required this.onEdit,
    required this.onRevoke,
  });

  final _Employee employee;
  final Map<StorePermission, String> permissionLabels;
  final bool enabled;
  final VoidCallback onEdit;
  final VoidCallback onRevoke;

  @override
  Widget build(BuildContext context) {
    final active = employee.status == 'active';
    final revoking = employee.status == 'revoking';
    final canRetryRevoke = active || revoking || employee.status == 'revoked';
    final permissions = employee.permissions
        .map((permission) => permissionLabels[permission]!)
        .toList(growable: false);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Text(employee.email,
                    style: Theme.of(context).textTheme.titleMedium),
                Chip(label: Text(_statusLabel(employee.status))),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              permissions.isEmpty
                  ? 'Nenhuma permissão ativa'
                  : permissions.join(' · '),
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            if (active || revoking || employee.status == 'revoked') ...[
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                children: [
                  TextButton.icon(
                    onPressed: enabled && active ? onEdit : null,
                    icon: const Icon(Icons.tune),
                    label: const Text('Permissões'),
                  ),
                  TextButton.icon(
                    onPressed: enabled && canRetryRevoke ? onRevoke : null,
                    icon: const Icon(Icons.person_remove_outlined),
                    label: Text(
                      employee.status == 'revoked'
                          ? 'Conferir revogação'
                          : revoking
                              ? 'Concluir revogação'
                              : 'Revogar',
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmployeeInput {
  const _EmployeeInput({required this.email, required this.permissions});

  final String email;
  final Set<StorePermission> permissions;
}

class _EmployeeDialog extends StatefulWidget {
  const _EmployeeDialog({
    required this.title,
    required this.actionLabel,
    required this.permissionLabels,
    this.initialPermissions = const {},
    this.requiresEmail = false,
  });

  final String title;
  final String actionLabel;
  final Map<StorePermission, String> permissionLabels;
  final Set<StorePermission> initialPermissions;
  final bool requiresEmail;

  @override
  State<_EmployeeDialog> createState() => _EmployeeDialogState();
}

class _EmployeeDialogState extends State<_EmployeeDialog> {
  final _emailController = TextEditingController();
  late final Set<StorePermission> _selected;

  @override
  void initState() {
    super.initState();
    _selected = {...widget.initialPermissions};
  }

  bool get _canSubmit {
    final email = _emailController.text.trim();
    return (!widget.requiresEmail ||
            RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) &&
        (!widget.requiresEmail || _selected.isNotEmpty);
  }

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  void _submit() {
    final email = _emailController.text.trim().toLowerCase();
    if (widget.requiresEmail &&
        !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch(email)) {
      return;
    }
    if (_selected.isEmpty && widget.requiresEmail) return;
    Navigator.of(context).pop(
      _EmployeeInput(email: email, permissions: Set.of(_selected)),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 480,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (widget.requiresEmail) ...[
                  TextField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'E-mail da conta existente',
                      helperText:
                          'A conta precisa existir e ter o e-mail confirmado. Não será enviado um convite por e-mail.',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                const Text('Selecione as permissões explicitamente.'),
                const SizedBox(height: 4),
                for (final entry in widget.permissionLabels.entries)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(entry.value),
                    value: _selected.contains(entry.key),
                    onChanged: (selected) => setState(() {
                      if (selected == true) {
                        _selected.add(entry.key);
                      } else {
                        _selected.remove(entry.key);
                      }
                    }),
                  ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: _canSubmit ? _submit : null,
            child: Text(widget.actionLabel),
          ),
        ],
      );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.message,
    this.icon = Icons.info_outline,
    this.action,
  });

  final String message;
  final IconData icon;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48),
              const SizedBox(height: 12),
              Text(message, textAlign: TextAlign.center),
              if (action != null) ...[
                const SizedBox(height: 16),
                action!,
              ],
            ],
          ),
        ),
      );
}

StorePermission? _permissionFromName(String name) {
  for (final permission in StorePermission.values) {
    if (permission.name == name) return permission;
  }
  return null;
}

String _statusLabel(String status) => switch (status) {
      'active' => 'Ativo',
      'provisioning' => 'Configurando acesso',
      'provisioning_failed' => 'Configuração incompleta',
      'revoking' => 'Revogando acesso',
      'revoked' => 'Revogado',
      _ => 'Estado desconhecido',
    };

String _functionError(FirebaseFunctionsException error) => switch (error.code) {
      'unauthenticated' => 'Entre novamente na conta do proprietário.',
      'permission-denied' =>
        'Somente o proprietário autorizado pode administrar esta loja.',
      'failed-precondition' => error.message ??
          'A conta ou a loja ainda não está pronta para esta operação.',
      'not-found' => error.message != null &&
              (error.message!.contains('conta') ||
                  error.message!.contains('Funcionário'))
          ? error.message!
          : 'As funções de funcionários ainda não estão implantadas ou disponíveis.',
      'already-exists' =>
        error.message ?? 'Esta conta já possui um vínculo de acesso.',
      'unavailable' =>
        'As funções de funcionários ainda não estão implantadas ou disponíveis.',
      _ => error.message ??
          'Não foi possível concluir a operação (${error.code}).',
    };
