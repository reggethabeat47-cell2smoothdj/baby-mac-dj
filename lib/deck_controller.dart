import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import 'scratch_sound.dart';

/// One deck: a song, a player, a pitch setting, and the scratch logic.
class DeckController extends ChangeNotifier {
  DeckController(this.label) {
    _sub = player.playerStateStream.listen((s) {
      if (s.processingState == ProcessingState.completed) {
        player.pause();
        player.seek(Duration.zero);
      }
      notifyListeners();
    });
    _loadScratchSound();
  }

  final String label;
  final AudioPlayer player = AudioPlayer();

  /// Second player that makes the scratch sound while your thumb moves the record.
  final AudioPlayer scratchFx = AudioPlayer();

  /// Plays the backwards copy of the song when you pull the record back.
  final AudioPlayer reversePlayer = AudioPlayer();
  bool _revReady = false;
  int _loadId = 0;
  static Future<String>? _scratchFile;
  bool _fxReady = false;
  double _volume = 1;
  double _handSpeed = 0; // smoothed: + forward / - back, 1.0 = normal speed

  /// Seconds of music in one full turn of the record (33 1/3 RPM).
  static const double secondsPerTurn = 60 / (100 / 3);

  String? title;
  String? error;
  double pitch = 0; // -0.16 .. +0.16 (that's -16% .. +16%)
  bool touching = false;

  bool _wasPlaying = false;
  Duration _scratchPos = Duration.zero;
  DateTime _lastSeek = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _stillTimer;
  StreamSubscription<PlayerState>? _sub;

  bool get loaded => title != null;
  bool get playing => player.playing;
  double get rate => 1 + pitch;

  /// How many turns the record has spun - drives the spinning platter.
  double get turns {
    final pos = touching ? _scratchPos : player.position;
    return pos.inMilliseconds / 1000 / secondsPerTurn;
  }

  /// Pick a song that's already on the phone.
  Future<void> pickSong() async {
    try {
      final result = await FilePicker.platform.pickFiles(type: FileType.audio);
      final file = result?.files.single;
      if (file == null || file.path == null) return;
      await player.stop();
      await player.setFilePath(file.path!);
      await player.setSpeed(rate);
      title = file.name.replaceAll(RegExp(r'\.[^.]+$'), '');
      error = null;
      _prepareReverse(file.path!);
    } catch (e) {
      error = "Couldn't load that song";
    }
    notifyListeners();
  }

  void togglePlay() {
    if (!loaded) return;
    if (player.playing) {
      player.pause();
    } else {
      player.play(); // completes when paused, so don't await it
    }
    notifyListeners();
  }

  Duration cuePoint = Duration.zero;

  /// Cue: when stopped, marks this spot. When playing, jumps back to it and stops.
  void cue() {
    if (!loaded) return;
    if (player.playing) {
      player.pause();
      player.seek(cuePoint);
    } else {
      cuePoint = player.position;
    }
    notifyListeners();
  }

  void setPitch(double value) {
    pitch = value;
    if (!touching) player.setSpeed(rate);
    notifyListeners();
  }

  void setVolume(double value) {
    _volume = value;
    player.setVolume(value);
    reversePlayer.setVolume(value);
  }

  /// Makes a backwards copy of the song so pulling back plays it in reverse.
  Future<void> _prepareReverse(String path) async {
    final id = ++_loadId;
    _revReady = false;
    try {
      final secs = (player.duration?.inMilliseconds ?? 0) / 1000;
      if (secs <= 0) return;
      final revPath = await ScratchSound.writeReversed(path, secs, '$label$id');
      if (id != _loadId) return;
      await reversePlayer.setFilePath(revPath);
      if (id != _loadId) return;
      _revReady = true;
    } catch (_) {
      _revReady = false; // falls back to the wicka sound
    }
  }

  Future<void> _loadScratchSound() async {
    try {
      final path = await (_scratchFile ??= ScratchSound.writeWav());
      await scratchFx.setFilePath(path);
      await scratchFx.setLoopMode(LoopMode.one);
      await scratchFx.setVolume(0);
      _fxReady = true;
    } catch (_) {
      _fxReady = false;
    }
  }

  /// Fire off an audio call without waiting, and ignore hiccups.
  static void _go(Future<void> f) => unawaited(f.catchError((_) {}));

  // ---------- Scratching ----------

