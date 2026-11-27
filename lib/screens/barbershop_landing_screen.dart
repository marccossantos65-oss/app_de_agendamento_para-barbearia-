import 'package:flutter/material.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:url_launcher/url_launcher.dart';
import '../config/client_config.dart';
import '../models/barber_appointment.dart';
import '../models/barber_professional.dart';
import '../models/barber_service.dart';
import '../models/barbershop_info.dart';
import '../services/barber_booking_service.dart';
import '../services/google_auth_service.dart';
import 'auth_gate.dart';
import 'booking_payment_screen.dart';

/// Tela principal Mobile-First da Barbearia com Agendamento Integrado.
class BarbershopLandingScreen extends StatefulWidget {
  const BarbershopLandingScreen({super.key});

  @override
  State<BarbershopLandingScreen> createState() =>
      _BarbershopLandingScreenState();
}

class _BarbershopLandingScreenState extends State<BarbershopLandingScreen> {
  final _bookingService = BarberBookingService();
  BarbershopInfo get _info => ClientConfig.current.barbershopInfo;

  // Dados carregados
  List<BarberService> _services = [];
  List<BarberProfessional> _professionals = [];
  List<String> _availableSlots = [];
  String? _slotsErrorMessage;
  bool _loading = true;
  bool _loadingSlots = false;
  bool _submitting = false;

  // Seleções do formulário
  BarberService? _selectedService;
  BarberProfessional? _selectedProfessional; // null = qualquer barbeiro
  DateTime _selectedDate = DateTime.now();
  String? _selectedTimeSlot;

  // Controllers dos dados do cliente
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _phoneController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    setState(() => _loading = true);

    var services = <BarberService>[];
    var professionals = <BarberProfessional>[];
    try {
      // Carregamento paralelo; cada consulta já possui timeout próprio no
      // serviço. O timeout externo é uma salvaguarda final contra travamento.
      final results = await Future.wait<Object>([
        _bookingService.getActiveServices(),
        _bookingService.getActiveProfessionals(),
      ]).timeout(
        BarberBookingService.firestoreTimeout + const Duration(seconds: 2),
      );
      services = results[0] as List<BarberService>;
      professionals = results[1] as List<BarberProfessional>;
    } catch (e) {
      debugPrint(
        '[BarbershopLanding] Falha ao carregar dados iniciais: $e. '
        'Exibindo dados de DEMONSTRAÇÃO.',
      );
      _bookingService.servicesFromDemoFallback = true;
      _bookingService.professionalsFromDemoFallback = true;
      services = BarberService.defaultServices();
      professionals = BarberProfessional.defaultProfessionals();
    } finally {
      // Garante a saída do estado de carregamento em qualquer cenário.
      if (mounted) {
        setState(() {
          _services = services;
          _professionals = professionals;
          if (services.isNotEmpty) {
            _selectedService = services.first;
          }
          _loading = false;
        });
      }
    }

    if (!mounted) return;

    if (_bookingService.isUsingDemoData) {
      debugPrint(
        '[BarbershopLanding] Exibindo dados de DEMONSTRAÇÃO (não são dados '
        'reais do Firestore). Agendamentos ficam bloqueados.',
      );
      _showToast(
        'Modo demonstração: não foi possível carregar os dados reais da '
        'barbearia. Agendamentos indisponíveis no momento.',
      );
    }

