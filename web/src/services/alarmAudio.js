export const ALARM_AUDIO_ASSETS = Object.freeze({
  critical_mp3: {
    severity: 'critical',
    assetUrl: '/sounds/critical.mp3',
    fallbackPattern: 'clinical_pulse',
    intervalMs: 2000,
    volumeScale: 1.0,
  },
  critical_mp3_rapid: {
    severity: 'critical',
    assetUrl: '/sounds/critical.mp3',
    fallbackPattern: 'rapid_alert',
    intervalMs: 1400,
    volumeScale: 1.0,
  },
  warning_mp3: {
    severity: 'warning',
    assetUrl: '/sounds/warning.mp3',
    fallbackPattern: 'soft_warning',
    intervalMs: 4800,
    volumeScale: 0.78,
  },
  notification_mp3: {
    severity: 'warning',
    assetUrl: '/sounds/notification.mp3',
    fallbackPattern: 'gentle_beep',
    intervalMs: 5400,
    volumeScale: 0.75,
  },
  notification: {
    severity: 'notification',
    assetUrl: '/sounds/notification.mp3',
    fallbackPattern: 'notification',
    intervalMs: 0,
    volumeScale: 0.72,
  },
});

export const ALARM_AUDIO_PATTERNS = Object.freeze({
  // Synthesized Web Audio fallback patterns (used if MP3 fails to load or HTMLAudio autoplay is blocked while AudioContext is unlocked)
  clinical_pulse: {
    severity: 'critical',
    intervalMs: 2000,
    filterFreq: 3200,
    steps: [
      {
        delay: 0,
        freq: 783.99,
        duration: 0.11,
        type: 'triangle',
        harmonicRatio: 2,
        harmonicGain: 0.26,
        attack: 0.008,
        gain: 0.92,
      },
      {
        delay: 0.15,
        freq: 783.99,
        duration: 0.11,
        type: 'triangle',
        harmonicRatio: 2,
        harmonicGain: 0.26,
        attack: 0.008,
        gain: 0.92,
      },
      {
        delay: 0.3,
        freq: 1046.5,
        duration: 0.19,
        type: 'triangle',
        harmonicRatio: 2,
        harmonicGain: 0.3,
        attack: 0.008,
        gain: 1.0,
      },
    ],
  },
  urgent_double: {
    severity: 'critical',
    intervalMs: 1650,
    filterFreq: 2200,
    steps: [
      {
        delay: 0,
        freq: 932.33,
        duration: 0.15,
        type: 'sawtooth',
        harmonicRatio: 1,
        harmonicType: 'sine',
        harmonicGain: 0.45,
        attack: 0.01,
        gain: 0.78,
      },
      {
        delay: 0.21,
        freq: 698.46,
        duration: 0.21,
        type: 'sawtooth',
        harmonicRatio: 1,
        harmonicType: 'sine',
        harmonicGain: 0.45,
        attack: 0.01,
        gain: 0.78,
      },
    ],
  },
  rapid_alert: {
    severity: 'critical',
    intervalMs: 1400,
    filterFreq: 2600,
    steps: [
      {
        delay: 0,
        freq: 880.0,
        duration: 0.085,
        type: 'square',
        harmonicRatio: 1,
        harmonicType: 'triangle',
        harmonicGain: 0.5,
        attack: 0.007,
        gain: 0.56,
      },
      {
        delay: 0.125,
        freq: 987.77,
        duration: 0.085,
        type: 'square',
        harmonicRatio: 1,
        harmonicType: 'triangle',
        harmonicGain: 0.5,
        attack: 0.007,
        gain: 0.58,
      },
      {
        delay: 0.25,
        freq: 1174.66,
        duration: 0.085,
        type: 'square',
        harmonicRatio: 1,
        harmonicType: 'triangle',
        harmonicGain: 0.5,
        attack: 0.007,
        gain: 0.62,
      },
      {
        delay: 0.375,
        freq: 1318.51,
        duration: 0.14,
        type: 'square',
        harmonicRatio: 1,
        harmonicType: 'triangle',
        harmonicGain: 0.5,
        attack: 0.007,
        gain: 0.65,
      },
    ],
  },
  soft_warning: {
    severity: 'warning',
    intervalMs: 4800,
    filterFreq: 1650,
    steps: [
      {
        delay: 0,
        freq: 659.25,
        duration: 0.22,
        type: 'sine',
        attack: 0.026,
        gain: 0.48,
      },
      {
        delay: 0.27,
        freq: 523.25,
        duration: 0.32,
        type: 'sine',
        attack: 0.028,
        gain: 0.44,
      },
    ],
  },
  gentle_beep: {
    severity: 'warning',
    intervalMs: 5400,
    filterFreq: 1500,
    steps: [
      {
        delay: 0,
        freq: 440.0,
        duration: 0.34,
        type: 'sine',
        harmonicRatio: 2,
        harmonicType: 'sine',
        harmonicGain: 0.12,
        attack: 0.028,
        gain: 0.42,
      },
    ],
  },
  notification: {
    severity: 'notification',
    intervalMs: 0,
    filterFreq: 2000,
    steps: [
      {
        delay: 0,
        freq: 587.33,
        duration: 0.11,
        type: 'sine',
        attack: 0.014,
        gain: 0.42,
      },
      {
        delay: 0.13,
        freq: 880.0,
        duration: 0.18,
        type: 'sine',
        attack: 0.014,
        gain: 0.42,
      },
    ],
  },
});

