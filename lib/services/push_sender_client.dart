import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../app/server_config.dart';
import 'auth_service.dart';

class PushResult {
  final int successCount;
  final int failureCount;
  const PushResult(this.successCount, this.failureCount);
}

/// Sends free FCM push notifications through the Vercel server
/// (push_server/api/notify.js). The service-account key stays on the server;
/// the app only sends the user's Firebase ID token.
///
/// Push needs internet: while offline this throws 'err_push_offline' (the
/// callers disable their "Notify parents" buttons in that case).
class PushSenderClient {
  static const int _maxIdsPerCall = 500;

  Future<PushResult> sendPush({
    required String schoolId,
    required String type, // fee_reminder | absent_alert | result_published | announcement
    required List<String> studentIds,
    String? title,
    String? body,
  }) async {
    if (!isPushServerConfigured) {
      throw const AppAuthException('err_push_not_configured');
    }
    final connectivity = await Connectivity().checkConnectivity();
    if (connectivity.contains(ConnectivityResult.none)) {
      throw const AppAuthException('err_push_offline');
    }
    if (studentIds.isEmpty) return const PushResult(0, 0);

    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw const AppAuthException('err_not_signed_in');

    try {
      final token = await user.getIdToken();
      var success = 0;
      var failure = 0;

      for (var i = 0; i < studentIds.length; i += _maxIdsPerCall) {
        final chunk = studentIds.skip(i).take(_maxIdsPerCall).toList();
        final response = await http
            .post(
              Uri.parse('$kServerBaseUrl/api/notify'),
              headers: {
                'Content-Type': 'application/json',
                'Authorization': 'Bearer $token',
              },
              body: jsonEncode({
                'schoolId': schoolId,
                'type': type,
                'studentIds': chunk,
                if (title != null) 'title': title,
                if (body != null) 'body': body,
              }),
            )
            .timeout(const Duration(seconds: 25));

        if (response.statusCode == 403) {
          throw const AppAuthException('err_permission');
        }
        if (response.statusCode != 200) {
          throw const AppAuthException('err_push_failed');
        }
        final json = jsonDecode(response.body) as Map<String, dynamic>;
        success += (json['successCount'] as num?)?.toInt() ?? 0;
        failure += (json['failureCount'] as num?)?.toInt() ?? 0;
      }
      return PushResult(success, failure);
    } on AppAuthException {
      rethrow;
    } on TimeoutException {
      throw const AppAuthException('err_push_failed');
    } catch (_) {
      throw const AppAuthException('err_push_failed');
    }
  }
}
