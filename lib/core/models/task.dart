class Task {
  final String id;
  final String leadId;
  final String clinicName;
  final String actionType;
  final DateTime due;
  final bool overdue;

  Task({required this.id, required this.leadId, required this.clinicName,
        required this.actionType, required this.due, this.overdue = false});

  factory Task.fromJson(Map<String, dynamic> j) => Task(
        id: j['id'], leadId: j['lead_id'], clinicName: j['clinic_name'],
        actionType: j['action_type'], due: DateTime.parse(j['due']),
        overdue: j['overdue'] ?? false,
      );
}