const ASSET_BY_MODE = Object.freeze({
  critical: '/sounds/critical.mp3',
  warning: '/sounds/warning.mp3',
  notification: '/sounds/notification.mp3',
});

const MAX_DEBUG_EVENTS = 60;

function resolveSoundConfig(patternId, assetKind = 'notification') {
  if (ALARM_AUDIO_ASSETS[patternId]) {
    return ALARM_AUDIO_ASSETS[patternId];
  }
  const fallbackPattern = ALARM_AUDIO_PATTERNS[patternId] ? patternId : 'clinical_pulse';
  return {
    severity: assetKind,
    assetUrl: ASSET_BY_MODE[assetKind] || ASSET_BY_MODE.notification,
    fallbackPattern,
    intervalMs: ALARM_AUDIO_PATTERNS[fallbackPattern]?.intervalMs ?? 2000,
    volumeScale: assetKind === 'critical' ? 1.0 : 0.78,
  };
}

function computeMasterGain(volume) {
  const clamped = Math.min(1, Math.max(0.05, Number(volume) || 0.75));
  return Math.pow(clamped, 1.35) * 0.48;
}

function computeHtmlAudioVolume(volume, volumeScale = 1.0) {
  const clamped = Math.min(1, Math.max(0.05, Number(volume) || 0.75));
  return Math.min(1, Math.max(0.05, clamped * volumeScale));
}

export class SingleChannelAlarmAudio {
  constructor() {
    this.ctx = null;
    this.masterGain = null;
    this.compressor = null;
    this.loopTimer = null;
    this.activeOscillators = new Set();
    this.activeCleanupNodes = new Set();
    this.audioElements = new Map();
    this.failedAssets = new Set();
    this.activeAudio = null;
    this.currentChannel = null; // { mode, patternId, volume, alarmId, lifecycleState }
    this.audioBlocked = false;
    this.audioError = '';
    this.blockedListeners = new Set();
    this.errorListeners = new Set();
    this.unlockBound = false;
    this.passiveHandler = null;
    this.playbackToken = 0;
    this.recentEvents = [];
  }

  logEvent(event, details = {}, level = 'info') {
    const entry = {
      timestamp: new Date().toISOString(),
      event,
      alarmId: details.alarmId ?? this.currentChannel?.alarmId ?? null,
      lifecycleState: details.lifecycleState ?? this.currentChannel?.lifecycleState ?? null,
      selectedSound: details.selectedSound ?? this.currentChannel?.patternId ?? null,
      ...details,
    };

    this.recentEvents.push(entry);
    if (this.recentEvents.length > MAX_DEBUG_EVENTS) {
      this.recentEvents.shift();
    }

    if (typeof console !== 'undefined') {
      const fn =
        level === 'warn' && typeof console.warn === 'function'
          ? console.warn
          : typeof console.info === 'function'
            ? console.info
            : console.log;
      if (typeof fn === 'function') {
        fn.call(console, '[alarm-audio]', entry);
      }
    }
  }

