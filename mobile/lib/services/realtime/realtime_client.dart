import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../core/config/api_config.dart';
import '../../models/realtime/realtime_event.dart';
import '../api/token_storage.dart';

/// Lightweight WebSocket transport interface allowing clean test injection.
abstract interface class RealtimeChannel {
  Stream<dynamic> get stream;

  Future<void> close();
}

typedef RealtimeConnector = Future<RealtimeChannel> Function(
  Uri uri,
  Map<String, String> headers,
);

class _IoRealtimeChannel implements RealtimeChannel {
  _IoRealtimeChannel(this._socket);

  final WebSocket _socket;

  @override
  Stream<dynamic> get stream => _socket;

  @override
  Future<void> close() async {
    try {
      await _socket.close();
    } catch (_) {
      // Ignore close errors during teardown.
    }
  }
}

Future<RealtimeChannel> _defaultRealtimeConnector(
  Uri uri,
  Map<String, String> headers,
) async {
  final pendingSocket = WebSocket.connect(uri.toString(), headers: headers);
  final socket = await pendingSocket.timeout(
    const Duration(seconds: 10),
    onTimeout: () {
      unawaited(
        pendingSocket.then<void>((lateSocket) async {
          await _IoRealtimeChannel(lateSocket).close();
        }, onError: (Object _) {}),
      );
      throw TimeoutException('WebSocket connection timed out.');
    },
  );
  socket.pingInterval = const Duration(seconds: 25);
  return _IoRealtimeChannel(socket);
}

/// Shared WebSocket client for SENTINEL-Ward `/ws` real-time updates.
///
/// Maintains at most one active socket connection, authenticates the upgrade
/// request using the current JWT from [TokenStorage], broadcasts decoded
/// [RealtimeEvent]s, and reconnects with exponential backoff until
/// [disconnect] or [dispose] is called.
class RealtimeClient {
  RealtimeClient({
    required this.config,
    required this.tokenStorage,
    RealtimeConnector? connector,
    this.baseReconnectDelay = const Duration(seconds: 1),
    this.maxReconnectDelay = const Duration(seconds: 10),
  }) : _connector = connector ?? _defaultRealtimeConnector;

  final ApiConfig config;
  final TokenStorage tokenStorage;
  final RealtimeConnector _connector;
  final Duration baseReconnectDelay;
  final Duration maxReconnectDelay;

  final ValueNotifier<RealtimeConnectionStatus> _status =
      ValueNotifier<RealtimeConnectionStatus>(
        RealtimeConnectionStatus.disconnected,
      );
  final StreamController<RealtimeEvent> _eventsController =
      StreamController<RealtimeEvent>.broadcast();

  RealtimeChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _reconnectTimer;
  bool _shouldBeConnected = false;
  bool _isConnecting = false;
  bool _disposed = false;
  int _reconnectAttempt = 0;
  int _connectionGeneration = 0;

  ValueListenable<RealtimeConnectionStatus> get status => _status;

  Stream<RealtimeEvent> get events => _eventsController.stream;

  /// Connects to `<wsBase>/ws` with `Authorization: Bearer <token>` and keeps
  /// the single shared socket alive across authenticated screens.
  Future<void> connect() async {
    if (_disposed) return;
    _shouldBeConnected = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    await _ensureConnected();
  }

