/// Configurações e informações da Barbearia para a landing page e agendamento.
class BarbershopInfo {
  const BarbershopInfo({
    this.name = 'Barbearia Imperial',
    this.headline = 'Tradição, estilo e o melhor atendimento para você',
    this.logoUrl,
    this.bannerUrl =
        'https://images.unsplash.com/photo-1503951914875-452162b0f3f1?auto=format&fit=crop&w=1920&q=80',
    this.whatsapp = '+5511999999999',
    this.instagram = '@barbearia.imperial',
    this.instagramUrl = 'https://instagram.com',
    this.address = 'Rua dos Barbeiros, 120 - Centro',
    this.city = 'São Paulo - SP',
    this.phone = '(11) 99999-9999',
    this.openHoursText = 'Segunda a Sábado: 09:00 às 19:00',
    this.depositPercentage = 0.30, // 30% de sinal
  });

  final String name;
  final String headline;
  final String? logoUrl;
  final String bannerUrl;
  final String whatsapp;
  final String instagram;
  final String instagramUrl;
  final String address;
  final String city;
  final String phone;
  final String openHoursText;
  final double depositPercentage;

  Map<String, dynamic> toMap() {
    return {
      'name': name,
      'headline': headline,
      'logoUrl': logoUrl,
      'bannerUrl': bannerUrl,
      'whatsapp': whatsapp,
      'instagram': instagram,
      'instagramUrl': instagramUrl,
      'address': address,
      'city': city,
      'phone': phone,
      'openHoursText': openHoursText,
      'depositPercentage': depositPercentage,
    };
  }

  factory BarbershopInfo.fromMap(Map<String, dynamic> map) {
    return BarbershopInfo(
      name: map['name'] as String? ?? 'Barbearia Imperial',
      headline: map['headline'] as String? ??
          'Tradição, estilo e o melhor atendimento para você',
      logoUrl: map['logoUrl'] as String?,
      bannerUrl: map['bannerUrl'] as String? ??
          'https://images.unsplash.com/photo-1503951914875-452162b0f3f1?auto=format&fit=crop&w=1920&q=80',
      whatsapp: map['whatsapp'] as String? ?? '+5511999999999',
      instagram: map['instagram'] as String? ?? '@barbearia.imperial',
      instagramUrl: map['instagramUrl'] as String? ?? 'https://instagram.com',
      address: map['address'] as String? ?? 'Rua dos Barbeiros, 120 - Centro',
      city: map['city'] as String? ?? 'São Paulo - SP',
      phone: map['phone'] as String? ?? '(11) 99999-9999',
      openHoursText:
          map['openHoursText'] as String? ?? 'Segunda a Sábado: 09:00 às 19:00',
      depositPercentage:
          (map['depositPercentage'] as num?)?.toDouble() ?? 0.30,
    );
  }
}
