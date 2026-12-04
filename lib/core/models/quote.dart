class Quote {
  final String id;
  final String leadId;
  final String plan;
  final double floorPrice;
  final double listPrice;
  final double proposedAmount;
  final String status; // DRAFT, SUBMITTED, UNDER_REVIEW, APPROVED, REJECTED, CHANGES_REQUESTED, EXPIRED
  final String? remarks;
  final DateTime? validityDate;

  Quote({
    required this.id, required this.leadId, required this.plan,
    required this.floorPrice, required this.listPrice, required this.proposedAmount,
    required this.status, this.remarks, this.validityDate,
  });

  double get variance => proposedAmount - floorPrice;
  double get variancePct => floorPrice == 0 ? 0 : (variance / floorPrice) * 100;
  bool get belowFloor => proposedAmount < floorPrice;

  factory Quote.fromJson(Map<String, dynamic> j) => Quote(
        id: j['id'], leadId: j['lead_id'], plan: j['plan'],
        floorPrice: (j['floor_price'] ?? 0).toDouble(),
        listPrice: (j['list_price'] ?? 0).toDouble(),
        proposedAmount: (j['proposed_amount'] ?? 0).toDouble(),
        status: j['status'], remarks: j['remarks'],
        validityDate: j['validity_date'] != null ? DateTime.parse(j['validity_date']) : null,
      );
}