  getDebugEvents() {
    return [...this.recentEvents];
  }

  subscribeBlockedState(fn) {
    this.blockedListeners.add(fn);
    fn(this.audioBlocked);
    return () => this.blockedListeners.delete(fn);
  }

  subscribeErrorState(fn) {
    this.errorListeners.add(fn);
    fn(this.audioError);
    return () => this.errorListeners.delete(fn);
  }

  setBlockedState(nextBlocked) {
    if (this.audioBlocked === nextBlocked) return;
    this.audioBlocked = nextBlocked;
    for (const fn of this.blockedListeners) {
      fn(nextBlocked);
    }
  }

  setErrorState(nextError) {
    const normalized = nextError || '';
    if (this.audioError === normalized) return;
    this.audioError = normalized;
    for (const fn of this.errorListeners) {
      fn(normalized);
    }
  }

  ensureContext() {
    if (typeof window === 'undefined') return null;
    const AudioCtx = window.AudioContext || window.webkitAudioContext;
    if (!AudioCtx) return null;
    if (!this.ctx) {
      this.ctx = new AudioCtx();
      this.masterGain = this.ctx.createGain();
      this.masterGain.gain.setValueAtTime(
        computeMasterGain(this.currentChannel?.volume ?? 0.75),
        this.ctx.currentTime
      );
      if (typeof this.ctx.createDynamicsCompressor === 'function') {
        this.compressor = this.ctx.createDynamicsCompressor();
        this.compressor.threshold.setValueAtTime(-16, this.ctx.currentTime);
        this.compressor.knee.setValueAtTime(12, this.ctx.currentTime);
        this.compressor.ratio.setValueAtTime(4, this.ctx.currentTime);
        this.compressor.attack.setValueAtTime(0.005, this.ctx.currentTime);
        this.compressor.release.setValueAtTime(0.15, this.ctx.currentTime);
        this.masterGain.connect(this.compressor);
        this.compressor.connect(this.ctx.destination);
      } else {
        this.masterGain.connect(this.ctx.destination);
      }
    }
    return this.ctx;
  }

  updateMasterVolume(volume, volumeScale = 1.0) {
    if (this.activeAudio) {
      try {
        this.activeAudio.volume = computeHtmlAudioVolume(volume, volumeScale);
      } catch {
        // Ignore read-only volume implementations
      }
    }
    if (!this.ctx || !this.masterGain) return;
    const target = computeMasterGain(volume);
    if (typeof this.masterGain.gain.setTargetAtTime === 'function') {
      this.masterGain.gain.setTargetAtTime(target, this.ctx.currentTime, 0.02);
    } else {
      this.masterGain.gain.setValueAtTime(target, this.ctx.currentTime);
    }
  }

  bindPassiveAutoUnlock() {
    if (this.unlockBound || typeof window === 'undefined') return;
    this.unlockBound = true;

    this.passiveHandler = () => {
      const ctx = this.ensureContext();
      if (ctx && ctx.state === 'suspended') {
        ctx.resume().then(
          () => {
            if (ctx.state === 'running' && !this.audioBlocked) {
              // AudioContext unlocked silently on real user gesture; no sound played while idle
            }
          },
          () => {}
        );
      }

      if (this.audioBlocked) {
        this.unlockAudio();
      } else if (ctx && ctx.state === 'running') {
        // Pre-warm audio elements safely only if nothing blocked
        this.unbindPassiveAutoUnlock();
      }
    };

    window.addEventListener('click', this.passiveHandler, { capture: true, passive: true });
    window.addEventListener('pointerdown', this.passiveHandler, { capture: true, passive: true });
    window.addEventListener('keydown', this.passiveHandler, { capture: true, passive: true });
  }

  unbindPassiveAutoUnlock() {
    if (!this.unlockBound || typeof window === 'undefined' || !this.passiveHandler) return;
    window.removeEventListener('click', this.passiveHandler, true);
    window.removeEventListener('pointerdown', this.passiveHandler, true);
    window.removeEventListener('keydown', this.passiveHandler, true);
    this.passiveHandler = null;
    this.unlockBound = false;
  }

