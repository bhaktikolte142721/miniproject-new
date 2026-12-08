import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Active clinical alarm sound channel mode.
enum AlarmAudioMode {
  none,
  warning,
  critical,
}

/// Platform transport abstraction for playing bundled alarm assets cleanly and
/// allowing deterministic verification in headless tests.
abstract interface class AlarmAudioTransport {
  Future<void> play({
    required String assetPath,
    double volume = 1.0,
  });

  Future<void> stop();

  Future<void> dispose();
}

/// Native Android `MediaPlayer` (`AudioAttributes.USAGE_ALARM`) implementation
/// backed by [MethodChannel] (`com.sentinelward.sentinel_ward_mobile/alarm_audio`).
class MethodChannelAlarmAudioTransport implements AlarmAudioTransport {
  MethodChannelAlarmAudioTransport({
    MethodChannel? channel,
  }) : _channel = channel ??
            const MethodChannel(
              'com.sentinelward.sentinel_ward_mobile/alarm_audio',
            );

  final MethodChannel _channel;

  @override
  Future<void> play({
    required String assetPath,
    double volume = 1.0,
  }) async {
    try {
      await _channel.invokeMethod<void>('play', <String, dynamic>{
        'assetPath': assetPath,
        'volume': volume,
      });
    } on MissingPluginException {
      // Headless unit tests or non-Android runtimes without plugin registration.
    } on PlatformException {
      // Never crash the app if audio device initialization/playback fails.
    } catch (_) {
      // Swallow unexpected audio transport failures safely.
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on MissingPluginException {
      // Safe no-op in tests.
    } on PlatformException {
      // Ignore stop failures cleanly.
    } catch (_) {
      // Safe no-op.
    }
  }

  @override
  Future<void> dispose() async {
    try {
      await _channel.invokeMethod<void>('dispose');
    } on MissingPluginException {
      // Safe no-op in tests.
    } on PlatformException {
      // Ignore teardown errors.
    } catch (_) {
      // Safe no-op.
    }
  }
}

typedef AlarmHapticTrigger = Future<void> Function(AlarmAudioMode mode);

const MethodChannel _defaultAlarmAudioChannel = MethodChannel(
  'com.sentinelward.sentinel_ward_mobile/alarm_audio',
);

Future<void> _defaultHapticTrigger(AlarmAudioMode mode) async {
  if (mode == AlarmAudioMode.none) return;
  try {
    await _defaultAlarmAudioChannel.invokeMethod<void>(
      'vibrate',
      <String, dynamic>{
        'critical': mode == AlarmAudioMode.critical,
      },
    );
    return;
  } on MissingPluginException {
    // Fallback to Flutter HapticFeedback when native channel is unavailable.
  } on PlatformException {
    // Fallback to Flutter HapticFeedback if native vibration fails.
  } catch (_) {
    // Fallback cleanly.
  }
  try {
    switch (mode) {
      case AlarmAudioMode.critical:
        await HapticFeedback.heavyImpact();
      case AlarmAudioMode.warning:
        await HapticFeedback.mediumImpact();
      case AlarmAudioMode.none:
        return;
    }
  } catch (_) {
    // Ignore haptic failures on unsupported devices.
  }
}

/// Application-controlled clinical alarm audio service.
///
/// Mirrors the single-channel clinical alarm audio behavior in
/// `web/src/services/alarmAudio.js`:
/// - Uses bundled assets (`assets/sounds/critical_alarm.mp3` & `warning_alarm.mp3`)
/// - Routes via Android `USAGE_ALARM` so muted system clicks do not silence alarms
/// - Pulses periodically while unacknowledged critical/warning alarms stay active
/// - Prevents overlapping duplicate audio on repeated `vitals_update` frames
/// - Stops immediately upon acknowledgement, resolution, mute, or logout
class AlarmAudioService {
  AlarmAudioService({
    AlarmAudioTransport? transport,
    AlarmHapticTrigger? hapticTrigger,
    this.criticalPulseInterval = const Duration(milliseconds: 2200),
    this.warningPulseInterval = const Duration(milliseconds: 4800),
  })  : _transport = transport ?? MethodChannelAlarmAudioTransport(),
        _hapticTrigger = hapticTrigger ?? _defaultHapticTrigger;

  static const String criticalAssetPath = 'assets/sounds/critical_alarm.mp3';
  static const String warningAssetPath = 'assets/sounds/warning_alarm.mp3';

  final AlarmAudioTransport _transport;
  final AlarmHapticTrigger _hapticTrigger;
  final Duration criticalPulseInterval;
  final Duration warningPulseInterval;

  AlarmAudioMode _currentMode = AlarmAudioMode.none;
  Timer? _pulseTimer;
  bool _disposed = false;

  AlarmAudioMode get currentMode => _currentMode;

  /// Synchronizes the single active audio channel with the live alarm state.
  ///
  /// Repeated calls with the same [AlarmAudioMode] (such as incoming
  /// `vitals_update` events during an already-active alarm) do not restart or
  /// overlap playback.
  Future<void> syncAlarmState({
    required bool sessionActive,
    required bool soundEnabled,
    required bool hasCritical,
    required bool hasWarning,
  }) async {
    if (_disposed) return;

    final AlarmAudioMode targetMode;
    if (!sessionActive || !soundEnabled) {
      targetMode = AlarmAudioMode.none;
    } else if (hasCritical) {
      targetMode = AlarmAudioMode.critical;
    } else if (hasWarning) {
      targetMode = AlarmAudioMode.warning;
    } else {
      targetMode = AlarmAudioMode.none;
    }

    if (targetMode == _currentMode) {
      return;
    }

    _pulseTimer?.cancel();
    _pulseTimer = null;
    _currentMode = targetMode;

    if (targetMode == AlarmAudioMode.none) {
      await _transport.stop();
      return;
    }

    final Duration interval = targetMode == AlarmAudioMode.critical
        ? criticalPulseInterval
        : warningPulseInterval;

    await _playSinglePulse(targetMode);
    if (_disposed || _currentMode != targetMode) {
      return;
    }

    _pulseTimer = Timer.periodic(interval, (_) {
      if (_disposed || _currentMode != targetMode) {
        _pulseTimer?.cancel();
        _pulseTimer = null;
        return;
      }
      _playSinglePulse(targetMode);
    });
  }

  /// Stops active audio and cancels any repeating clinical alarm pulse timer.
  Future<void> stopAll() async {
    _pulseTimer?.cancel();
    _pulseTimer = null;
    final wasPlaying = _currentMode != AlarmAudioMode.none;
    _currentMode = AlarmAudioMode.none;
    if (wasPlaying) {
      await _transport.stop();
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _pulseTimer?.cancel();
    _pulseTimer = null;
    _currentMode = AlarmAudioMode.none;
    await _transport.dispose();
  }

  Future<void> _playSinglePulse(AlarmAudioMode mode) async {
    if (_disposed || mode == AlarmAudioMode.none) return;
    final String assetPath =
        mode == AlarmAudioMode.critical ? criticalAssetPath : warningAssetPath;
    final double volume = mode == AlarmAudioMode.critical ? 1.0 : 0.78;
    unawaited(_triggerHapticSafely(mode));
    if (_disposed || _currentMode != mode) return;
    try {
      await _transport.play(assetPath: assetPath, volume: volume);
    } catch (err) {
      debugPrint('AlarmAudioService audio pulse error: $err');
    }
  }

  Future<void> _triggerHapticSafely(AlarmAudioMode mode) async {
    try {
      await _hapticTrigger(mode);
    } catch (err) {
      debugPrint('AlarmAudioService haptic pulse error: $err');
    }
  }
}
