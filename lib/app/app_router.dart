import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import '../../features/partner/partner_shell.dart';
import '../../features/partner/today_page.dart';
import '../../features/partner/capture_page.dart';
import '../../features/partner/funnel_page.dart';
import '../../features/partner/lead_detail_page.dart';
import '../../features/partner/quote_entry_page.dart';
import '../../features/partner/quote_status_page.dart';
import '../../features/partner/notification_page.dart';
import '../../features/partner/sync_status_page.dart';
import '../../features/partner/wallet_snapshot_page.dart';
import '../../features/partner/profile_page.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  return GoRouter(
    initialLocation: '/today',
    routes: [
      GoRoute(
        path: '/today',
        builder: (_, __) => const PartnerShell(currentIndex: 0),
        routes: [
          GoRoute(path: 'lead/:id', builder: (_, s) => LeadDetailPage(leadId: s.pathParameters['id']!)),
        ],
      ),
      GoRoute(path: '/funnel', builder: (_, __) => const PartnerShell(currentIndex: 1)),
      GoRoute(path: '/capture', builder: (_, __) => const CapturePage()),
      GoRoute(path: '/wallet', builder: (_, __) => const PartnerShell(currentIndex: 3)),
      GoRoute(path: '/profile', builder: (_, __) => const PartnerShell(currentIndex: 4)),
      GoRoute(path: '/lead/:id', builder: (_, s) => LeadDetailPage(leadId: s.pathParameters['id']!)),
      GoRoute(path: '/quote/new', builder: (_, s) => QuoteEntryPage(leadId: s.uri.queryParameters['leadId'] ?? '')),
      GoRoute(path: '/quote/:id', builder: (_, s) => QuoteStatusPage(quoteId: s.pathParameters['id']!)),
      GoRoute(path: '/notifications', builder: (_, __) => const NotificationsPage()),
      GoRoute(path: '/sync', builder: (_, __) => const SyncStatusPage()),
    ],
  );
});