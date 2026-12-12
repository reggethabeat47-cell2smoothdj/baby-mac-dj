import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_soloud/flutter_soloud.dart';

/// Builds the scratch sound (the "wicka-wicka") once and saves it as a
/// short WAV file that loops smoothly. No sound files to download.
class ScratchSound {
  static const int sampleRate = 44100;

  static Future<String> writeWav() async {
    final file = File('${Directory.systemTemp.path}/baby_mac_scratch.wav');
    await file.writeAsBytes(wav(_samples(), sampleRate), flush: true);
    return file.path;
  }

  /// Reads a song and saves it backwards (mono), so pulling the record
  /// back plays the real song in reverse.
  static Future<String> writeReversed(
      String songPath, double seconds, String name) async {
    const rate = 22050;
    final samples = await SoLoud.instance.readSamplesFromFile(
        songPath, (seconds * rate).round(),
        average: true);
    final n = samples.length;
    final pcm = Int16List(n);
    for (var i = 0; i < n; i++) {
      final v = samples[n - 1 - i];
      pcm[i] = v.isNaN ? 0 : (v * 32767).round().clamp(-32768, 32767).toInt();
    }
    final file = File('${Directory.systemTemp.path}/baby_mac_reverse_$name.wav');
    await file.writeAsBytes(wav(pcm, rate), flush: true);
    return file.path;
  }

  static Int16List _samples() {
    const n = sampleRate; // one second, loops seamlessly
    final rnd = math.Random(7);
    final noise = Float64List(n);
    for (var i = 0; i < n; i++) {
      noise[i] = rnd.nextDouble() * 2 - 1;
    }

    final raw = Float64List(n);
    double lp = 0, lastNoise = 0;
    // Run twice so the filters are warmed up and the loop joins with no click.
    for (var pass = 0; pass < 2; pass++) {
      for (var i = 0; i < n; i++) {
        final t = i / sampleRate;
        double saw(double f) => 2 * ((f * t) % 1.0) - 1;
        // Buzzy, voice-like tone.
        final tone = 0.5 * saw(220) + 0.3 * saw(222) + 0.2 * saw(330);
        // "Wah" that opens and closes 4 times a second: wick-a, wick-a.
        final wah = 0.5 - 0.5 * math.cos(2 * math.pi * 4 * t);
        lp += (0.02 + 0.25 * wah) * (tone - lp);
        // A little vinyl grit.
        final grit = noise[i] - lastNoise;
        lastNoise = noise[i];
        raw[i] = (lp * 0.9 + grit * 0.12 * (0.3 + 0.7 * wah)) *
            (0.35 + 0.65 * wah);
      }
    }

    var peak = 0.0;
    for (final v in raw) {
      peak = math.max(peak, v.abs());
    }
    final scale = peak > 0 ? 0.85 * 32767 / peak : 0.0;
    final out = Int16List(n);
    for (var i = 0; i < n; i++) {
      out[i] = (raw[i] * scale).round().clamp(-32768, 32767).toInt();
    }
    return out;
  }

  /// Turns raw sound into WAV file bytes (mono, 16-bit).
  static Uint8List wav(Int16List pcm, int rate) {
    final dataBytes = pcm.length * 2;
    final b = ByteData(44 + dataBytes);
    void str(int o, String s) {
      for (var i = 0; i < s.length; i++) {
        b.setUint8(o + i, s.codeUnitAt(i));
      }
    }

    str(0, 'RIFF');
    b.setUint32(4, 36 + dataBytes, Endian.little);
    str(8, 'WAVE');
    str(12, 'fmt ');
    b.setUint32(16, 16, Endian.little);
    b.setUint16(20, 1, Endian.little); // plain PCM
    b.setUint16(22, 1, Endian.little); // mono
    b.setUint32(24, rate, Endian.little);
    b.setUint32(28, rate * 2, Endian.little);
    b.setUint16(32, 2, Endian.little);
    b.setUint16(34, 16, Endian.little);
    str(36, 'data');
    b.setUint32(40, dataBytes, Endian.little);
    for (var i = 0; i < pcm.length; i++) {
      b.setInt16(44 + i * 2, pcm[i], Endian.little);
    }
    return b.buffer.asUint8List();
  }
}