  /// Thumb goes on the record: it stops.
  void scratchStart() {
    if (!loaded) return;
    touching = true;
    _wasPlaying = player.playing;
    _scratchPos = player.position;
    _handSpeed = 0;
    player.pause();
    if (_fxReady) {
      // Start the scratch loop silently so it's ready the instant you move.
      _go(scratchFx.setVolume(0));
      _go(scratchFx.play());
    }
    notifyListeners();
  }

  /// Finger moved the record. [deltaTurns] is + forward / - back,
  /// [dt] is seconds since the last move.
  void scratchMove(double deltaTurns, double dt) {
    if (!touching) return;
    var ms = _scratchPos.inMilliseconds +
        (deltaTurns * secondsPerTurn * 1000).round();
    final max = player.duration?.inMilliseconds ?? ms;
    ms = ms.clamp(0, max < 0 ? 0 : max).toInt();
    _scratchPos = Duration(milliseconds: ms);

    // Hand speed: + forward / - back, 1.0 = normal playing speed.
    final speed = dt > 0 ? deltaTurns * secondsPerTurn / dt : 0.0;
    _handSpeed = _handSpeed * 0.5 + speed.clamp(-4.0, 4.0).toDouble() * 0.5;

    final now = DateTime.now();
    if (now.difference(_lastSeek).inMilliseconds > 30) {
      _lastSeek = now;
      _updateScratchSound();
      _updateMusic();
    }

    // Hand held still = silence.
    _stillTimer?.cancel();
    _stillTimer = Timer(const Duration(milliseconds: 80), () {
      if (!touching) return;
      _handSpeed = 0;
      _go(player.pause());
      _go(reversePlayer.pause());
      if (_fxReady) _go(scratchFx.setVolume(0));
    });
  }

  /// The "wicka-wicka": louder and higher the faster your thumb moves.
  void _updateScratchSound() {
    if (!_fxReady) return;
    final s = _handSpeed.abs();
    final level = (s / 1.2).clamp(0.0, 1.0).toDouble();
    // With the real backwards song ready, the wicka is just a little texture.
    final mix = _revReady ? 0.3 : 1.0;
    _go(scratchFx.setVolume(_volume * level * mix));
    _go(scratchFx.setSpeed(s.clamp(0.5, 3.0).toDouble()));
    // Pulling back sounds a little lower, like a real record.
    final tone = s.clamp(0.5, 2.0).toDouble() * (_handSpeed < 0 ? 0.8 : 1.0);
    _go(scratchFx.setPitch(tone));
  }

  /// Pushing forward plays the song along at your hand's speed.
  void _updateMusic() {
    if (_handSpeed > 0.15) {
      _go(reversePlayer.pause());
      final s = _handSpeed.clamp(0.5, 3.0).toDouble();
      _go(player.setSpeed(s));
      _go(player.setPitch(s.clamp(0.5, 2.0).toDouble())); // bends like vinyl
      final drift = (player.position - _scratchPos).inMilliseconds.abs();
      if (!player.playing || drift > 200) _go(player.seek(_scratchPos));
      if (!player.playing) _go(player.play());
    } else if (_handSpeed < -0.15 && _revReady) {
      // Pulling back: the real song plays backwards.
      _go(player.pause());
      final s = (-_handSpeed).clamp(0.5, 3.0).toDouble();
      _go(reversePlayer.setSpeed(s));
      _go(reversePlayer.setPitch(s.clamp(0.5, 2.0).toDouble()));
      final revLen = reversePlayer.duration ?? Duration.zero;
      var target = revLen - _scratchPos;
      if (target < Duration.zero) target = Duration.zero;
      final drift = (reversePlayer.position - target).inMilliseconds.abs();
      if (!reversePlayer.playing || drift > 200) _go(reversePlayer.seek(target));
      if (!reversePlayer.playing) _go(reversePlayer.play());
    } else {
      // Barely moving (or backwards copy not ready): the wicka does the talking.
      _go(player.pause());
      _go(reversePlayer.pause());
    }
  }

  /// Let go: the record spins back up if it was playing.
  void scratchEnd() {
    if (!touching) return;
    touching = false;
    _stillTimer?.cancel();
    _handSpeed = 0;
    if (_fxReady) {
      _go(scratchFx.setVolume(0));
      _go(scratchFx.pause());
    }
    _go(reversePlayer.pause());
    player.pause();
    player.seek(_scratchPos);
    player.setSpeed(rate);
    _go(player.setPitch(1.0));
    if (_wasPlaying) player.play();
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _stillTimer?.cancel();
    player.dispose();
    scratchFx.dispose();
    reversePlayer.dispose();
    super.dispose();
  }
}
