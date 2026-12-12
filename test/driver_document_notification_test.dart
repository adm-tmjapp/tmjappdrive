import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tmjappdrive/api/base_api.dart';
import 'package:tmjappdrive/features/dashboard/data/dashboard_realtime_api.dart';
import 'package:tmjappdrive/features/dashboard/presentation/widgets/notification_widgets.dart';
import 'package:tmjappdrive/services/driver_session_service.dart';
import 'package:tmjappdrive/utils/strings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'busca decisões autenticadas, deduplica e limpa a caixa no fim da sessão',
    () async {
      SharedPreferences.setMockInitialValues({Strings.prefToken: 'synthetic'});
      final baseApi = BaseApi();
      final decision = {
        'id': 'doc1:APPROVED:2026-11-27T16:34:00Z',
        'documentId': 'doc1',
        'status': 'APPROVED',
        'reviewedAt': '2026-11-27T16:34:00Z',
        'title': 'Documento aprovado',
        'body': 'Sua análise foi concluída.',
      };
      baseApi.client = MockClient((request) async {
        expect(
          request.url.path,
          '/api/v2/driver/notifications/document-decisions',
        );
        expect(request.headers['authorization'], 'Bearer synthetic');
        return http.Response(
          jsonEncode({
            'success': true,
            'data': [
              decision,
              decision,
              {'id': 'invalid'},
            ],
          }),
          200,
        );
      });
      final data =
          await DashboardRealtimeApi(baseApi: baseApi).getDocumentDecisions();
      expect(data.length, 2);
      final center = NotificationCenter.instance;
      center.replaceDocumentDecisions(data);
      expect(center.notifications.length, 1);
      expect(center.unreadCount, 1);
      center.markAllAsRead();
      center.replaceDocumentDecisions(data);
      expect(center.unreadCount, 0);
      await DriverSessionService.clearExpiredSession();
      expect(center.notifications, isEmpty);
    },
  );
}
