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
}
