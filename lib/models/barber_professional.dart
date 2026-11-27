/// Modelo de Profissional / Barbeiro da barbearia.
class BarberProfessional {
  const BarberProfessional({
    required this.id,
    required this.name,
    this.nickname,
    this.photoUrl,
    this.phone,
    this.bio,
    this.specialties = const [],
    this.isActive = true,
    this.workDays = const [1, 2, 3, 4, 5, 6], // Seg a Sáb (1=Seg, 7=Dom)
    this.workStartHour = '09:00',
    this.workEndHour = '19:00',
    this.lunchStartHour = '12:00',
    this.lunchEndHour = '13:00',
  });

  final String id;
  final String name;
  final String? nickname;
  final String? photoUrl;
  final String? phone;
  final String? bio;
  final List<String> specialties;
  final bool isActive;
  final List<int> workDays;
  final String workStartHour;
  final String workEndHour;
  final String lunchStartHour;
  final String lunchEndHour;

  String get displayName => nickname != null && nickname!.trim().isNotEmpty
      ? '$name ("$nickname")'
      : name;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'name': name,
      'nickname': nickname,
      'photoUrl': photoUrl,
      'phone': phone,
      'bio': bio,
      'specialties': specialties,
      'isActive': isActive,
      'workDays': workDays,
      'workStartHour': workStartHour,
      'workEndHour': workEndHour,
      'lunchStartHour': lunchStartHour,
      'lunchEndHour': lunchEndHour,
    };
  }

  factory BarberProfessional.fromMap(Map<String, dynamic> map, [String? docId]) {
    return BarberProfessional(
      id: docId ?? (map['id'] as String? ?? ''),
      name: map['name'] as String? ?? '',
      nickname: map['nickname'] as String?,
      photoUrl: map['photoUrl'] as String?,
      phone: map['phone'] as String?,
      bio: map['bio'] as String?,
      specialties: (map['specialties'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      isActive: map['isActive'] as bool? ?? true,
      workDays: (map['workDays'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .toList() ??
          const [1, 2, 3, 4, 5, 6],
      workStartHour: map['workStartHour'] as String? ?? '09:00',
      workEndHour: map['workEndHour'] as String? ?? '19:00',
      lunchStartHour: map['lunchStartHour'] as String? ?? '12:00',
      lunchEndHour: map['lunchEndHour'] as String? ?? '13:00',
    );
  }

  /// Lista padrão de profissionais para a barbearia.
  static List<BarberProfessional> defaultProfessionals() {
    return const [
      BarberProfessional(
        id: 'barbeiro-mestre',
        name: 'Lucas Ferreira',
        nickname: 'Mestre Lucas',
        bio: 'Especialista em cortes clássicos, degradês precisos e visagismo há mais de 10 anos.',
        specialties: ['Degradê Navalhado', 'Cortes Clássicos', 'Visagismo'],
      ),
      BarberProfessional(
        id: 'barbeiro-barbudo',
        name: 'Rodrigo Silva',
        nickname: 'Digão',
        bio: 'Mestre em barboterapia, tratamento com toalha quente e alinhamentos de barba complexos.',
        specialties: ['Barboterapia', 'Corte e Barba', 'Tratamentos'],
      ),
      BarberProfessional(
        id: 'barbeiro-freestyle',
        name: 'Mateus Santos',
        nickname: 'The Barber',
        bio: 'Especialista nas últimas tendências urbanas, freestyle, textura e cortes modernos.',
        specialties: ['Fade', 'Freestyle', 'Texturização'],
      ),
    ];
  }
}