  attachUnlockGesture() {
    this.bindPassiveAutoUnlock();
  }

  async unlockAudio() {
    const wasBlockedOrSuspended =
      this.audioBlocked || (this.ctx ? this.ctx.state === 'suspended' : false);
    this.failedAssets.clear();

    const ctx = this.ensureContext();
    let resumePromise = null;
    if (ctx && ctx.state === 'suspended') {
      resumePromise = ctx.resume().catch(() => {});
    }

    // Trigger active alarm synchronously inside the user-gesture frame BEFORE awaiting
    // so Chrome grants transient user activation to HTMLMediaElement.play().
    let htmlPlayPromise = null;
    if (this.currentChannel && (wasBlockedOrSuspended || !this.loopTimer)) {
      this.playbackToken += 1;
      htmlPlayPromise = this.scheduleCurrentChannel();
    }

    if (resumePromise) {
      await resumePromise;
    }

    let unlocked = ctx ? ctx.state === 'running' : true;
    if (htmlPlayPromise && typeof htmlPlayPromise.then === 'function') {
      const result = await htmlPlayPromise.catch(() => ({ ok: false, blocked: true }));
      if (result?.blocked) {
        unlocked = false;
      } else if (result?.ok) {
        unlocked = true;
      }
    }

    this.setBlockedState(!unlocked);
    if (!unlocked) {
      this.attachUnlockGesture();
    }
    return unlocked;
  }

  stopActiveNodes() {
    for (const osc of this.activeOscillators) {
      try {
        osc.stop();
      } catch {
        // Ignore already stopped oscillators
      }
      try {
        osc.disconnect();
      } catch {
        // Ignore already disconnected nodes
      }
    }
    this.activeOscillators.clear();

    for (const node of this.activeCleanupNodes) {
      try {
        node.disconnect();
      } catch {
        // Ignore
      }
    }
    this.activeCleanupNodes.clear();

    if (this.activeAudio) {
      const prev = this.activeAudio;
      this.activeAudio = null;
      try {
        prev.pause();
        prev.currentTime = 0;
      } catch {
        // Ignore
      }
    }
  }

  getOrCreateAudioElement(assetUrl) {
    if (typeof window === 'undefined' || typeof window.Audio !== 'function') {
      return null;
    }
    let audio = this.audioElements.get(assetUrl);
    if (!audio) {
      audio = new window.Audio(assetUrl);
      audio.preload = 'auto';
      audio.addEventListener?.('ended', () => {
        this.logEvent('audio_ended', {
          assetUrl,
          readyState: audio.readyState ?? null,
          paused: audio.paused ?? true,
        });
        if (this.activeAudio === audio) {
          this.activeAudio = null;
        }
      });
      audio.addEventListener?.('error', () => {
        this.failedAssets.add(assetUrl);
        if (this.activeAudio === audio) {
          this.activeAudio = null;
        }
        this.logEvent(
          'audio_play_rejected',
          {
            assetUrl,
            errorName: 'MediaError',
            errorMessage: 'HTMLAudioElement fired error event while loading asset',
            readyState: audio.readyState ?? null,
            networkState: audio.networkState ?? null,
          },
          'warn'
        );
        this.setErrorState(
          `Unable to load ${assetUrl}. Using built-in Web Audio synthesis fallback.`
        );
      });
      this.audioElements.set(assetUrl, audio);
    }
    return audio;
  }

