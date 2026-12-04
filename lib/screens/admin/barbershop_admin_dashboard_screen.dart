import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../models/barber_appointment.dart';
import '../../models/barber_professional.dart';
import '../../models/barber_service.dart';
import '../../models/store_access.dart';
import '../../services/barbershop_admin_service.dart';
import 'widgets/agendamento_card.dart';

/// Painel Administrativo da Barbearia: Agenda, Serviços, Profissionais,
/// Bloqueios, Equipe (Permissões Granulares) e Histórico de Auditoria.
class BarbershopAdminDashboardScreen extends StatefulWidget {
  const BarbershopAdminDashboardScreen({
    super.key,
    this.access,
    this.adminService,
  });

  final StoreAccess? access;
  final BarbershopAdminService? adminService;

  @override
  State<BarbershopAdminDashboardScreen> createState() =>
      _BarbershopAdminDashboardScreenState();
}

class _BarbershopAdminDashboardScreenState
    extends State<BarbershopAdminDashboardScreen>
    with SingleTickerProviderStateMixin {
  late final BarbershopAdminService _adminService;
  late TabController _tabController;

  StoreAccess get _access => widget.access ?? StoreAccess.owner;

  // Estado da Agenda
  List<BarberAppointment> _appointments = [];
  bool _loadingAppointments = true;
  DateTime _selectedDate = DateTime.now();
  String _selectedProfessionalFilter = 'all';

  // Estado dos Serviços
  List<BarberService> _services = [];
  bool _loadingServices = true;

  // Estado dos Profissionais
  List<BarberProfessional> _professionals = [];
  bool _loadingProfessionals = true;

  // Estado dos Bloqueios
  List<BarberBlockedSlot> _blockedSlots = [];
  bool _loadingBlockedSlots = true;
  late final TextEditingController _blockDateCtrl;
  final TextEditingController _blockTimeCtrl =
      TextEditingController(text: '12:00');
  final TextEditingController _blockDurationCtrl =
      TextEditingController(text: '30');
  final TextEditingController _blockReasonCtrl =
      TextEditingController(text: 'Almoço / Intervalo');
  String? _blockProfId;

  // Estado de Funcionários e Auditoria
  List<BarberEmployeeRecord> _employees = [];
  List<Map<String, dynamic>> _auditLogs = [];
  bool _loadingTeamAndAudit = true;

  // Estado do Dashboard de Métricas (dados reais consolidados do Firestore)
  BarberDashboardMetrics _dashboardMetrics = BarberDashboardMetrics.empty;
  bool _loadingMetrics = true;

  @override
  void initState() {
    super.initState();
    _adminService = widget.adminService ?? BarbershopAdminService();
    _blockDateCtrl = TextEditingController(
      text:
          '${_selectedDate.year.toString().padLeft(4, '0')}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}',
    );
    _tabController = TabController(length: 5, vsync: this);
    // Mantém a barra inferior sincronizada quando o usuário desliza entre abas.
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
    _loadAll();
  }

  @override
  void dispose() {
    _tabController.dispose();
    _blockDateCtrl.dispose();
    _blockTimeCtrl.dispose();
    _blockDurationCtrl.dispose();
    _blockReasonCtrl.dispose();
    super.dispose();
  }

  String _friendlyAdminError(
    Object error, {
    required String fallback,
    required String tag,
  }) {
    if (kDebugMode) {
      debugPrint('[AdminDashboard] $tag: $error');
    }
    if (error is ArgumentError && error.message != null) {
      return error.message.toString();
    }
    return fallback;
  }

  Future<void> _loadAll() async {
    await Future.wait([
      _loadServices(),
      _loadProfessionals(),
      _loadAppointments(),
      _loadMetrics(),
      _loadBlockedSlots(),
      _loadTeamAndAudit(),
    ]);
  }

  Future<void> _loadMetrics() async {
    if (!_access.allows(StorePermission.viewAppointments) &&
        !_access.allows(StorePermission.manageAppointments) &&
        !_access.allows(StorePermission.viewPayments)) {
      if (mounted) {
        setState(() {
          _dashboardMetrics = BarberDashboardMetrics.empty;
          _loadingMetrics = false;
        });
      }
      return;
    }

    if (mounted) setState(() => _loadingMetrics = true);
    try {
      final metrics = await _adminService.getDashboardMetrics();
      if (!mounted) return;
      setState(() {
        _dashboardMetrics = metrics;
        _loadingMetrics = false;
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AdminDashboard] Erro ao carregar métricas: $e');
      }
      if (!mounted) return;
      setState(() => _loadingMetrics = false);
    }
  }

  Future<void> _loadAppointments() async {
    if (!_access.allows(StorePermission.viewAppointments) &&
        !_access.allows(StorePermission.manageAppointments) &&
        !_access.allows(StorePermission.viewPayments)) {
      if (mounted) {
        setState(() {
          _appointments = [];
          _loadingAppointments = false;
        });
      }
      return;
    }

    setState(() => _loadingAppointments = true);
    final dateString =
        '${_selectedDate.year.toString().padLeft(4, '0')}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}';

    try {
      final list = await _adminService.getAppointmentsByDate(
        dateString,
        professionalId: _selectedProfessionalFilter,
      );
      final sorted = [...list]
        ..sort((a, b) => a.timeSlot.compareTo(b.timeSlot));
      if (!mounted) return;
      setState(() {
        _appointments = sorted;
        _loadingAppointments = false;
      });
    } catch (e) {
      final msg = _friendlyAdminError(
        e,
        tag: 'Erro ao carregar agenda',
        fallback: 'Não foi possível carregar a agenda. Tente novamente.',
      );
      if (!mounted) return;
      setState(() {
        _appointments = [];
        _loadingAppointments = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _loadServices() async {
    setState(() => _loadingServices = true);
    try {
      final list = await _adminService.getAllServices();
      if (!mounted) return;
      setState(() {
        _services = list;
        _loadingServices = false;
      });
    } catch (e) {
      final msg = _friendlyAdminError(
        e,
        tag: 'Erro ao carregar serviços',
        fallback: 'Não foi possível carregar os serviços. Tente novamente.',
      );
      if (!mounted) return;
      setState(() {
        _services = [];
        _loadingServices = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _loadProfessionals() async {
    setState(() => _loadingProfessionals = true);
    try {
      final list = await _adminService.getAllProfessionals();
      if (!mounted) return;
      setState(() {
        _professionals = list;
        _loadingProfessionals = false;
      });
    } catch (e) {
      final msg = _friendlyAdminError(
        e,
        tag: 'Erro ao carregar profissionais',
        fallback:
            'Não foi possível carregar os profissionais. Tente novamente.',
      );
      if (!mounted) return;
      setState(() {
        _professionals = [];
        _loadingProfessionals = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _loadBlockedSlots() async {
    if (!_access.allows(StorePermission.manageBlockedSlots) &&
        !_access.allows(StorePermission.viewAppointments)) {
      if (mounted) {
        setState(() {
          _blockedSlots = [];
          _loadingBlockedSlots = false;
        });
      }
      return;
    }
    setState(() => _loadingBlockedSlots = true);
    try {
      final list = await _adminService.getBlockedSlots();
      if (!mounted) return;
      setState(() {
        _blockedSlots = list;
        _loadingBlockedSlots = false;
      });
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AdminDashboard] Erro ao carregar bloqueios: $e');
      }
      if (!mounted) return;
      setState(() {
        _blockedSlots = [];
        _loadingBlockedSlots = false;
      });
    }
  }

  Future<void> _loadTeamAndAudit() async {
    setState(() => _loadingTeamAndAudit = true);
    var emps = <BarberEmployeeRecord>[];
    var logs = <Map<String, dynamic>>[];

    if (_access.allows(StorePermission.manageEmployees)) {
      try {
        emps = await _adminService.listEmployees();
      } catch (e) {
        if (kDebugMode) {
          debugPrint('[AdminDashboard] Erro ao listar funcionários: $e');
        }
      }
    }

    try {
      logs = await _adminService.getAuditLogs(limit: 30);
    } catch (e) {
      if (kDebugMode) {
        debugPrint('[AdminDashboard] Erro ao listar logs de auditoria: $e');
      }
    }

    if (!mounted) return;
    setState(() {
      _employees = emps;
      _auditLogs = logs;
      _loadingTeamAndAudit = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      appBar: AppBar(
        title: Text(
          _access.isOwner ? 'Painel do Barbeiro' : 'Painel da Equipe',
        ),
        backgroundColor: Colors.black,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: _loadAll,
            tooltip: 'Atualizar dados',
          ),
          IconButton(
            icon: const Icon(Icons.logout),
            onPressed: () => FirebaseAuth.instance.signOut(),
            tooltip: 'Sair da conta',
          ),
        ],
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildAgendaTab(),
          _buildServicesTab(),
          _buildProfessionalsTab(),
          _buildTimeBlocksTab(),
          _buildTeamAndAuditTab(),
        ],
      ),
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _tabController.index,
        onTap: (index) => _tabController.animateTo(index),
        type: BottomNavigationBarType.fixed,
        backgroundColor: Colors.black,
        selectedItemColor: const Color(0xFFD4AF37),
        unselectedItemColor: Colors.white60,
        selectedFontSize: 12,
        unselectedFontSize: 11,
        items: const [
          BottomNavigationBarItem(
            icon: Icon(Icons.calendar_month),
            label: 'Agenda',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.cut),
            label: 'Serviços',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.people),
            label: 'Profissionais',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.block),
            label: 'Bloqueios',
          ),
          BottomNavigationBarItem(
            icon: Icon(Icons.admin_panel_settings),
            label: 'Equipe',
          ),
        ],
      ),
    );
  }

  // ==================== DASHBOARD DE MÉTRICAS & RESUMO ====================
  static String _formatBrl(double value) =>
      'R\$ ${value.toStringAsFixed(2).replaceAll('.', ',')}';

  Widget _buildAgendaSummary() {
    // Totais da data selecionada
    final activeDay = _appointments.where((a) => !a.isCanceled).toList();
    final dayCount = activeDay.length;
    final dayValue =
        activeDay.fold<double>(0.0, (sum, a) => sum + a.servicePrice);

    Widget metricCard({
      required String title,
      required String primaryValue,
      required String subtitle,
      required IconData icon,
    }) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 12),
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: const Color(0xFFD4AF37).withOpacity(0.5),
            ),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFFD4AF37).withOpacity(0.15),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 22,
                  color: const Color(0xFFD4AF37),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: const TextStyle(
                        color: Colors.white60,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _loadingMetrics ? '...' : primaryValue,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 18,
                        ),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                        color: Color(0xFFD4AF37),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        children: [
          metricCard(
            title: 'Total de Agendamentos',
            primaryValue: '${_dashboardMetrics.totalAppointments}',
            subtitle: 'Dia selecionado: $dayCount',
            icon: Icons.event_available,
          ),
          const SizedBox(width: 10),
          metricCard(
            title: 'Faturamento Acumulado',
            primaryValue: _formatBrl(_dashboardMetrics.totalRevenue),
            subtitle: 'Dia: ${_formatBrl(dayValue)}',
            icon: Icons.attach_money,
          ),
        ],
      ),
    );
  }

  // ==================== ABA 1: AGENDA ====================
  Widget _buildAgendaTab() {
    if (!_access.allows(StorePermission.viewAppointments) &&
        !_access.allows(StorePermission.manageAppointments) &&
        !_access.allows(StorePermission.viewPayments)) {
      return const Center(
        child: Text(
          'Sua conta não possui permissão para visualizar a agenda.',
          style: TextStyle(color: Colors.white54),
        ),
      );
    }

    return Column(
      children: [
        // Seletor de Data e Filtro por Profissional
        Container(
          color: const Color(0xFF1E1E1E),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  IconButton(
                    icon: const Icon(Icons.chevron_left, color: Colors.white),
                    onPressed: () {
                      setState(() => _selectedDate =
                          _selectedDate.subtract(const Duration(days: 1)));
                      _loadAppointments();
                    },
                  ),
                  GestureDetector(
                    onTap: () async {
                      final picked = await showDatePicker(
                        context: context,
                        initialDate: _selectedDate,
                        firstDate:
                            DateTime.now().subtract(const Duration(days: 365)),
                        lastDate:
                            DateTime.now().add(const Duration(days: 365)),
                      );
                      if (picked != null) {
                        setState(() => _selectedDate = picked);
                        _loadAppointments();
                      }
                    },
                    child: Row(
                      children: [
                        const Icon(Icons.calendar_today,
                            color: Color(0xFFD4AF37), size: 18),
                        const SizedBox(width: 8),
                        Text(
                          '${_selectedDate.day.toString().padLeft(2, '0')}/${_selectedDate.month.toString().padLeft(2, '0')}/${_selectedDate.year}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.chevron_right, color: Colors.white),
                    onPressed: () {
                      setState(() => _selectedDate =
                          _selectedDate.add(const Duration(days: 1)));
                      _loadAppointments();
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    ChoiceChip(
                      label: const Text('Todos os Profissionais'),
                      selected: _selectedProfessionalFilter == 'all',
                      selectedColor: const Color(0xFFD4AF37),
                      labelStyle: TextStyle(
                        color: _selectedProfessionalFilter == 'all'
                            ? Colors.black
                            : Colors.white,
                        fontSize: 12,
                      ),
                      onSelected: (_) {
                        setState(() => _selectedProfessionalFilter = 'all');
                        _loadAppointments();
                      },
                    ),
                    const SizedBox(width: 8),
                    ..._professionals.map((prof) {
                      final selected = _selectedProfessionalFilter == prof.id;
                      return Padding(
                        padding: const EdgeInsets.only(right: 8),
                        child: ChoiceChip(
                          label: Text(prof.displayName),
                          selected: selected,
                          selectedColor: const Color(0xFFD4AF37),
                          labelStyle: TextStyle(
                            color: selected ? Colors.black : Colors.white,
                            fontSize: 12,
                          ),
                          onSelected: (_) {
                            setState(
                              () => _selectedProfessionalFilter = prof.id,
                            );
                            _loadAppointments();
                          },
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Resumo financeiro do dia/filtro
        if (!_loadingAppointments) _buildAgendaSummary(),

        // Lista de Agendamentos do dia
        Expanded(
          child: _loadingAppointments
              ? const Center(
                  child: CircularProgressIndicator(color: Color(0xFFD4AF37)),
                )
              : _appointments.isEmpty
                  ? Center(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.event_busy,
                              size: 48, color: Colors.grey.shade600),
                          const SizedBox(height: 12),
                          const Text(
                            'Nenhum agendamento para este filtro.',
                            style: TextStyle(color: Colors.white54),
                          ),
                        ],
                      ),
                    )
                  : ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: _appointments.length,
                      itemBuilder: (context, index) {
                        final appt = _appointments[index];
                        return AgendamentoCard(appointment: appt);
                      },
                    ),
        ),
      ],
    );
  }

  // ==================== ABA 2: SERVIÇOS ====================
  Widget _buildServicesTab() {
    final canManageServices = _access.allows(StorePermission.manageServices);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canManageServices
          ? FloatingActionButton(
              backgroundColor: const Color(0xFFD4AF37),
              foregroundColor: Colors.black,
              onPressed: () => _showServiceDialog(),
              child: const Icon(Icons.add),
            )
          : null,
      body: _loadingServices
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFD4AF37)),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _services.length,
              itemBuilder: (itemContext, index) {
                final svc = _services[index];
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFFD4AF37).withOpacity(0.15),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(Icons.cut,
                            color: Color(0xFFD4AF37), size: 20),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              svc.name,
                              style: TextStyle(
                                color: svc.isActive
                                    ? Colors.white
                                    : Colors.white54,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                            Text(
                              '${svc.formattedDuration} • ${svc.formattedPrice}${svc.isActive ? '' : ' • Inativo'}',
                              style: const TextStyle(
                                color: Color(0xFFD4AF37),
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (canManageServices) ...[
                        Switch(
                          value: svc.isActive,
                          activeColor: const Color(0xFFD4AF37),
                          onChanged: (value) async {
                            try {
                              await _adminService.setServiceActive(svc, value);
                              await _loadServices();
                            } catch (e) {
                              final msg = _friendlyAdminError(
                                e,
                                tag: 'Erro ao atualizar serviço',
                                fallback:
                                    'Não foi possível atualizar o serviço. Tente novamente.',
                              );
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(msg),
                                  backgroundColor: Colors.red.shade700,
                                ),
                              );
                            }
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit,
                              color: Colors.white60, size: 20),
                          onPressed: () => _showServiceDialog(svc),
                          tooltip: 'Editar Serviço',
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.redAccent, size: 20),
                          onPressed: () => _confirmDeleteService(svc),
                          tooltip: 'Excluir ou Desativar Serviço',
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Future<void> _confirmDeleteService(BarberService service) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          'Remover Serviço',
          style: TextStyle(color: Color(0xFFD4AF37)),
        ),
        content: Text(
          'Deseja remover o serviço "${service.name}"?\n\n'
          'Se este serviço já possuir agendamentos vinculados no histórico, ele será apenas DESATIVADO automaticamente para preservar a integridade dos registros.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final result = await _adminService.deleteOrDeactivateService(service);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor:
              result.deletedPermanently ? Colors.green : Colors.orange.shade800,
        ),
      );
      await _loadServices();
      await _loadTeamAndAudit();
    } catch (e) {
      final msg = _friendlyAdminError(
        e,
        tag: 'Erro ao remover serviço',
        fallback: 'Não foi possível remover o serviço. Tente novamente.',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  void _showServiceDialog([BarberService? service]) {
    final nameCtrl = TextEditingController(text: service?.name);
    final descCtrl = TextEditingController(text: service?.description);
    final priceCtrl = TextEditingController(
      text: (service?.price ?? 50.0).toStringAsFixed(2).replaceAll('.', ','),
    );
    final durationCtrl =
        TextEditingController(text: service?.durationMinutes.toString() ?? '30');

    showDialog<void>(
      context: context,
      builder: (ctx) => _AdminDialogControllerOwner(
        controllers: [nameCtrl, descCtrl, priceCtrl, durationCtrl],
        child: AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: Text(
            service == null ? 'Novo Serviço' : 'Editar Serviço',
            style: const TextStyle(color: Colors.white),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nome do Serviço',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Descrição',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: priceCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Preço (R\$)',
                    hintText: 'Ex.: 45,90',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: durationCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Duração (minutos)',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD4AF37),
                foregroundColor: Colors.black,
              ),
              onPressed: () async {
                final parsedPrice = BarberService.parsePrice(priceCtrl.text);
                if (parsedPrice == null || parsedPrice <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text(
                        'Preço inválido. Use o formato 45,90 ou 45.90.',
                      ),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
                  return;
                }
                final newSvc = BarberService(
                  id: service?.id ??
                      DateTime.now().millisecondsSinceEpoch.toString(),
                  name: nameCtrl.text.trim(),
                  description: descCtrl.text.trim(),
                  price: parsedPrice,
                  durationMinutes: int.tryParse(durationCtrl.text) ?? 30,
                  isActive: service?.isActive ?? true,
                );
                try {
                  await _adminService.saveService(newSvc);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadServices();
                  await _loadTeamAndAudit();
                } catch (e) {
                  final msg = _friendlyAdminError(
                    e,
                    tag: 'Erro ao salvar serviço',
                    fallback:
                        'Não foi possível salvar o serviço. Verifique os dados e tente novamente.',
                  );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(msg),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
                }
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
  }

  // ==================== ABA 3: PROFISSIONAIS ====================
  String _formatWorkDaysSummary(List<int> days) {
    const names = {
      1: 'Seg',
      2: 'Ter',
      3: 'Qua',
      4: 'Qui',
      5: 'Sex',
      6: 'Sáb',
      7: 'Dom',
    };
    final sorted = [...days]..sort();
    return sorted.map((d) => names[d] ?? '$d').join(', ');
  }

  Widget _buildProfessionalsTab() {
    final canManageProfs =
        _access.allows(StorePermission.manageProfessionals);

    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canManageProfs
          ? FloatingActionButton(
              backgroundColor: const Color(0xFFD4AF37),
              foregroundColor: Colors.black,
              onPressed: () => _showProfessionalDialog(),
              child: const Icon(Icons.add),
            )
          : null,
      body: _loadingProfessionals
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFD4AF37)),
            )
          : ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: _professionals.length,
              itemBuilder: (itemContext, index) {
                final prof = _professionals[index];
                return Container(
                  margin: const EdgeInsets.only(bottom: 12),
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white10),
                  ),
                  child: Row(
                    children: [
                      CircleAvatar(
                        backgroundColor: const Color(0xFFD4AF37),
                        radius: 22,
                        child: Text(
                          prof.name.isNotEmpty ? prof.name[0] : 'B',
                          style: const TextStyle(
                            color: Colors.black,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              prof.displayName,
                              style: TextStyle(
                                color: prof.isActive
                                    ? Colors.white
                                    : Colors.white54,
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Expediente: ${prof.workStartHour} às ${prof.workEndHour}'
                              '${prof.lunchStartHour.isNotEmpty && prof.lunchEndHour.isNotEmpty ? ' (Almoço ${prof.lunchStartHour}-${prof.lunchEndHour})' : ''}'
                              '${prof.isActive ? '' : ' • Inativo'}',
                              style: const TextStyle(
                                color: Colors.grey,
                                fontSize: 12,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Dias: ${_formatWorkDaysSummary(prof.workDays)}',
                              style: const TextStyle(
                                color: Color(0xFFD4AF37),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (canManageProfs) ...[
                        Switch(
                          value: prof.isActive,
                          activeColor: const Color(0xFFD4AF37),
                          onChanged: (value) async {
                            try {
                              await _adminService.setProfessionalActive(
                                prof,
                                value,
                              );
                              await _loadProfessionals();
                            } catch (e) {
                              final msg = _friendlyAdminError(
                                e,
                                tag: 'Erro ao atualizar profissional',
                                fallback:
                                    'Não foi possível atualizar o profissional. Tente novamente.',
                              );
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(msg),
                                  backgroundColor: Colors.red.shade700,
                                ),
                              );
                            }
                          },
                        ),
                        IconButton(
                          icon: const Icon(Icons.edit,
                              color: Colors.white60, size: 20),
                          onPressed: () => _showProfessionalDialog(prof),
                          tooltip: 'Editar Profissional e Horários',
                        ),
                        IconButton(
                          icon: const Icon(Icons.delete_outline,
                              color: Colors.redAccent, size: 20),
                          onPressed: () => _confirmDeleteProfessional(prof),
                          tooltip: 'Excluir ou Desativar Profissional',
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
    );
  }

  Future<void> _confirmDeleteProfessional(
    BarberProfessional professional,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          'Remover Profissional',
          style: TextStyle(color: Color(0xFFD4AF37)),
        ),
        content: Text(
          'Deseja remover o profissional "${professional.displayName}"?\n\n'
          'Se este profissional já possuir agendamentos vinculados no histórico, ele será apenas DESATIVADO automaticamente para preservar os registros.',
          style: const TextStyle(color: Colors.white70, fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      final result =
          await _adminService.deleteOrDeactivateProfessional(professional);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(result.message),
          backgroundColor:
              result.deletedPermanently ? Colors.green : Colors.orange.shade800,
        ),
      );
      await _loadProfessionals();
      await _loadTeamAndAudit();
    } catch (e) {
      final msg = _friendlyAdminError(
        e,
        tag: 'Erro ao remover profissional',
        fallback: 'Não foi possível remover o profissional. Tente novamente.',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(msg),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  void _showProfessionalDialog([BarberProfessional? professional]) {
    final nameCtrl = TextEditingController(text: professional?.name);
    final nicknameCtrl = TextEditingController(text: professional?.nickname);
    final specialtyCtrl = TextEditingController(
      text: professional != null && professional.specialties.isNotEmpty
          ? professional.specialties.join(', ')
          : 'Barbeiro',
    );
    final startCtrl = TextEditingController(
      text: professional?.workStartHour ?? '09:00',
    );
    final endCtrl = TextEditingController(
      text: professional?.workEndHour ?? '19:00',
    );
    final lunchStartCtrl = TextEditingController(
      text: professional?.lunchStartHour ?? '12:00',
    );
    final lunchEndCtrl = TextEditingController(
      text: professional?.lunchEndHour ?? '13:00',
    );
    final selectedDays = <int>{
      ...(professional?.workDays ?? const [1, 2, 3, 4, 5, 6]),
    };

    const weekDayLabels = <int, String>{
      1: 'Seg',
      2: 'Ter',
      3: 'Qua',
      4: 'Qui',
      5: 'Sex',
      6: 'Sáb',
      7: 'Dom',
    };

    showDialog<void>(
      context: context,
      builder: (ctx) => _AdminDialogControllerOwner(
        controllers: [
          nameCtrl,
          nicknameCtrl,
          specialtyCtrl,
          startCtrl,
          endCtrl,
          lunchStartCtrl,
          lunchEndCtrl,
        ],
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: Text(
            professional == null ? 'Novo Profissional' : 'Editar Profissional',
            style: const TextStyle(color: Colors.white),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nome do Profissional',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: nicknameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Apelido (opcional)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: specialtyCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Especialidades (separadas por vírgula)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 14),
                const Text(
                  'Dias de Trabalho:',
                  style: TextStyle(
                    color: Color(0xFFD4AF37),
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: weekDayLabels.entries.map((entry) {
                    final isSelected = selectedDays.contains(entry.key);
                    return FilterChip(
                      label: Text(entry.value),
                      selected: isSelected,
                      selectedColor: const Color(0xFFD4AF37),
                      checkmarkColor: Colors.black,
                      labelStyle: TextStyle(
                        color: isSelected ? Colors.black : Colors.white,
                        fontSize: 12,
                      ),
                      onSelected: (val) {
                        setDialogState(() {
                          if (val) {
                            selectedDays.add(entry.key);
                          } else if (selectedDays.length > 1) {
                            selectedDays.remove(entry.key);
                          }
                        });
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: startCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Início (HH:mm)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: endCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Fim (HH:mm)',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: lunchStartCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Início Almoço',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TextField(
                        controller: lunchEndCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Fim Almoço',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD4AF37),
                foregroundColor: Colors.black,
              ),
              onPressed: () async {
                final specialtiesList = specialtyCtrl.text
                    .split(',')
                    .map((s) => s.trim())
                    .where((s) => s.isNotEmpty)
                    .toList();
                final sortedDays = selectedDays.toList()..sort();
                final newProf = BarberProfessional(
                  id: professional?.id ??
                      DateTime.now().millisecondsSinceEpoch.toString(),
                  name: nameCtrl.text.trim(),
                  nickname: nicknameCtrl.text.trim().isEmpty
                      ? null
                      : nicknameCtrl.text.trim(),
                  photoUrl: professional?.photoUrl,
                  phone: professional?.phone,
                  bio: professional?.bio,
                  specialties: specialtiesList.isEmpty
                      ? const ['Barbeiro']
                      : specialtiesList,
                  workStartHour: startCtrl.text.trim(),
                  workEndHour: endCtrl.text.trim(),
                  lunchStartHour: lunchStartCtrl.text.trim().isEmpty
                      ? '12:00'
                      : lunchStartCtrl.text.trim(),
                  lunchEndHour: lunchEndCtrl.text.trim().isEmpty
                      ? '13:00'
                      : lunchEndCtrl.text.trim(),
                  workDays: sortedDays,
                  isActive: professional?.isActive ?? true,
                );
                try {
                  await _adminService.saveProfessional(newProf);
                  if (!ctx.mounted) return;
                  Navigator.pop(ctx);
                  await _loadProfessionals();
                  await _loadTeamAndAudit();
                } catch (e) {
                  final msg = _friendlyAdminError(
                    e,
                    tag: 'Erro ao salvar profissional',
                    fallback:
                        'Não foi possível salvar o profissional. Verifique os dados e tente novamente.',
                  );
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(msg),
                      backgroundColor: Colors.red.shade700,
                    ),
                  );
                }
              },
              child: const Text('Salvar'),
            ),
          ],
        ),
        ),
      ),
    );
  }

  // ==================== ABA 4: BLOQUEIOS DE HORÁRIOS ====================
  Widget _buildTimeBlocksTab() {
    final canManageBlocks = _access.allows(StorePermission.manageBlockedSlots);
    final effectiveProfId = _blockProfId != null &&
            _professionals.any((p) => p.id == _blockProfId)
        ? _blockProfId
        : null;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 550),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (canManageBlocks)
                StatefulBuilder(
                  builder: (ctx, setFormState) => Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Bloquear Horário na Agenda',
                          style: TextStyle(
                            color: Color(0xFFD4AF37),
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Impeça que novos agendamentos sejam feitos em horários de intervalo, folga ou imprevistos.',
                          style:
                              TextStyle(color: Colors.white60, fontSize: 13),
                        ),
                        const Divider(color: Colors.white12, height: 24),
                        TextField(
                          controller: _blockDateCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Data (AAAA-MM-DD)',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _blockTimeCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Horário (HH:mm)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: _blockDurationCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Duração (min)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String?>(
                          value: effectiveProfId,
                          dropdownColor: const Color(0xFF262626),
                          decoration: const InputDecoration(
                            labelText: 'Profissional afetado',
                            border: OutlineInputBorder(),
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Toda a Barbearia (Todos)'),
                            ),
                            ..._professionals.map(
                              (p) => DropdownMenuItem<String?>(
                                value: p.id,
                                child: Text(p.displayName),
                              ),
                            ),
                          ],
                          onChanged: (val) =>
                              setFormState(() => _blockProfId = val),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _blockReasonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Motivo do Bloqueio',
                            border: OutlineInputBorder(),
                          ),
                        ),
                        const SizedBox(height: 20),
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Colors.red.shade700,
                              foregroundColor: Colors.white,
                              padding:
                                  const EdgeInsets.symmetric(vertical: 14),
                            ),
                            icon: const Icon(Icons.block),
                            label:
                                const Text('Confirmar Bloqueio de Horário'),
                            onPressed: () async {
                              final parsedDuration =
                                  int.tryParse(_blockDurationCtrl.text.trim()) ??
                                      0;
                              try {
                                await _adminService.blockTimeSlot(
                                  date: _blockDateCtrl.text.trim(),
                                  timeSlot: _blockTimeCtrl.text.trim(),
                                  durationMinutes: parsedDuration,
                                  reason: _blockReasonCtrl.text.trim(),
                                  professionalId: _blockProfId,
                                );
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Horário bloqueado com sucesso!',
                                    ),
                                    backgroundColor: Colors.green,
                                  ),
                                );
                                await _loadBlockedSlots();
                                await _loadTeamAndAudit();
                              } catch (e) {
                                final msg = _friendlyAdminError(
                                  e,
                                  tag: 'Erro ao bloquear horário',
                                  fallback:
                                      'Não foi possível bloquear o horário. Verifique os dados e tente novamente.',
                                );
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(msg),
                                    backgroundColor: Colors.red.shade700,
                                  ),
                                );
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              const Text(
                'Horários Bloqueados Ativos',
                style: TextStyle(
                  color: Color(0xFFD4AF37),
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              if (_loadingBlockedSlots)
                const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: CircularProgressIndicator(color: Color(0xFFD4AF37)),
                  ),
                )
              else if (_blockedSlots.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Nenhum bloqueio cadastrado no momento.',
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              else
                ..._blockedSlots.map((slot) {
                  final profName = slot.professionalId == null
                      ? 'Toda a Barbearia'
                      : _professionals
                              .where((p) => p.id == slot.professionalId)
                              .map((p) => p.displayName)
                              .firstOrNull ??
                          slot.professionalId!;
                  return Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.block,
                          color: Colors.redAccent,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${slot.formattedDateDisplay} às ${slot.timeSlot} (${slot.durationMinutes} min)',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 14,
                                ),
                              ),
                              Text(
                                '$profName • ${slot.reason}',
                                style: const TextStyle(
                                  color: Colors.white60,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (canManageBlocks)
                          IconButton(
                            icon: const Icon(
                              Icons.delete_outline,
                              color: Colors.redAccent,
                            ),
                            tooltip: 'Remover Bloqueio (Desbloquear)',
                            onPressed: () async {
                              try {
                                await _adminService.deleteBlockedSlot(slot.id);
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Horário desbloqueado com sucesso!',
                                    ),
                                    backgroundColor: Colors.green,
                                  ),
                                );
                                await _loadBlockedSlots();
                                await _loadTeamAndAudit();
                              } catch (e) {
                                final msg = _friendlyAdminError(
                                  e,
                                  tag: 'Erro ao remover bloqueio',
                                  fallback:
                                      'Não foi possível remover o bloqueio. Tente novamente.',
                                );
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(msg),
                                    backgroundColor: Colors.red.shade700,
                                  ),
                                );
                              }
                            },
                          ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  // ==================== ABA 5: EQUIPE & AUDITORIA ====================
  Widget _buildTeamAndAuditTab() {
    final canManageEmployees =
        _access.allows(StorePermission.manageEmployees);

    if (_loadingTeamAndAudit) {
      return const Center(
        child: CircularProgressIndicator(color: Color(0xFFD4AF37)),
      );
    }

    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (canManageEmployees) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Funcionários & Permissões',
                      style: TextStyle(
                        color: Color(0xFFD4AF37),
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFFD4AF37),
                        foregroundColor: Colors.black,
                      ),
                      onPressed: () => _showEmployeeDialog(),
                      icon: const Icon(Icons.person_add, size: 18),
                      label: const Text('Adicionar'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (_employees.isEmpty)
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Text(
                      'Nenhum funcionário cadastrado.',
                      style: TextStyle(color: Colors.white54),
                    ),
                  )
                else
                  ..._employees.map((emp) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E1E1E),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: Colors.white10),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            emp.isActive
                                ? Icons.verified_user
                                : Icons.person_off,
                            color: emp.isActive
                                ? const Color(0xFFD4AF37)
                                : Colors.redAccent,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${emp.name} (${emp.email})',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 14,
                                  ),
                                ),
                                Text(
                                  emp.isActive
                                      ? 'Permissões: ${emp.permissions.join(', ')}'
                                      : 'Acesso Revogado',
                                  style: const TextStyle(
                                    color: Colors.white60,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(
                              Icons.edit,
                              color: Colors.white60,
                              size: 20,
                            ),
                            onPressed: () => _showEmployeeDialog(emp),
                            tooltip: 'Editar Permissões',
                          ),
                          if (emp.isActive)
                            IconButton(
                              icon: const Icon(
                                Icons.block,
                                color: Colors.redAccent,
                                size: 20,
                              ),
                              tooltip: 'Revogar Acesso',
                              onPressed: () async {
                                try {
                                  await _adminService.revokeEmployee(emp.uid);
                                  await _loadTeamAndAudit();
                                } catch (e) {
                                  final msg = _friendlyAdminError(
                                    e,
                                    tag: 'Erro ao revogar funcionário',
                                    fallback:
                                        'Não foi possível revogar o acesso do funcionário. Tente novamente.',
                                  );
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(msg),
                                      backgroundColor: Colors.red.shade700,
                                    ),
                                  );
                                }
                              },
                            ),
                        ],
                      ),
                    );
                  }),
                const SizedBox(height: 28),
              ],
              const Text(
                'Histórico de Alterações (Auditoria)',
                style: TextStyle(
                  color: Color(0xFFD4AF37),
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 10),
              if (_auditLogs.isEmpty)
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E1E),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Nenhuma alteração administrativa registrada ainda.',
                    style: TextStyle(color: Colors.white54),
                  ),
                )
              else
                ..._auditLogs.map((log) {
                  final action = log['action']?.toString() ?? '';
                  final target = log['targetId']?.toString() ?? '';
                  final createdAt = log['createdAt']?.toString() ?? '';
                  return Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFF1E1E1E),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.white10),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.receipt_long,
                          color: Color(0xFFD4AF37),
                          size: 18,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '$action • Alvo: $target',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              Text(
                                createdAt,
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  void _showEmployeeDialog([BarberEmployeeRecord? existing]) {
    final nameCtrl = TextEditingController(text: existing?.name);
    final emailCtrl = TextEditingController(text: existing?.email);
    final passwordCtrl = TextEditingController();
    final selectedPerms = <String>{
      ...(existing?.permissions ?? const ['viewAppointments']),
    };

    showDialog<void>(
      context: context,
      builder: (ctx) => _AdminDialogControllerOwner(
        controllers: [nameCtrl, emailCtrl, passwordCtrl],
        child: StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            backgroundColor: const Color(0xFF1E1E1E),
            title: Text(
              existing == null ? 'Novo Funcionário' : 'Permissões do Funcionário',
              style: const TextStyle(color: Color(0xFFD4AF37)),
            ),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Nome Completo',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: 'E-mail de Acesso',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (existing == null) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: passwordCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Senha Inicial (mín. 8 caracteres)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  const Text(
                    'Permissões na Barbearia:',
                    style: TextStyle(
                      color: Color(0xFFD4AF37),
                      fontWeight: FontWeight.bold,
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 6),
                  // Impede escalonamento de privilégios na UI: um gestor só pode delegar
                  // permissões que ele próprio possui (espelhando a validação do backend).
                  ...StorePermission.values
                      .where((p) => _access.allows(p))
                      .map((perm) {
                    final claimKey = StoreAccess.claimNameOf(perm);
                    final checked = selectedPerms.contains(claimKey);
                    return CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeColor: const Color(0xFFD4AF37),
                      checkColor: Colors.black,
                      title: Text(
                        StoreAccess.labelOf(perm),
                        style: const TextStyle(color: Colors.white, fontSize: 12),
                      ),
                      value: checked,
                      onChanged: (val) {
                        setDialogState(() {
                          if (val == true) {
                            selectedPerms.add(claimKey);
                          } else if (selectedPerms.length > 1) {
                            selectedPerms.remove(claimKey);
                          }
                        });
                      },
                    );
                  }),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancelar'),
              ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD4AF37),
                  foregroundColor: Colors.black,
                ),
                onPressed: () async {
                  try {
                    await _adminService.saveEmployee(
                      email: emailCtrl.text.trim(),
                      name: nameCtrl.text.trim(),
                      permissions: selectedPerms.toList(),
                      password: passwordCtrl.text.isEmpty
                          ? null
                          : passwordCtrl.text,
                    );
                    if (!ctx.mounted) return;
                    Navigator.pop(ctx);
                    await _loadTeamAndAudit();
                  } catch (e) {
                    final msg = _friendlyAdminError(
                      e,
                      tag: 'Erro ao salvar funcionário',
                      fallback:
                          'Não foi possível salvar os dados do funcionário. Tente novamente.',
                    );
                    if (!mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(msg),
                        backgroundColor: Colors.red.shade700,
                      ),
                    );
                  }
                },
                child: const Text('Salvar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdminDialogControllerOwner extends StatefulWidget {
  const _AdminDialogControllerOwner({
    required this.controllers,
    required this.child,
  });

  final List<TextEditingController> controllers;
  final Widget child;

  @override
  State<_AdminDialogControllerOwner> createState() =>
      _AdminDialogControllerOwnerState();
}

class _AdminDialogControllerOwnerState
    extends State<_AdminDialogControllerOwner> {
  @override
  void dispose() {
    for (final controller in widget.controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
