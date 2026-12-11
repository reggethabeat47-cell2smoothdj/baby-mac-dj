import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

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
  }

  final String label;
  final AudioPlayer player = AudioPlayer();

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

  void setVolume(double value) => player.setVolume(value);

  // ---------- Scratching ----------

  /// Thumb goes on the record: it stops.
  void scratchStart() {
    if (!loaded) return;
    touching = true;
    _wasPlaying = player.playing;
    _scratchPos = player.position;
    player.pause();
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

    // Play short bursts of sound at the record's spot, at the hand's speed.
    final handSpeed = dt > 0 ? deltaTurns.abs() * secondsPerTurn / dt : 0.0;
    final now = DateTime.now();
    if (now.difference(_lastSeek).inMilliseconds > 45) {
      _lastSeek = now;
      player.setSpeed(handSpeed.clamp(0.5, 3.0).toDouble());
      player.seek(_scratchPos);
      if (!player.playing) player.play();
    }

    // Hand held still = silence.
    _stillTimer?.cancel();
    _stillTimer = Timer(const Duration(milliseconds: 90), () {
      if (touching) player.pause();
    });
  }

  /// Let go: the record spins back up if it was playing.
  void scratchEnd() {
    if (!touching) return;
    touching = false;
    _stillTimer?.cancel();
    player.pause();
    player.seek(_scratchPos);
    player.setSpeed(rate);
    if (_wasPlaying) player.play();
    notifyListeners();
  }

  @override
  void dispose() {
    _sub?.cancel();
    _stillTimer?.cancel();
    player.dispose();
    super.dispose();
  }
}