  playPatternOnce(patternId, volume = 0.75, assetKind = 'notification', meta = {}) {
    const config = resolveSoundConfig(patternId, assetKind);
    const alarmId = meta.alarmId ?? this.currentChannel?.alarmId ?? null;
    const lifecycleState = meta.lifecycleState ?? this.currentChannel?.lifecycleState ?? null;

    // Bump token before stopping any in-flight play so superseded promises are cleanly ignored
    this.playbackToken += 1;
    const token = this.playbackToken;

    // 1. Primary path: local MP3 audio file in public/sounds/*.mp3
    if (!this.failedAssets.has(config.assetUrl)) {
      const audio = this.getOrCreateAudioElement(config.assetUrl);
      if (audio) {
        try {
          this.stopActiveNodes();
          audio.currentTime = 0;
          audio.volume = computeHtmlAudioVolume(volume, config.volumeScale);
          this.activeAudio = audio;

          this.logEvent('audio_play_called', {
            alarmId,
            lifecycleState,
            selectedSound: patternId,
            assetUrl: config.assetUrl,
            readyState: audio.readyState ?? null,
            paused: audio.paused ?? null,
            networkState: audio.networkState ?? null,
            audioContextState: this.ctx?.state ?? 'uninitialized',
          });

          const playPromise = audio.play();
          if (playPromise && typeof playPromise.then === 'function') {
            return playPromise.then(
              () => {
                if (token === this.playbackToken) {
                  this.setBlockedState(false);
                  this.setErrorState('');
                  this.logEvent('audio_play_resolved', {
                    alarmId,
                    lifecycleState,
                    selectedSound: patternId,
                    assetUrl: config.assetUrl,
                    backend: 'html_audio',
                  });
                }
                return { ok: true, blocked: false };
              },
              (err) => {
                if (token !== this.playbackToken) {
                  // Superseded by a newer play() or stopAll() call (expected AbortError from pause)
                  if (this.activeAudio === audio) {
                    this.activeAudio = null;
                  }
                  return { ok: false, blocked: false, superseded: true };
                }

                if (this.activeAudio === audio) {
                  this.activeAudio = null;
                }

                const errorName = err?.name || 'PlaybackError';
                const errorMessage = err?.message || 'HTMLAudio playback rejected';
                this.logEvent(
                  'audio_play_rejected',
                  {
                    alarmId,
                    lifecycleState,
                    selectedSound: patternId,
                    assetUrl: config.assetUrl,
                    errorName,
                    errorMessage,
                    readyState: audio.readyState ?? null,
                    paused: audio.paused ?? null,
                    audioContextState: this.ctx?.state ?? 'uninitialized',
                  },
                  'warn'
                );

                if (errorName === 'AbortError') {
                  // Never blacklist an MP3 asset just because a play() request was aborted
                  return { ok: false, blocked: false, aborted: true };
                }

                if (errorName === 'NotAllowedError') {
                  // If Web Audio AudioContext is ALREADY unlocked from earlier user interaction,
                  // immediately play the critical/warning tone via Web Audio so the nurse hears it!
                  if (this.ctx && this.ctx.state === 'running') {
                    this.setBlockedState(false);
                    this.playWebAudioFallback(config.fallbackPattern, volume, token, {
                      alarmId,
                      lifecycleState,
                      selectedSound: patternId,
                    });
                    return { ok: true, blocked: false, fallback: 'web_audio' };
                  }
                  this.setBlockedState(true);
                  this.attachUnlockGesture();
                  return { ok: false, blocked: true, errorName };
                }

                this.failedAssets.add(config.assetUrl);
                this.setErrorState(
                  `Audio file ${config.assetUrl} could not play (${errorMessage}). Using synthesized fallback.`
                );
                this.playWebAudioFallback(config.fallbackPattern, volume, token, {
                  alarmId,
                  lifecycleState,
                  selectedSound: patternId,
                });
                return { ok: true, blocked: false, fallback: 'web_audio' };
              }
            );
          }

          this.setBlockedState(false);
          this.setErrorState('');
          this.logEvent('audio_play_resolved', {
            alarmId,
            lifecycleState,
            selectedSound: patternId,
            assetUrl: config.assetUrl,
            backend: 'html_audio',
          });
          return Promise.resolve({ ok: true, blocked: false });
        } catch (err) {
          if (this.activeAudio === audio) {
            this.activeAudio = null;
          }
          const errorName = err?.name || 'PlaybackError';
          const errorMessage = err?.message || 'HTMLAudio throw';
          this.logEvent(
            'audio_play_rejected',
            {
              alarmId,
              lifecycleState,
              selectedSound: patternId,
              assetUrl: config.assetUrl,
              errorName,
              errorMessage,
            },
            'warn'
          );
          if (errorName !== 'AbortError') {
            this.failedAssets.add(config.assetUrl);
            this.setErrorState(
              `Audio file ${config.assetUrl} failed (${errorMessage}). Using synthesized fallback.`
            );
          }
        }
      }
    }

    // 2. Fallback path: local Web Audio API synthesis (no external dependencies)
    this.playWebAudioFallback(config.fallbackPattern, volume, token, {
      alarmId,
      lifecycleState,
      selectedSound: patternId,
    });
    return Promise.resolve();
  }