    if (_selectedService != null) {
      _loadSlots();
    }
  }

  Future<void> _loadSlots() async {
    if (_selectedService == null) return;
    setState(() {
      _loadingSlots = true;
      _selectedTimeSlot = null;
      _slotsErrorMessage = null;
    });

    var slots = <String>[];
    String? errorMsg;
    try {
      slots = await _bookingService.getAvailableTimeSlots(
        date: _selectedDate,
        service: _selectedService!,
        professional: _selectedProfessional,
      );
    } on DemoDataBookingException catch (e) {
      errorMsg = e.message;
    } on BarberBackendException catch (e) {
      errorMsg = e.message;
    } catch (e) {
      debugPrint('[BarbershopLanding] Falha ao carregar horários: $e');
      errorMsg =
          'Não foi possível verificar a agenda real no servidor. Tente novamente.';
    } finally {
      if (mounted) {
        setState(() {
          _availableSlots = slots;
          _slotsErrorMessage = errorMsg;
          _loadingSlots = false;
          if (slots.isNotEmpty && errorMsg == null) {
            _selectedTimeSlot = slots.first;
          }
        });
      }
    }
  }

  Future<void> _openWhatsApp() async {
    final digits = _info.whatsapp.replaceAll(RegExp(r'\D'), '');
    final msg = Uri.encodeComponent(
      'Olá! Gostaria de tirar uma dúvida sobre os serviços da ${_info.name}.',
    );
    final url = Uri.parse('https://wa.me/$digits?text=$msg');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      _showToast('Não foi possível abrir o WhatsApp.');
    }
  }

  Future<void> _openInstagram() async {
    final url = Uri.parse(_info.instagramUrl);
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      _showToast('Não foi possível abrir o Instagram.');
    }
  }

  Future<void> _openMaps() async {
    final query = Uri.encodeComponent('${_info.address}, ${_info.city}');
    final url = Uri.parse('https://www.google.com/maps/search/?api=1&query=$query');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (_) {
      _showToast('Não foi possível abrir o mapa.');
    }
  }

  void _showToast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg)),
    );
  }

  bool _isWorkingDayForSelection(DateTime date) {
    final prof = _selectedProfessional;
    if (prof != null) {
      return prof.workDays.contains(date.weekday);
    }
    if (_professionals.isEmpty) return true;
    return _professionals.any((p) => p.workDays.contains(date.weekday));
  }

  Future<void> _openMyBookings() async {
    User? user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      try {
        final cred = await GoogleAuthService.signInWithGoogle();
        if (cred == null || cred.user == null) return;
        user = cred.user;
      } catch (e) {
        _showToast('Falha no login com Google: $e');
        return;
      }
    }
    if (!mounted || user == null) return;
    await _showUserBookingsSheet(user);
  }

  Future<void> _showUserBookingsSheet(User user) async {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return DraggableScrollableSheet(
          initialChildSize: 0.7,
          minChildSize: 0.4,
          maxChildSize: 0.95,
          builder: (sheetCtx, scrollController) {
            return Container(
              decoration: const BoxDecoration(
                color: Color(0xFF1E1E1E),
                borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
              ),
              child: Column(
                children: [
                  Container(
                    margin: const EdgeInsets.symmetric(vertical: 12),
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                    child: Row(
                      children: [
                        CircleAvatar(
                          radius: 18,
                          backgroundColor: const Color(0xFFD4AF37),
                          backgroundImage: user.photoURL != null
                              ? NetworkImage(user.photoURL!)
                              : null,
                          child: user.photoURL == null
                              ? Text(
                                  (user.displayName?.isNotEmpty == true
                                          ? user.displayName![0]
                                          : user.email?[0] ?? 'U')
                                      .toUpperCase(),
                                  style: const TextStyle(
                                    color: Colors.black,
                                    fontWeight: FontWeight.bold,
                                  ),
                                )
                              : null,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                user.displayName ?? 'Minhas Reservas',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                user.email ?? '',
                                style: const TextStyle(
                                  color: Colors.white54,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        IconButton(
                          tooltip: 'Sair da conta Google',
                          icon: const Icon(Icons.logout,
                              color: Colors.white54, size: 20),
                          onPressed: () async {
                            Navigator.of(ctx).pop();
                            await GoogleAuthService.signOut();
                            _showToast('Desconectado com sucesso.');
                          },
                        ),
                      ],
                    ),
                  ),
                  const Divider(color: Colors.white12),
                  Expanded(
                    child: FutureBuilder<List<BarberAppointment>>(
                      future: _fetchUserAppointments(user),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return const Center(
                            child: CircularProgressIndicator(
                              color: Color(0xFFD4AF37),
                            ),
                          );
                        }
                        if (snapshot.hasError) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24.0),
                              child: Text(
                                'Erro ao carregar reservas: ${snapshot.error}',
                                style:
                                    const TextStyle(color: Colors.redAccent),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          );
                        }
                        final appointments = snapshot.data ?? [];
                        if (appointments.isEmpty) {
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24.0),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  const Icon(
                                    Icons.event_busy,
                                    size: 48,
                                    color: Colors.white38,
                                  ),
                                  const SizedBox(height: 12),
                                  const Text(
                                    'Nenhum agendamento encontrado',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    'As reservas associadas ao e-mail ${user.email} aparecerão aqui.',
                                    style: const TextStyle(
                                      color: Colors.white54,
                                      fontSize: 13,
                                    ),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return ListView.separated(
                          controller: scrollController,
                          padding: const EdgeInsets.all(16),
                          itemCount: appointments.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 12),
                          itemBuilder: (context, index) {
                            final appt = appointments[index];
                            final isPending = appt.isPendingPayment;
                            final isConfirmed = appt.isConfirmed;

                            return Container(
                              decoration: BoxDecoration(
                                color: const Color(0xFF2A2A2A),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: isPending
                                      ? const Color(0xFFD4AF37)
                                      : (isConfirmed
                                          ? Colors.green.withOpacity(0.6)
                                          : Colors.white12),
                                ),
                              ),
                              child: ListTile(
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                                title: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        appt.serviceName,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isConfirmed
                                            ? Colors.green
                                                .withOpacity(0.2)
                                            : (isPending
                                                ? const Color(0xFFD4AF37)
                                                    .withOpacity(0.2)
                                                : Colors.white10),
                                        borderRadius:
                                            BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        appt.statusLabel,
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                          color: isConfirmed
                                              ? Colors.greenAccent
                                              : (isPending
                                                  ? const Color(0xFFD4AF37)
                                                  : Colors.white60),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                subtitle: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.start,
                                  children: [
                                    const SizedBox(height: 6),
                                    Row(
                                      children: [
                                        const Icon(Icons.person_outline,
                                            size: 14, color: Colors.white54),
                                        const SizedBox(width: 4),
                                        Text(
                                          appt.professionalName,
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 13,
                                          ),
                                        ),
                                        const SizedBox(width: 12),
                                        const Icon(Icons.calendar_today,
                                            size: 14, color: Colors.white54),
                                        const SizedBox(width: 4),
                                        Text(
                                          '${appt.formattedDateDisplay} às ${appt.timeSlot}',
                                          style: const TextStyle(
                                            color: Colors.white70,
                                            fontSize: 13,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      'Total: ${appt.formattedPrice} (Sinal: ${appt.formattedDeposit})',
                                      style: const TextStyle(
                                        color: Color(0xFFD4AF37),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ),
                                trailing: const Icon(
                                  Icons.chevron_right,
                                  color: Color(0xFFD4AF37),
                                ),
                                onTap: () {
                                  Navigator.of(ctx).pop();
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) => BookingPaymentScreen(
                                        appointment: appt,
                                        barbershopWhatsApp: _info.whatsapp,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            );
                          },
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<List<BarberAppointment>> _fetchUserAppointments(User user) async {
    final list = <BarberAppointment>[];
    final email = user.email?.trim().toLowerCase();
    if (email != null && email.isNotEmpty) {
      try {
        final query1 = await FirebaseFirestore.instance
            .collection('barber_appointments')
            .where('clientEmail', isEqualTo: email)
            .get();
        for (final doc in query1.docs) {
          list.add(BarberAppointment.fromMap(doc.data(), doc.id));
        }
      } catch (e) {
        debugPrint(
            '[BarbershopLanding] Erro ao buscar agendamentos por email: $e');
      }
    }

    try {
      final query2 = await FirebaseFirestore.instance
          .collection('barber_appointments')
          .where('clientUid', isEqualTo: user.uid)
          .get();
      for (final doc in query2.docs) {
        if (!list.any((a) => a.id == doc.id)) {
          list.add(BarberAppointment.fromMap(doc.data(), doc.id));
        }
      }
    } catch (e) {
      debugPrint('[BarbershopLanding] Erro ao buscar agendamentos por uid: $e');
    }

    list.sort((a, b) {
      final dateComp = b.date.compareTo(a.date);
      if (dateComp != 0) return dateComp;
      return b.timeSlot.compareTo(a.timeSlot);
    });
    return list;
  }

  Future<void> _submitBooking() async {
    if (!_formKey.currentState!.validate()) {
      return;
    }
    if (_selectedService == null) {
      _showToast('Por favor, selecione um serviço.');
      return;
    }
    if (_selectedTimeSlot == null) {
      _showToast('Por favor, selecione um horário disponível.');
      return;
    }

    // Intercepta e requer login com o Google caso o usuário não esteja autenticado
    User? user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      try {
        final cred = await GoogleAuthService.signInWithGoogle();
        if (cred == null || cred.user == null) {
          _showToast('Faça login com o Google para garantir seu horário.');
          return;
        }
        user = cred.user;
      } catch (e) {
        _showToast('Falha na autenticação com Google: $e');
        return;
      }
    }

    if (!mounted || user == null) return;

    // Se o cliente não informou o nome manualmente, preenche com o nome da conta Google
    if (_nameController.text.trim().isEmpty && user.displayName != null) {
      _nameController.text = user.displayName!;
    }

    setState(() => _submitting = true);

    try {
      final appointment = await _bookingService.createAppointment(
        service: _selectedService!,
        professional: _selectedProfessional,
        date: _selectedDate,
        timeSlot: _selectedTimeSlot!,
        clientName: _nameController.text.trim().isNotEmpty
            ? _nameController.text.trim()
            : (user.displayName ?? 'Cliente'),
        clientPhone: _phoneController.text.trim(),
        clientEmail: user.email,
      );

      if (!mounted) return;
      setState(() => _submitting = false);

      // Redireciona para a tela de pagamento do sinal (30%)
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BookingPaymentScreen(
            appointment: appointment,
            barbershopWhatsApp: _info.whatsapp,
          ),
        ),
      );
    } on DemoDataBookingException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast(e.message);
    } on BarberBackendException catch (e) {
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast(e.message);
    } catch (e) {
      debugPrint('[BarbershopLanding] Erro ao criar agendamento: $e');
      if (!mounted) return;
      setState(() => _submitting = false);
      _showToast('Erro ao criar agendamento: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF121212),
      body: _loading
          ? const Center(
              child: CircularProgressIndicator(color: Color(0xFFD4AF37)),
            )
          : CustomScrollView(
              slivers: [
                // Top App Bar com foto da barbearia ocupando o fundo principal (Hero)
                SliverAppBar(
                  expandedHeight: 280,
                  pinned: true,
                  backgroundColor: Colors.black,
                  leading: Padding(
                    padding: const EdgeInsets.all(8.0),
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        Icons.content_cut,
                        color: Color(0xFFD4AF37),
                        size: 20,
                      ),
                    ),
                  ),
                  actions: [
                    TextButton.icon(
                      onPressed: _openMyBookings,
                      icon: const Icon(Icons.manage_search,
                          size: 18, color: Colors.white70),
                      label: const Text(
                        'Minha Reserva',
                        style: TextStyle(
                          color: Colors.white,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AuthGate(),
                          ),
                        );
                      },
                      icon: const Icon(Icons.admin_panel_settings_outlined,
                          size: 18, color: Color(0xFFD4AF37)),
                      label: const Text(
                        'Barbeiro',
                        style: TextStyle(
                          color: Color(0xFFD4AF37),
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    titlePadding:
                        const EdgeInsets.only(left: 16, bottom: 16, right: 16),
                    title: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            _info.name,
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 18,
                              shadows: [
                                Shadow(
                                  color: Colors.black,
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        // Foto de fundo principal da barbearia
                        Image.network(
                          _info.bannerUrl,
                          fit: BoxFit.cover,
                          errorBuilder: (_, __, ___) => Container(
                            color: const Color(0xFF1E1E1E),
                            child: const Center(
                              child: Icon(Icons.storefront,
                                  size: 64, color: Colors.white24),
                            ),
                          ),
                        ),
                        // Gradiente escuro para legibilidade perfeita
                        Container(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [
                                Colors.black.withOpacity(0.4),
                                Colors.black.withOpacity(0.7),
                                const Color(0xFF121212),
                              ],
                            ),
                          ),
                        ),
                        // Logo e Apresentação
                        Positioned(
                          top: 80,
                          left: 20,
                          right: 20,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFD4AF37),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: const Text(
                                  'BARBEARIA PREMIUM',
                                  style: TextStyle(
                                    color: Colors.black,
                                    fontSize: 10,
                                    fontWeight: FontWeight.w900,
                                    letterSpacing: 1.2,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                _info.headline,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 14,
                                  height: 1.3,
                                  shadows: [
                                    Shadow(color: Colors.black, blurRadius: 8),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                // Conteúdo Principal
                SliverToBoxAdapter(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 600),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            // Botões rápidos de contato (Instagram, WhatsApp e Localização)
                            _buildQuickActionButtons(),
                            const SizedBox(height: 24),

                            // Formulário de Agendamento em Destaque
                            _buildBookingForm(),
                            const SizedBox(height: 32),

                            // Seção informativa de serviços e catálogo
                            _buildServicesShowcase(),
                            const SizedBox(height: 32),

                            // Seção Sobre e Localização
                            _buildLocationSection(),
                            const SizedBox(height: 40),

                            // Rodapé
                            Center(
                              child: Text(
                                '© 2026 ${_info.name} • Agendamentos Online',
                                style: const TextStyle(
                                  color: Colors.white38,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  /// Botões de Instagram, WhatsApp e Endereço
  Widget _buildQuickActionButtons() {
    return Row(
      children: [
        Expanded(
          child: ElevatedButton.icon(
            onPressed: _openWhatsApp,
            icon: const Icon(Icons.chat, size: 18),
            label: const Text('WhatsApp'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF25D366),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: _openInstagram,
            icon: const Icon(Icons.camera_alt, size: 18),
            label: const Text('Instagram'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFE1306C),
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: ElevatedButton.icon(
            onPressed: _openMaps,
            icon: const Icon(Icons.location_on, size: 18),
            label: const Text('Endereço'),
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFF1E1E1E),
              foregroundColor: const Color(0xFFD4AF37),
              side: const BorderSide(color: Color(0xFFD4AF37)),
              padding: const EdgeInsets.symmetric(vertical: 12),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Formulário de agendamento online destacado
  Widget _buildBookingForm() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1E1E),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFD4AF37).withOpacity(0.5), width: 1.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.5),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4AF37).withOpacity(0.2),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.event_available,
                      color: Color(0xFFD4AF37), size: 24),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Agende seu Horário',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        'Simples, rápido e sem filas',
                        style: TextStyle(color: Colors.grey, fontSize: 13),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const Divider(color: Colors.white12, height: 28),

            // 1. Escolha do Serviço
            _buildSectionTitle('1. Escolha o Serviço'),
            const SizedBox(height: 10),
            Column(
              children: _services.map((svc) {
                final isSelected = _selectedService?.id == svc.id;
                return GestureDetector(
                  onTap: () {
                    setState(() => _selectedService = svc);
                    _loadSlots();
                  },
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFFD4AF37).withOpacity(0.15)
                          : const Color(0xFF262626),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFFD4AF37)
                            : Colors.transparent,
                        width: 1.5,
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          isSelected
                              ? Icons.radio_button_checked
                              : Icons.radio_button_off,
                          color: isSelected
                              ? const Color(0xFFD4AF37)
                              : Colors.white38,
                          size: 20,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                svc.name,
                                style: TextStyle(
                                  color: isSelected ? Colors.white : Colors.white70,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 15,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${svc.formattedDuration} • ${svc.description}',
                                style: TextStyle(
                                  color: Colors.grey.shade400,
                                  fontSize: 12,
                                ),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          svc.formattedPrice,
                          style: const TextStyle(
                            color: Color(0xFFD4AF37),
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 20),

            // 2. Escolha do Profissional
            _buildSectionTitle('2. Escolha o Barbeiro'),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  // Opção "Qualquer barbeiro"
                  _buildProfessionalChip(
                    name: 'Qualquer Barbeiro',
                    isSelected: _selectedProfessional == null,
                    onTap: () {
                      setState(() => _selectedProfessional = null);
                      _loadSlots();
                    },
                  ),
                  ..._professionals.map((prof) {
                    final isSelected = _selectedProfessional?.id == prof.id;
                    return _buildProfessionalChip(
                      name: prof.displayName,
                      isSelected: isSelected,
                      onTap: () {
                        setState(() => _selectedProfessional = prof);
                        _loadSlots();
                      },
                    );
                  }),
                ],
              ),
            ),
            const SizedBox(height: 20),

            // 3. Escolha da Data
            _buildSectionTitle('3. Escolha o Dia'),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: List.generate(7, (index) {
                  final date = DateTime.now().add(Duration(days: index));
                  final isWorkingDay = _isWorkingDayForSelection(date);
                  final isSelected = _selectedDate.year == date.year &&
                      _selectedDate.month == date.month &&
                      _selectedDate.day == date.day;

                  final weekDays = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
                  final weekDayName = index == 0
                      ? 'Hoje'
                      : index == 1
                          ? 'Amanhã'
                          : weekDays[date.weekday - 1];

                  return GestureDetector(
                    onTap: () {
                      setState(() => _selectedDate = date);
                      _loadSlots();
                    },
                    child: Opacity(
                      opacity: isWorkingDay ? 1.0 : 0.45,
                      child: Container(
                        margin: const EdgeInsets.only(right: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? const Color(0xFFD4AF37)
                              : const Color(0xFF262626),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: isSelected
                                ? const Color(0xFFD4AF37)
                                : Colors.white10,
                          ),
                        ),
                        child: Column(
                          children: [
                            Text(
                              isWorkingDay ? weekDayName : '$weekDayName (Fechado)',
                              style: TextStyle(
                                color: isSelected ? Colors.black : Colors.grey,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${date.day}/${date.month}',
                              style: TextStyle(
                                color: isSelected ? Colors.black : Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }),
              ),
            ),
            const SizedBox(height: 20),

            // 4. Horários Disponíveis
            _buildSectionTitle('4. Horários Disponíveis'),
            const SizedBox(height: 10),
            if (_loadingSlots)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(12),
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Color(0xFFD4AF37),
                  ),
                ),
              )
            else if (_slotsErrorMessage != null)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: Colors.redAccent.withOpacity(0.5)),
                ),
                child: Column(
                  children: [
                    Text(
                      _slotsErrorMessage!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _loadSlots,
                      icon: const Icon(Icons.refresh,
                          size: 16, color: Color(0xFFD4AF37)),
                      label: const Text(
                        'Tentar novamente',
                        style: TextStyle(color: Color(0xFFD4AF37)),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: Color(0xFFD4AF37)),
                      ),
                    ),
                  ],
                ),
              )
            else if (_availableSlots.isEmpty)
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black26,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Text(
                  'Nenhum horário disponível para a data selecionada. Escolha outro dia.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.white54, fontSize: 13),
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _availableSlots.map((slot) {
                  final isSelected = _selectedTimeSlot == slot;
                  return ChoiceChip(
                    label: Text(slot),
                    selected: isSelected,
                    selectedColor: const Color(0xFFD4AF37),
                    backgroundColor: const Color(0xFF262626),
                    labelStyle: TextStyle(
                      color: isSelected ? Colors.black : Colors.white,
                      fontWeight:
                          isSelected ? FontWeight.bold : FontWeight.normal,
                    ),
                    onSelected: (selected) {
                      if (selected) {
                        setState(() => _selectedTimeSlot = slot);
                      }
                    },
                  );
                }).toList(),
              ),
            const SizedBox(height: 24),

            // 5. Dados do Cliente
            _buildSectionTitle('5. Seus Dados'),
            const SizedBox(height: 10),
            TextFormField(
              controller: _nameController,
              decoration: const InputDecoration(
                labelText: 'Seu Nome Completo',
                prefixIcon: Icon(Icons.person, color: Color(0xFFD4AF37)),
                filled: true,
                fillColor: Color(0xFF262626),
                border: OutlineInputBorder(),
              ),
              validator: (val) {
                if (val == null || val.trim().isEmpty) {
                  return 'Informe seu nome';
                }
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phoneController,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Seu WhatsApp com DDD',
                hintText: '(11) 99999-9999',
                prefixIcon: Icon(Icons.phone, color: Color(0xFFD4AF37)),
                filled: true,
                fillColor: Color(0xFF262626),
                border: OutlineInputBorder(),
              ),
              validator: (val) {
                if (val == null || val.trim().length < 8) {
                  return 'Informe um telefone/WhatsApp válido';
                }
                return null;
              },
            ),
            const SizedBox(height: 20),

            // Resumo do Pagamento do Sinal (30%)
            if (_selectedService != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.black38,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.white10),
                ),
                child: Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text('Total do Serviço:',
                            style: TextStyle(color: Colors.white70)),
                        Text(_selectedService!.formattedPrice,
                            style: const TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Sinal de Confirmação (30%):',
                          style: TextStyle(
                            color: Color(0xFFD4AF37),
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text(
                          _selectedService!.formattedDeposit,
                          style: const TextStyle(
                            color: Color(0xFFD4AF37),
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('Pagar no local (70%):',
                            style: TextStyle(
                                color: Colors.grey.shade400, fontSize: 12)),
                        Text(_selectedService!.formattedRemaining,
                            style: TextStyle(
                                color: Colors.grey.shade400, fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
            ],

            // Botão Principal de Ação
            SizedBox(
              width: double.infinity,
              height: 52,
              child: ElevatedButton.icon(
                onPressed: _submitting ? null : _submitBooking,
                icon: _submitting
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.black,
                        ),
                      )
                    : const Icon(Icons.lock, color: Colors.black),
                label: Text(
                  _submitting
                      ? 'Processando Reserva…'
                      : 'Garantir Horário (Pagar Sinal 30%)',
                  style: const TextStyle(
                    color: Colors.black,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: const Color(0xFFD4AF37), // Dourado
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  elevation: 4,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: const TextStyle(
        color: Color(0xFFD4AF37),
        fontSize: 15,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  Widget _buildProfessionalChip({
    required String name,
    required bool isSelected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFD4AF37) : const Color(0xFF262626),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? const Color(0xFFD4AF37) : Colors.white12,
          ),
        ),
        child: Text(
          name,
          style: TextStyle(
            color: isSelected ? Colors.black : Colors.white,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
            fontSize: 13,
          ),
        ),
      ),
    );
  }

  /// Vitrine com detalhes de todos os serviços
  Widget _buildServicesShowcase() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Nossos Serviços & Cuidados',
          style: TextStyle(
            color: Colors.white,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          'Atendimento personalizado com produtos de primeira linha',
          style: TextStyle(color: Colors.grey.shade400, fontSize: 13),
        ),
        const SizedBox(height: 16),
        ..._services.map((svc) {
          return Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E1E),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: Colors.white10),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: const Color(0xFFD4AF37).withOpacity(0.15),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.cut,
                      color: Color(0xFFD4AF37), size: 24),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        svc.name,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        svc.description,
                        style: TextStyle(
                            color: Colors.grey.shade400, fontSize: 13),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Duração: ${svc.formattedDuration}',
                            style: const TextStyle(
                                color: Colors.white54, fontSize: 12),
                          ),
                          Text(
                            svc.formattedPrice,
                            style: const TextStyle(
                              color: Color(0xFFD4AF37),
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }),
      ],
    );
  }

  /// Informações de Localização e Horários
  Widget _buildLocationSection() {
    return Container(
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
            'Localização & Horários',
            style: TextStyle(
              color: Color(0xFFD4AF37),
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
          ),
          const Divider(color: Colors.white12, height: 24),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.location_on, color: Color(0xFFD4AF37), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '${_info.address}\n${_info.city}',
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.access_time, color: Color(0xFFD4AF37), size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  _info.openHoursText,
                  style: const TextStyle(color: Colors.white70, fontSize: 14),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: _openMaps,
              icon: const Icon(Icons.map, color: Color(0xFFD4AF37)),
              label: const Text('Abrir no Google Maps',
                  style: TextStyle(color: Colors.white)),
              style: OutlinedButton.styleFrom(
                side: const BorderSide(color: Color(0xFFD4AF37)),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
