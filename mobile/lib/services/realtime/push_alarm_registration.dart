import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../api/api_client.dart';

/// Registers this Android installation for the authenticated backend session.
class PushAlarmRegistration {
  PushAlarmRegistration(this._client);

  final ApiClient _client;
  static const _channel = MethodChannel(
    'com.sentinelward.sentinel_ward_mobile/alarm_audio',
  );
  StreamSubscription<String>? _refresh;
  bool _permissionRequested = false;
  bool _channelReady = false;
  bool _syncing = false;
  bool _disposed = false;

  Future<void> sync({required bool mayRequestPermission}) async {
    if (_disposed ||
        _syncing ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    _syncing = true;
    try {
      if (await _client.tokenStorage.getToken() == null) return;
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      if (_disposed) return;
      final messaging = FirebaseMessaging.instance;
      var settings = await messaging.getNotificationSettings();
      if (mayRequestPermission &&
          !_permissionRequested &&
          settings.authorizationStatus != AuthorizationStatus.authorized) {
        _permissionRequested = true;
        settings = await messaging.requestPermission();
      }
      if (_disposed ||
          settings.authorizationStatus != AuthorizationStatus.authorized) {
        return;
      }
      if (!_channelReady) {
        await _channel.invokeMethod<void>('createPushAlarmChannel');
        _channelReady = true;
      }
      if (_disposed) return;
      // The backend multicast payload uses FCM registration tokens.
      // ignore: deprecated_member_use
      _refresh ??= messaging.onTokenRefresh.listen((token) {
        unawaited(_register(token));
      });
      // ignore: deprecated_member_use
      await _register(await messaging.getToken());
    } on FirebaseException catch (error) {
      debugPrint('Push alarm setup: ${error.code}');
    } on PlatformException catch (error) {
      debugPrint('Push alarm setup: ${error.code}');
    } on MissingPluginException {
      // This Flutter engine has no Android notification channel.
    } finally {
      _syncing = false;
    }
  }

  Future<void> _register(String? token) async {
    if (_disposed || token == null || token.isEmpty) return;
    try {
      if (await _client.tokenStorage.getToken() == null || _disposed) return;
      await _client.post('/push/registration', body: {'token': token});
    } catch (_) {
      // Retry when the app resumes or the token is refreshed.
      debugPrint('Push alarm registration unavailable.');
    }
  }

  void dispose() {
    _disposed = true;
    unawaited(_refresh?.cancel());
  }
}
