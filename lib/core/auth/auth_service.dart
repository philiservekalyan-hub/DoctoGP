import 'package:shared_preferences/shared_preferences.dart';

class AuthService {
  // In your real app, read these from the token/session your login produces.
  static Future<void> initFromExistingSession() async {
    final prefs = await SharedPreferences.getInstance();
    // These keys should already be set by your existing login flow.
    // Add them there if missing: role, partner_id, partner_name, tier, is_leader.
    _role = prefs.getString('role') ?? 'CLINIC';
    _partnerId = prefs.getString('partner_id');
    _partnerName = prefs.getString('partner_name') ?? 'Partner';
    _tier = prefs.getString('tier') ?? 'ASSOCIATE';
    _isLeader = prefs.getBool('is_leader') ?? false;
  }

  static String _role = 'CLINIC';
  static String? _partnerId;
  static String _partnerName = 'Partner';
  static String _tier = 'ASSOCIATE';
  static bool _isLeader = false;

  static bool get isPartner => _role == 'PARTNER';
  static String? get partnerId => _partnerId;
  static String get partnerName => _partnerName;
  static String get tier => _tier;
  static bool get isLeader => _isLeader;
}