  playWebAudioFallback(
    fallbackPattern,
    volume,
    token = this.playbackToken,
    meta = {}
  ) {
    const spec = ALARM_AUDIO_PATTERNS[fallbackPattern] || ALARM_AUDIO_PATTERNS.clinical_pulse;
    const ctx = this.ensureContext();
    if (!ctx) return;

    this.updateMasterVolume(volume);

    if (ctx.state === 'suspended') {
      this.logEvent(
        'audio_play_rejected',
        {
          alarmId: meta.alarmId ?? null,
          lifecycleState: meta.lifecycleState ?? null,
          selectedSound: meta.selectedSound ?? fallbackPattern,
          errorName: 'NotAllowedError',
          errorMessage: 'Web Audio AudioContext suspended awaiting user gesture',
          audioContextState: ctx.state,
        },
        'warn'
      );
      this.setBlockedState(true);
      this.attachUnlockGesture();
      ctx.resume().then(
        () => {
          if (ctx.state === 'running') {
            this.setBlockedState(false);
            if (token === this.playbackToken) {
              this.renderWebAudioSteps(ctx, spec, volume);
              this.logEvent('audio_play_resolved', {
                alarmId: meta.alarmId ?? null,
                lifecycleState: meta.lifecycleState ?? null,
                selectedSound: meta.selectedSound ?? fallbackPattern,
                backend: 'web_audio',
              });
            }
          }
        },
        () => {
          this.setBlockedState(true);
          this.attachUnlockGesture();
        }
      );
      return;
    }

    this.setBlockedState(false);
    this.renderWebAudioSteps(ctx, spec, volume);
    this.logEvent('audio_play_resolved', {
      alarmId: meta.alarmId ?? null,
      lifecycleState: meta.lifecycleState ?? null,
      selectedSound: meta.selectedSound ?? fallbackPattern,
      backend: 'web_audio',
    });
  }

  renderWebAudioSteps(ctx, spec, volume) {
    this.stopActiveNodes();
    this.updateMasterVolume(volume);

    const outputNode = this.masterGain || ctx.destination;
    const busFilter =
      typeof ctx.createBiquadFilter === 'function' ? ctx.createBiquadFilter() : null;
    if (busFilter) {
      busFilter.type = 'lowpass';
      busFilter.frequency.setValueAtTime(spec.filterFreq || 2600, ctx.currentTime);
      busFilter.Q.setValueAtTime(0.7, ctx.currentTime);
      busFilter.connect(outputNode);
      this.activeCleanupNodes.add(busFilter);
    }
    const targetNode = busFilter || outputNode;
    const baseTime = ctx.currentTime + 0.02;

    for (const step of spec.steps) {
      const start = baseTime + step.delay;
      const stop = start + step.duration;
      const attack = Math.min(step.attack ?? 0.012, step.duration * 0.35);
      const holdEnd = Math.max(start + attack + 0.005, stop - Math.min(0.055, step.duration * 0.4));
      const peakGain = Math.max(0.01, step.gain ?? 0.8);

      const envGain = ctx.createGain();
      envGain.gain.setValueAtTime(0.0001, start);
      envGain.gain.linearRampToValueAtTime(peakGain, start + attack);
      envGain.gain.setValueAtTime(peakGain, holdEnd);
      envGain.gain.exponentialRampToValueAtTime(0.0001, stop);
      envGain.connect(targetNode);
      this.activeCleanupNodes.add(envGain);

      const mainOsc = ctx.createOscillator();
      mainOsc.type = step.type || 'sine';
      mainOsc.frequency.setValueAtTime(step.freq, start);
      mainOsc.connect(envGain);
      mainOsc.start(start);
      mainOsc.stop(stop + 0.015);
      this.activeOscillators.add(mainOsc);
      mainOsc.onended = () => {
        this.activeOscillators.delete(mainOsc);
        try {
          mainOsc.disconnect();
          envGain.disconnect();
        } catch {
          // Ignore
        }
      };

      if (step.harmonicRatio && step.harmonicGain) {
        const harmOsc = ctx.createOscillator();
        const harmGain = ctx.createGain();
        harmOsc.type = step.harmonicType || 'sine';
        harmOsc.frequency.setValueAtTime(step.freq * step.harmonicRatio, start);
        harmGain.gain.setValueAtTime(step.harmonicGain, start);
        harmOsc.connect(harmGain);
        harmGain.connect(envGain);
        harmOsc.start(start);
        harmOsc.stop(stop + 0.015);
        this.activeOscillators.add(harmOsc);
        this.activeCleanupNodes.add(harmGain);
        harmOsc.onended = () => {
          this.activeOscillators.delete(harmOsc);
          try {
            harmOsc.disconnect();
            harmGain.disconnect();
          } catch {
            // Ignore
          }
        };
      }
    }
  }

