class Lead {
  final String id;
  final String clinicName;
  final String ownerName;
  final String phone;
  final String address;
  final double? lat;
  final double? lng;
  final String specialty;
  final String source;
  final String stage;
  final int daysInStage;
  final double value;
  final String? quoteStatus;
  final String? nextAction;
  final DateTime? nextActionDue;
  final String? notes;

  Lead({
    required this.id,
    required this.clinicName,
    required this.ownerName,
    required this.phone,
    required this.address,
    this.lat,
    this.lng,
    required this.specialty,
    required this.source,
    required this.stage,
    this.daysInStage = 0,
    this.value = 0,
    this.quoteStatus,
    this.nextAction,
    this.nextActionDue,
    this.notes,
  });

  factory Lead.fromJson(Map<String, dynamic> j) => Lead(
        id: j['id'],
        clinicName: j['clinic_name'],
        ownerName: j['owner_name'],
        phone: j['phone'],
        address: j['address'],
        lat: j['lat']?.toDouble(),
        lng: j['lng']?.toDouble(),
        specialty: j['specialty'] ?? '',
        source: j['source'] ?? 'cold_call',
        stage: j['stage'],
        daysInStage: j['days_in_stage'] ?? 0,
        value: (j['value'] ?? 0).toDouble(),
        quoteStatus: j['quote_status'],
        nextAction: j['next_action'],
        nextActionDue: j['next_action_due'] != null ? DateTime.parse(j['next_action_due']) : null,
        notes: j['notes'],
      );

  Map<String, dynamic> toLocal() => {
        'id': id, 'clinic_name': clinicName, 'owner_name': ownerName,
        'phone': phone, 'address': address, 'lat': lat, 'lng': lng,
        'specialty': specialty, 'source': source, 'stage': stage,
        'days_in_stage': daysInStage, 'value': value,
        'quote_status': quoteStatus, 'next_action': nextAction,
        'next_action_due': nextActionDue?.toIso8601String(), 'notes': notes,
      };
}