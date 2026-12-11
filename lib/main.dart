import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'deck_controller.dart';
import 'turntable.dart';

const kDeckA = Color(0xFF00E5FF); // electric cyan
const kDeckB = Color(0xFFFF2BD6); // hot magenta
const kCharcoal = Color(0xFF151518);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const BabyMacDjApp());
}

class BabyMacDjApp extends StatelessWidget {
  const BabyMacDjApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Baby Mac DJ',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B0B0D),
        colorScheme: const ColorScheme.dark(primary: kDeckA, secondary: kDeckB),
      ),
      home: const DjScreen(),
    );
  }
}

class DjScreen extends StatefulWidget {
  const DjScreen({super.key});

  @override
  State<DjScreen> createState() => _DjScreenState();
}

class _DjScreenState extends State<DjScreen> {
  final deckA = DeckController('A');
  final deckB = DeckController('B');
  double xfade = 0.5; // 0 = all A, 1 = all B
  double volA = 1, volB = 1; // each deck's volume fader
  int portraitDeck = 0;

  @override
  void initState() {
    super.initState();
    _applyXfade();
  }

  void _applyXfade() {
    deckA.setVolume(volA * math.cos(xfade * math.pi / 2));
    deckB.setVolume(volB * math.sin(xfade * math.pi / 2));
  }

  @override
  void dispose() {
    deckA.dispose();
    deckB.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: OrientationBuilder(
          builder: (context, o) =>
              o == Orientation.portrait ? _portrait() : _landscape(),
        ),
      ),
    );
  }

  // Phone upright: one turntable, flip between A and B.
  Widget _portrait() {
    final isA = portraitDeck == 0;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            children: [
              const Text('BABY MAC DJ',
                  style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2)),
              const Spacer(),
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 0, label: Text('A')),
                  ButtonSegment(value: 1, label: Text('B')),
                ],
                selected: {portraitDeck},
                onSelectionChanged: (s) => setState(() => portraitDeck = s.first),
              ),
            ],
          ),
        ),
        Expanded(
          child: DeckView(
            key: ValueKey(portraitDeck),
            deck: isA ? deckA : deckB,
            glow: isA ? kDeckA : kDeckB,
          ),
        ),
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('Turn sideways for both decks + mixer',
              style: TextStyle(color: Colors.white38, fontSize: 12)),
        ),
      ],
    );
  }

  // Phone sideways: both decks and the mixer.
  Widget _landscape() {
    return Row(
      children: [
        Expanded(child: DeckView(deck: deckA, glow: kDeckA)),
        SizedBox(
          width: 170,
          child: MixerPanel(
            value: xfade,
            volA: volA,
            volB: volB,
            onChanged: (v) => setState(() {
              xfade = v;
              _applyXfade();
            }),
            onVolA: (v) => setState(() {
              volA = v;
              _applyXfade();
            }),
            onVolB: (v) => setState(() {
              volB = v;
              _applyXfade();
            }),
          ),
        ),
        Expanded(child: DeckView(deck: deckB, glow: kDeckB)),
      ],
    );
  }
}

class DeckView extends StatelessWidget {
  const DeckView({super.key, required this.deck, required this.glow});

  final DeckController deck;
  final Color glow;

