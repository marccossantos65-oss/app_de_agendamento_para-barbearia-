import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../models/barber_appointment.dart';
import '../../models/barber_professional.dart';
import '../../models/barber_service.dart';
import '../../models/store_access.dart';
import '../../services/barbershop_admin_service.dart';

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
    super.dispose();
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
      debugPrint('[AdminDashboard] Erro ao carregar métricas: $e');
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
      if (!mounted) return;
      setState(() {
        _appointments = list;
        _loadingAppointments = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _appointments = [];
        _loadingAppointments = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao carregar agenda: $e'),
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
      if (!mounted) return;
      setState(() {
        _services = [];
        _loadingServices = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao carregar serviços do Firestore: $e'),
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
      if (!mounted) return;
      setState(() {
        _professionals = [];
        _loadingProfessionals = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao carregar profissionais do Firestore: $e'),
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
        debugPrint('[AdminDashboard] Erro ao listar funcionários: $e');
      }
    }

    try {
      logs = await _adminService.getAuditLogs(limit: 30);
    } catch (e) {
      debugPrint('[AdminDashboard] Erro ao listar logs de auditoria: $e');
    }

    if (!mounted) return;
    setState(() {
      _employees = emps;
      _auditLogs = logs;
      _loadingTeamAndAudit = false;
    });
  }

  Future<void> _openWhatsAppClient(String phone, String clientName) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    final msg = Uri.encodeComponent(
      'Olá $clientName! Entro em contato referente ao seu agendamento na Barbearia.',
    );
    final url = Uri.parse('https://wa.me/$digits?text=$msg');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível abrir o WhatsApp: $digits')),
      );
    }
  }

  Future<void> _updateStatus(
    BarberAppointment appt,
    String newStatus, {
    String? paymentStatus,
    String? remainingPaymentStatus,
  }) async {
    try {
      await _adminService.updateAppointmentStatus(
        appointmentId: appt.id,
        newStatus: newStatus,
        paymentStatus: paymentStatus ?? (newStatus == 'confirmed' ? 'paid' : null),
        remainingPaymentStatus: remainingPaymentStatus ??
            (newStatus == 'completed' ? 'paid' : null),
      );
      await _loadAppointments();
      await _loadMetrics();
      await _loadTeamAndAudit();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao atualizar agendamento: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  Future<void> _confirmCancelAppointment(BarberAppointment appt) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          'Cancelar Agendamento',
          style: TextStyle(color: Color(0xFFD4AF37)),
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Deseja cancelar o agendamento de ${appt.clientName} (${appt.formattedDateDisplay} às ${appt.timeSlot})?',
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: reasonCtrl,
              decoration: const InputDecoration(
                labelText: 'Motivo do cancelamento',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Voltar'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade700,
              foregroundColor: Colors.white,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Confirmar Cancelamento'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await _adminService.cancelAppointmentAdmin(
        appointmentId: appt.id,
        reason: reasonCtrl.text.trim(),
      );
    } catch (_) {
      // Fallback para atualização direta autenticada caso o emulador de Functions não esteja respondendo
      await _adminService.updateAppointmentStatus(
        appointmentId: appt.id,
        newStatus: 'canceled',
        note: reasonCtrl.text.trim(),
      );
    }
    await _loadAppointments();
    await _loadMetrics();
    await _loadTeamAndAudit();
  }

  Future<void> _showRescheduleAppointmentDialog(BarberAppointment appt) async {
    final dateCtrl = TextEditingController(text: appt.date);
    final timeCtrl = TextEditingController(text: appt.timeSlot);
    String selectedProfId = appt.professionalId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          backgroundColor: const Color(0xFF1E1E1E),
          title: const Text(
            'Remarcar Agendamento',
            style: TextStyle(color: Color(0xFFD4AF37)),
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: dateCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nova Data (AAAA-MM-DD)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: timeCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Novo Horário (HH:mm)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                if (_professionals.isNotEmpty)
                  DropdownButtonFormField<String>(
                    value: _professionals.any((p) => p.id == selectedProfId)
                        ? selectedProfId
                        : _professionals.first.id,
                    dropdownColor: const Color(0xFF262626),
                    decoration: const InputDecoration(
                      labelText: 'Profissional',
                      border: OutlineInputBorder(),
                    ),
                    items: _professionals
                        .map(
                          (p) => DropdownMenuItem<String>(
                            value: p.id,
                            child: Text(p.displayName),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setDialogState(() => selectedProfId = val);
                      }
                    },
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFFD4AF37),
                foregroundColor: Colors.black,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Salvar Remarcação'),
            ),
          ],
        ),
      ),
    );

    if (confirmed != true || !mounted) return;

    try {
      await _adminService.rescheduleAppointmentAdmin(
        appointmentId: appt.id,
        newDate: dateCtrl.text.trim(),
        newTimeSlot: timeCtrl.text.trim(),
        newProfessionalId: selectedProfId,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Agendamento remarcado com sucesso!'),
          backgroundColor: Color(0xFF2E7D32),
        ),
      );
      await _loadAppointments();
      await _loadMetrics();
      await _loadTeamAndAudit();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível remarcar: $e'),
          backgroundColor: Colors.red.shade700,
        ),
      );
    }
  }

  void _showAppointmentHistoryDialog(BarberAppointment appt) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E1E),
        title: const Text(
          'Histórico da Reserva',
          style: TextStyle(color: Color(0xFFD4AF37)),
        ),
        content: SizedBox(
          width: 420,
          child: appt.history.isEmpty
              ? const Text(
                  'Nenhum evento detalhado registrado para esta reserva.',
                  style: TextStyle(color: Colors.white70),
                )
              : ListView.separated(
                  shrinkWrap: true,
                  itemCount: appt.history.length,
                  separatorBuilder: (_, __) =>
                      const Divider(color: Colors.white12),
                  itemBuilder: (_, idx) {
                    final item = appt.history[idx];
                    final action = item['action']?.toString() ?? 'evento';
                    final at = item['at']?.toString() ?? '';
                    final by = item['by']?.toString() ?? '';
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.history,
                        color: Color(0xFFD4AF37),
                        size: 18,
                      ),
                      title: Text(
                        action,
                        style: const TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      subtitle: Text(
                        '$at${by.isNotEmpty ? ' • por $by' : ''}',
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 11,
                        ),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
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
                        return _buildAppointmentCard(appt);
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildAppointmentCard(BarberAppointment appt) {
    Color statusColor;
    switch (appt.status) {
      case 'confirmed':
        statusColor = const Color(0xFF4CAF50);
        break;
      case 'completed':
        statusColor = Colors.blue;
        break;
      case 'canceled':
      case 'expired':
        statusColor = Colors.red;
        break;
      default:
        statusColor = const Color(0xFFD4AF37);
    }

    final canManageAppt = _access.allows(StorePermission.manageAppointments);
    final canViewPayments = _access.allows(StorePermission.viewPayments);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: statusColor.withOpacity(0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: const Color(0xFFD4AF37).withOpacity(0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        appt.timeSlot,
                        style: const TextStyle(
                          color: Color(0xFFD4AF37),
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        appt.clientName,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: statusColor.withOpacity(0.2),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: statusColor),
                ),
                child: Text(
                  appt.statusLabel,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${appt.serviceName} (${appt.durationMinutes} min) • Barbeiro: ${appt.professionalName}',
            style: TextStyle(color: Colors.grey.shade400, fontSize: 13),
          ),
          if (canViewPayments || canManageAppt) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  'Total: ${appt.formattedPrice}',
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                ),
                Text(
                  '• ${appt.paymentStatusLabel}: ${appt.formattedDeposit}',
                  style: const TextStyle(
                    color: Color(0xFFD4AF37),
                    fontWeight: FontWeight.bold,
                    fontSize: 12,
                  ),
                ),
                Text(
                  '• ${appt.remainingPaymentStatusLabel}: ${appt.formattedRemaining}',
                  style: TextStyle(color: Colors.grey.shade400, fontSize: 12),
                ),
              ],
            ),
          ],
          const Divider(color: Colors.white12, height: 20),

          // Ações do Barbeiro / Equipe
          Wrap(
            spacing: 4,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              IconButton(
                icon:
                    const Icon(Icons.chat, color: Color(0xFF25D366), size: 20),
                onPressed: () =>
                    _openWhatsAppClient(appt.clientPhone, appt.clientName),
                tooltip: 'WhatsApp do Cliente',
              ),
              IconButton(
                icon: const Icon(
                  Icons.history,
                  color: Colors.white54,
                  size: 20,
                ),
                onPressed: () => _showAppointmentHistoryDialog(appt),
                tooltip: 'Histórico de Alterações',
              ),
              if (canManageAppt || canViewPayments) ...[
                if (appt.isPendingPayment)
                  TextButton(
                    onPressed: () => _updateStatus(
                      appt,
                      'confirmed',
                      paymentStatus: 'paid',
                    ),
                    child: const Text(
                      'Confirmar Sinal',
                      style: TextStyle(color: Color(0xFF4CAF50)),
                    ),
                  ),
                if (appt.isConfirmed)
                  TextButton(
                    onPressed: () => _updateStatus(
                      appt,
                      'completed',
                      remainingPaymentStatus: 'paid',
                    ),
                    child: const Text(
                      'Concluir (+70% Pago)',
                      style: TextStyle(color: Colors.blue),
                    ),
                  ),
              ],
              if (canManageAppt && !appt.isCanceled && !appt.isCompleted) ...[
                TextButton(
                  onPressed: () => _showRescheduleAppointmentDialog(appt),
                  child: const Text(
                    'Remarcar',
                    style: TextStyle(color: Color(0xFFD4AF37)),
                  ),
                ),
                TextButton(
                  onPressed: () => _confirmCancelAppointment(appt),
                  child: const Text(
                    'Cancelar',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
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
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content:
                                      Text('Erro ao atualizar serviço: $e'),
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao remover serviço: $e'),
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

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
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
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Erro ao salvar serviço: $e'),
                    backgroundColor: Colors.red.shade700,
                  ),
                );
              }
            },
            child: const Text('Salvar'),
          ),
        ],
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
                              if (!mounted) return;
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Erro ao atualizar profissional: $e',
                                  ),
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
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Erro ao remover profissional: $e'),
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

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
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
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Erro ao salvar profissional: $e'),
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

  // ==================== ABA 4: BLOQUEIOS DE HORÁRIOS ====================
  Widget _buildTimeBlocksTab() {
    final canManageBlocks = _access.allows(StorePermission.manageBlockedSlots);
    final blockDateCtrl = TextEditingController(
      text:
          '${_selectedDate.year.toString().padLeft(4, '0')}-${_selectedDate.month.toString().padLeft(2, '0')}-${_selectedDate.day.toString().padLeft(2, '0')}',
    );
    final blockTimeCtrl = TextEditingController(text: '12:00');
    final blockDurationCtrl = TextEditingController(text: '30');
    final blockReasonCtrl = TextEditingController(text: 'Almoço / Intervalo');
    String? blockProfId;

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
                          controller: blockDateCtrl,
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
                                controller: blockTimeCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Horário (HH:mm)',
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: TextField(
                                controller: blockDurationCtrl,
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
                          value: blockProfId,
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
                              setFormState(() => blockProfId = val),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: blockReasonCtrl,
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
                                  int.tryParse(blockDurationCtrl.text.trim()) ??
                                      0;
                              try {
                                await _adminService.blockTimeSlot(
                                  date: blockDateCtrl.text.trim(),
                                  timeSlot: blockTimeCtrl.text.trim(),
                                  durationMinutes: parsedDuration,
                                  reason: blockReasonCtrl.text.trim(),
                                  professionalId: blockProfId,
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
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content:
                                        Text('Erro ao bloquear horário: $e'),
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
                                if (!mounted) return;
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content:
                                        Text('Erro ao remover bloqueio: $e'),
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
                                  if (!mounted) return;
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text('Erro ao revogar: $e'),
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
      builder: (ctx) => StatefulBuilder(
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
                  if (!mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text('Erro ao salvar funcionário: $e'),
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
}
