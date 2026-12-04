
class SubStatus {
  static const pendingPayment = 'pending_payment';
  static const active = 'active';
  static const pastDue = 'past_due';
  static const suspended = 'suspended';
  static const cancelled = 'cancelled';
  static const expired = 'expired';
}

class SubState {
  static const none = 'none';
  static const pendingPayment = 'pending_payment';
  static const active = 'active';
  static const grace = 'grace';
  static const restricted = 'restricted';
  static const suspended = 'suspended';
  static const cancelled = 'cancelled';
}