  String _fmt(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: deck,
      builder: (context, _) => Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(
                    border: Border.all(color: glow),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text('DECK ${deck.label}',
                      style: TextStyle(
                          color: glow, fontSize: 11, fontWeight: FontWeight.w800)),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    deck.error ?? deck.title ?? 'Tap the music button to load a song',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        color: deck.error != null ? Colors.redAccent : Colors.white70,
                        fontSize: 13),
                  ),
                ),
                StreamBuilder<Duration>(
                  stream: deck.player.positionStream,
                  builder: (context, snap) => Text(
                    _fmt(snap.data ?? Duration.zero),
                    style: TextStyle(color: glow, fontFeatures: const [
                      FontFeature.tabularFigures()
                    ]),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(child: Center(child: Turntable(deck: deck, glow: glow))),
            const SizedBox(height: 8),
            Row(
              children: [
                GlowButton(
                  icon: deck.playing ? Icons.pause : Icons.play_arrow,
                  glow: glow,
                  onTap: deck.togglePlay,
                ),
                const SizedBox(width: 8),
                GlowButton(
                    label: 'CUE', glow: glow, onTap: deck.cue),
                const SizedBox(width: 8),
                GlowButton(
                    icon: Icons.library_music, glow: glow, onTap: deck.pickSong),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onDoubleTap: () => deck.setPitch(0),
                        child: Text(
                          'PITCH ${deck.pitch >= 0 ? '+' : ''}${(deck.pitch * 100).toStringAsFixed(1)}%',
                          style: const TextStyle(fontSize: 11, color: Colors.white60),
                        ),
                      ),
                      SliderTheme(
                        data: SliderTheme.of(context).copyWith(
                          trackHeight: 4,
                          activeTrackColor: glow,
                          thumbColor: glow,
                          inactiveTrackColor: Colors.white12,
                        ),
                        child: Slider(
                          min: -0.16,
                          max: 0.16,
                          value: deck.pitch,
                          onChanged: deck.setPitch,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class MixerPanel extends StatelessWidget {
  const MixerPanel({
    super.key,
    required this.value,
    required this.onChanged,
    required this.volA,
    required this.volB,
    required this.onVolA,
    required this.onVolB,
  });

  final double value, volA, volB;
  final ValueChanged<double> onChanged, onVolA, onVolB;

  Widget _fader(BuildContext context, String name, Color color, double v,
      ValueChanged<double> onChanged) {
    return Column(
      children: [
        Expanded(
          child: RotatedBox(
            quarterTurns: 3,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 5,
                activeTrackColor: color,
                thumbColor: color,
                inactiveTrackColor: Colors.white12,
              ),
              child: Slider(value: v, onChanged: onChanged),
            ),
          ),
        ),
        Text(name, style: TextStyle(color: color, fontWeight: FontWeight.w900)),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 12),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: kCharcoal,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white10),
      ),
      child: Column(
        children: [
          const Text('BABY MAC',
              style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2)),
          const Text('STUDIOS',
              style: TextStyle(fontSize: 10, letterSpacing: 4, color: Colors.white54)),
          const SizedBox(height: 6),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                _fader(context, 'A', kDeckA, volA, onVolA),
                _fader(context, 'B', kDeckB, volB, onVolB),
              ],
            ),
          ),
          const Text('CROSSFADER',
              style: TextStyle(fontSize: 10, letterSpacing: 2, color: Colors.white54)),
          Row(
            children: [
              const Text('A', style: TextStyle(color: kDeckA, fontWeight: FontWeight.w900)),
              Expanded(
                child: GestureDetector(
                  onDoubleTap: () => onChanged(0.5),
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 6,
                      activeTrackColor: kDeckA,
                      inactiveTrackColor: kDeckB,
                      thumbColor: Colors.white,
                    ),
                    child: Slider(value: value, onChanged: onChanged),
                  ),
                ),
              ),
              const Text('B', style: TextStyle(color: kDeckB, fontWeight: FontWeight.w900)),
            ],
          ),
        ],
      ),
    );
  }
}

class GlowButton extends StatelessWidget {
  const GlowButton(
      {super.key, this.icon, this.label, required this.glow, required this.onTap});

  final IconData? icon;
  final String? label;
  final Color glow;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFF1A1A1E),
          border: Border.all(color: glow, width: 2),
          boxShadow: [BoxShadow(color: glow.withOpacity(0.5), blurRadius: 14)],
        ),
        alignment: Alignment.center,
        child: icon != null
            ? Icon(icon, color: glow)
            : Text(label ?? '',
                style: TextStyle(
                    color: glow, fontSize: 12, fontWeight: FontWeight.w900)),
      ),
    );
  }
}