  /// Intentionally closes the shared WebSocket connection and cancels any
  /// pending reconnect timer (for example on logout or 401 unauthorized).
  Future<void> disconnect() async {
    _shouldBeConnected = false;
    _connectionGeneration += 1;
    _reconnectAttempt = 0;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    if (!_disposed) {
      _status.value = RealtimeConnectionStatus.disconnected;
    }

    final sub = _subscription;
    final channel = _channel;
    _subscription = null;
    _channel = null;
    if (sub != null) {
      await sub.cancel();
    }
    if (channel != null) {
      await channel.close();
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _shouldBeConnected = false;
    _connectionGeneration += 1;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;

    final sub = _subscription;
    _subscription = null;
    sub?.cancel();

    final channel = _channel;
    _channel = null;
    channel?.close();

    _eventsController.close();
    _status.dispose();
  }

  Future<void> _ensureConnected() async {
    if (_disposed || !_shouldBeConnected) return;
    if (_channel != null || _isConnecting) return;

    final int attemptGeneration = _connectionGeneration;
    _isConnecting = true;
    _status.value = _reconnectAttempt == 0
        ? RealtimeConnectionStatus.connecting
        : RealtimeConnectionStatus.reconnecting;

    bool invalidatedByDisconnect = false;
    try {
      final token = await tokenStorage.getToken();
      if (_disposed ||
          !_shouldBeConnected ||
          attemptGeneration != _connectionGeneration) {
        invalidatedByDisconnect = attemptGeneration != _connectionGeneration;
        return;
      }

      if (token == null || token.trim().isEmpty) {
        _log('[RealtimeClient] Skipping /ws connect: no auth token available.');
        _status.value = RealtimeConnectionStatus.disconnected;
        return;
      }

      final uri = config.buildWebSocketUri();
      final headers = <String, String>{
        'Authorization': 'Bearer ${token.trim()}',
      };

      _log('[RealtimeClient] Connecting to $uri');
      final channel = await _connector(uri, headers);
      if (_disposed ||
          !_shouldBeConnected ||
          attemptGeneration != _connectionGeneration) {
        invalidatedByDisconnect = attemptGeneration != _connectionGeneration;
        await channel.close();
        return;
      }

      _channel = channel;
      _reconnectAttempt = 0;
      _status.value = RealtimeConnectionStatus.connected;
      _log('[RealtimeClient] Connected to $uri');

      _subscription = channel.stream.listen(
        _handleIncomingMessage,
        onError: (Object error, StackTrace _) {
          _log('[RealtimeClient] Socket stream error: $error');
          _handleSocketClosed(channel);
        },
        onDone: () {
          _log('[RealtimeClient] Socket closed by peer/transport');
          _handleSocketClosed(channel);
        },
        cancelOnError: true,
      );
    } catch (error) {
      _log('[RealtimeClient] Connection failed: $error');
      if (!_disposed &&
          _shouldBeConnected &&
          attemptGeneration == _connectionGeneration) {
        _status.value = RealtimeConnectionStatus.disconnected;
        _scheduleReconnect();
      } else if (attemptGeneration != _connectionGeneration) {
        invalidatedByDisconnect = true;
      }
    } finally {
      _isConnecting = false;
      if (!_disposed &&
          invalidatedByDisconnect &&
          _shouldBeConnected &&
          _channel == null) {
        unawaited(_ensureConnected());
      }
    }
  }

  void _log(String message) {
    if (kDebugMode) {
      debugPrint(message);
    }
  }

  void _handleIncomingMessage(dynamic raw) {
    if (_disposed || raw == null) return;
    try {
      final String rawText = raw is String
          ? raw
          : utf8.decode(raw as List<int>);
      final dynamic decoded = jsonDecode(rawText);
      if (decoded is! Map<String, dynamic>) return;

      final event = RealtimeEvent.fromJson(decoded);
      if (event.type == RealtimeEventType.connectionAck) {
        _reconnectAttempt = 0;
        _status.value = RealtimeConnectionStatus.connected;
      }
      if (!_eventsController.isClosed) {
        _eventsController.add(event);
      }
    } catch (_) {
      // Ignore malformed non-JSON frames safely.
    }
  }

  void _handleSocketClosed(RealtimeChannel closedChannel) {
    if (_disposed || !identical(_channel, closedChannel)) return;
    _channel = null;
    _subscription = null;

    _status.value = RealtimeConnectionStatus.disconnected;
    if (_shouldBeConnected) {
      _scheduleReconnect();
    }
  }

  void _scheduleReconnect() {
    if (_disposed || !_shouldBeConnected) return;
    if (_reconnectTimer?.isActive ?? false) return;

    final multiplier = 1 << _reconnectAttempt.clamp(0, 10);
    final rawMs = baseReconnectDelay.inMilliseconds * multiplier;
    final clampedMs = rawMs > maxReconnectDelay.inMilliseconds
        ? maxReconnectDelay.inMilliseconds
        : rawMs;
    _reconnectAttempt += 1;

    _reconnectTimer = Timer(Duration(milliseconds: clampedMs), () {
      _reconnectTimer = null;
      _ensureConnected();
    });
  }
}
