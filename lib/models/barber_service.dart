/// Modelo de Serviço oferecido pela Barbearia.
class BarberService {
  const BarberService({
    required this.id,
    required this.name,
    required this.description,
    required this.price,
    required this.durationMinutes,
    this.category = 'Cabelo',
    this.imageUrl,
    this.isActive = true,
  });

  final String id;
  final String name;
  final String description;
  final double price;
  final int durationMinutes;
  final String category;
  final String? imageUrl;
  final bool isActive;

  /// Valor do sinal obrigatório para confirmação (30%).
  double get depositAmount => price * 0.30;

  /// Valor restante a ser pago no balcão (70%).
  double get remainingAmount => price - depositAmount;

  String get formattedPrice => 'R\$ ${price.toStringAsFixed(2).replaceAll('.', ',')}';
  String get formattedDeposit => 'R\$ ${depositAmount.toStringAsFixed(2).replaceAll('.', ',')}';
  String get formattedRemaining => 'R\$ ${remainingAmount.toStringAsFixed(2).replaceAll('.', ',')}';
  String get formattedDuration => '$durationMinutes min';

  Map<String, dynamic> toMap() {
    final double normalizedPrice =
        (price.toDouble() * 100).roundToDouble() / 100;
    return {
      'id': id,
      'name': name,
      'description': description,
      'price': normalizedPrice,
      'durationMinutes': durationMinutes,
      'category': category,
      'imageUrl': imageUrl,
      'isActive': isActive,
    };
  }

  factory BarberService.fromMap(Map<String, dynamic> map, [String? docId]) {
    return BarberService(
      id: docId ?? (map['id'] as String? ?? ''),
      name: map['name'] as String? ?? '',
      description: map['description'] as String? ?? '',
      price: parsePrice(map['price']) ?? 0.0,
      durationMinutes: (map['durationMinutes'] as num?)?.toInt() ?? 30,
      category: map['category'] as String? ?? 'Geral',
      imageUrl: map['imageUrl'] as String?,
      isActive: map['isActive'] as bool? ?? true,
    );
  }

  /// Converte um valor de preço (num ou texto no formato BR/US) para `double`.
  /// Aceita "45", "45.9", "45,90", "1.234,56" e "R$ 45,90".
  /// Retorna `null` se o valor for inválido.
  static double? parsePrice(dynamic value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    var text = value.toString().replaceAll(RegExp(r'[^0-9,.\-]'), '');
    if (text.isEmpty) return null;
    if (text.contains(',')) {
      // Formato brasileiro: ponto = milhar, vírgula = decimal.
      text = text.replaceAll('.', '').replaceAll(',', '.');
    }
    return double.tryParse(text);
  }

  /// Lista padrão de serviços iniciais de referência da barbearia.
  static List<BarberService> defaultServices() {
    return const [
      BarberService(
        id: 'corte-tradicional',
        name: 'Corte Masculino Tradicional',
        description: 'Corte completo com tesoura ou máquina, acabamento refinado com navalhete e alinhamento.',
        price: 45.0,
        durationMinutes: 30,
        category: 'Cabelo',
      ),
      BarberService(
        id: 'degrade-fade',
        name: 'Corte Degradê / Fade Especial',
        description: 'Degradê na zero ou navalhado, transição suave perfeita, texturização superior e finalização.',
        price: 55.0,
        durationMinutes: 45,
        category: 'Cabelo',
      ),
      BarberService(
        id: 'barba-terapia',
        name: 'Barboterapia & Modelagem',
        description: 'Toalha quente com óleos essenciais, massagem facial, esfoliação e alinhamento na navalha.',
        price: 40.0,
        durationMinutes: 30,
        category: 'Barba',
      ),
      BarberService(
        id: 'combo-cabelo-barba',
        name: 'Combo Cabelo + Barba Completa',
        description: 'O combo clássico: corte de sua preferência acompanhado da barboterapia completa com toalha quente.',
        price: 85.0,
        durationMinutes: 60,
        category: 'Combos',
      ),
      BarberService(
        id: 'design-sobrancelha',
        name: 'Design de Sobrancelha Masculina',
        description: 'Limpeza e alinhamento discreto com navalha ou pinça, valorizando o olhar mantendo aspecto natural.',
        price: 20.0,
        durationMinutes: 15,
        category: 'Sobrancelha',
      ),
    ];
  }
}