  scheduleCurrentChannel() {
    if (!this.currentChannel) return null;
    if (this.loopTimer) {
      window.clearInterval(this.loopTimer);
      this.loopTimer = null;
    }

    const { mode, patternId, volume, alarmId, lifecycleState } = this.currentChannel;
    const config = resolveSoundConfig(patternId, mode);
    const playPromise = this.playPatternOnce(patternId, volume, mode, {
      alarmId,
      lifecycleState,
    });

    if (config.intervalMs > 0) {
      this.loopTimer = window.setInterval(() => {
        if (!this.currentChannel) return;
        this.playPatternOnce(
          this.currentChannel.patternId,
          this.currentChannel.volume,
          this.currentChannel.mode,
          {
            alarmId: this.currentChannel.alarmId,
            lifecycleState: this.currentChannel.lifecycleState,
          }
        );
      }, config.intervalMs);
    }

    return playPromise;
  }

  startAlarmChannel({
    mode,
    patternId,
    volume,
    alarmId = null,
    lifecycleState = 'active',
  }) {
    const prev = this.currentChannel;
    const samePattern = prev && prev.mode === mode && prev.patternId === patternId;
    const isRunning = Boolean(this.loopTimer);

    if (samePattern && isRunning && !this.audioBlocked) {
      if (prev.volume !== volume) {
        const config = resolveSoundConfig(patternId, mode);
        this.updateMasterVolume(volume, config.volumeScale);
      }
      this.currentChannel = { mode, patternId, volume, alarmId, lifecycleState };
      return;
    }

    const config = resolveSoundConfig(patternId, mode);
    this.logEvent('audio_trigger_requested', {
      alarmId,
      lifecycleState,
      severity: mode,
      selectedSound: patternId,
      assetUrl: config.assetUrl,
    });

    this.playbackToken += 1;
    this.currentChannel = { mode, patternId, volume, alarmId, lifecycleState };
    this.scheduleCurrentChannel();
  }

  stopAll(meta = {}) {
    const prev = this.currentChannel;
    const hadActive = Boolean(
      prev || this.loopTimer || this.activeAudio || this.activeOscillators.size > 0
    );

    this.playbackToken += 1;
    this.currentChannel = null;
    if (this.loopTimer) {
      window.clearInterval(this.loopTimer);
      this.loopTimer = null;
    }
    this.stopActiveNodes();

    if (hadActive) {
      this.logEvent('audio_stopped', {
        alarmId: meta.alarmId ?? prev?.alarmId ?? null,
        lifecycleState: meta.lifecycleState ?? prev?.lifecycleState ?? null,
        selectedSound: prev?.patternId ?? null,
        reason: meta.reason || 'stopped',
      });
    }
  }

  playNotification(volume = 0.65, meta = {}) {
    if (this.currentChannel) return; // Never interrupt active clinical alarm loop
    this.logEvent('audio_trigger_requested', {
      alarmId: meta.alarmId ?? null,
      lifecycleState: meta.lifecycleState ?? 'notification',
      severity: 'notification',
      selectedSound: 'notification',
      assetUrl: ASSET_BY_MODE.notification,
    });
    this.playPatternOnce('notification', volume, 'notification', meta);
  }
}

export const alarmAudio = new SingleChannelAlarmAudio();
