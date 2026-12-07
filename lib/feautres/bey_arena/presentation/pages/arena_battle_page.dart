import 'dart:math' as math;

import 'package:flutter/services.dart';

import '../../di/bey_arena_dependencies.dart';
import '../../engine/model/bey_build.dart';
import '../../engine/stadium/stadium.dart';
import '../../ui/arena_ui.dart';
import '../arena_text.dart';
import '../controller/arena_controller.dart';
import '../controller/arena_progress.dart';
import '../widgets/arena_hud.dart';
import '../widgets/arena_view.dart';

/// What a battle needs (passed as the route's `extra`).
class BattleSetup {
  const BattleSetup({
    required this.teamA,
    required this.teamB,
    this.stadiumId = 'standard',
    this.seed,
    this.onFinished,
  });

  /// The player's team (side 0, X-Dash is theirs).
  final List<BeyBuild> teamA;
  final List<BeyBuild> teamB;
  final String stadiumId;
  final int? seed;

  /// Called once per finished match (rewards, saving). Returns lines for
  /// the result card, such as "+90 XP".
  final Future<List<String>> Function(BattleOutcome outcome)? onFinished;
}

/// The game screen: landscape while open, HUDs left and right, X-Dash
/// bottom-left (thumb), pause top. Falls back to a column on tall screens
/// where the platform ignores orientation (web, desktop).
class ArenaBattlePage extends StatefulWidget {
  const ArenaBattlePage({super.key, required this.setup});
  final BattleSetup? setup;

  @override
  State<ArenaBattlePage> createState() => _ArenaBattlePageState();
}

class _ArenaBattlePageState extends State<ArenaBattlePage> {
  ArenaController? _controller;
  Object? _error;
  bool _launched = false;
  bool _reported = false;
  List<String>? _rewards;

  @override
  void initState() {
    super.initState();
    SystemChrome.setPreferredOrientations(const [
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    _start();
  }

  Future<void> _start() async {
    final s = widget.setup;
    if (s == null || s.teamA.isEmpty || s.teamB.isEmpty) return;
    try {
      final StadiumSpec stadium = await Arena.stadiums.load(s.stadiumId);
      if (!mounted) return;
      setState(() {
        _controller = ArenaController(
          config: Arena.config,
          stadium: stadium,
          teamA: s.teamA,
          teamB: s.teamB,
          seed: s.seed ?? math.Random().nextInt(1 << 30),
          aiSides: const {1},
        )..addListener(_onChange);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _onChange() {
    final c = _controller;
    if (!mounted || c == null || !c.isOver) return;
    setState(() {});
    if (_reported) return;
    _reported = true;
    final report = widget.setup?.onFinished;
    if (report == null) return;
    final mine = c.match.teams[0];
    final active = c.match.activeSlot(0);
    final outcome = BattleOutcome(
      winnerSide: c.winnerSide,
      knockOuts: c.match.teams[1].where((t) => t.out).length,
      fought: [
        for (var i = 0; i < mine.length; i++)
          if (mine[i].out || i == active) mine[i].build.id,
      ],
    );
    report(outcome).then((lines) {
      if (mounted) setState(() => _rewards = lines);
    }, onError: (Object _) {});
  }

  @override
  void dispose() {
    _controller?.removeListener(_onChange);
    _controller?.dispose();
    SystemChrome.setPreferredOrientations(DeviceOrientation.values);
    super.dispose();
  }

  void _again() {
    _controller?.restart(seed: math.Random().nextInt(1 << 30));
    setState(() {
      _launched = false;
      _reported = false;
      _rewards = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final c = _controller;
    if (widget.setup == null ||
        (widget.setup!.teamA.isEmpty || widget.setup!.teamB.isEmpty)) {
      return _Message(text: text.battleMissing);
    }
    if (_error != null) return _Message(text: '$_error');
    if (c == null)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));

    final arena =
        ArenaView(controller: c, imageResolver: Arena.settings.imageResolver);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.space): () => c.requestDash(0),
        const SingleActivator(LogicalKeyboardKey.keyP): c.togglePlay,
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: const Color(0xFF0D111A),
          body: SafeArea(
            child: LayoutBuilder(builder: (context, box) {
              final wide = box.maxWidth >= box.maxHeight;
              final hudW =
                  wide ? math.min(260.0, box.maxWidth * 0.24) : box.maxWidth;
              final hudA = SideHud(
                  controller: c, side: 0, title: text.you, compact: !wide);
              final hudB = SideHud(
                  controller: c, side: 1, title: text.opponent, compact: !wide);
              final dash = XDashButton(controller: c, size: wide ? 84 : 72);
              final body = wide
                  ? Row(children: [
                      SizedBox(
                        width: hudW,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(children: [
                            hudA,
                            const Spacer(),
                            dash,
                          ]),
                        ),
                      ),
                      Expanded(
                          child: Center(
                              child:
                                  AspectRatio(aspectRatio: 1, child: arena))),
                      SizedBox(
                          width: hudW,
                          child: Padding(
                              padding: const EdgeInsets.all(12), child: hudB)),
                    ])
                  : Column(children: [
                      Padding(padding: const EdgeInsets.all(10), child: hudB),
                      Expanded(
                          child: Center(
                              child:
                                  AspectRatio(aspectRatio: 1, child: arena))),
                      Padding(
                        padding: const EdgeInsets.all(10),
                        child: Row(children: [
                          Expanded(child: hudA),
                          const SizedBox(width: 12),
                          dash
                        ]),
                      ),
                    ]);
              return Stack(children: [
                Positioned.fill(child: body),
                Positioned(
                  top: 4,
                  left: wide ? hudW : 4,
                  child: Row(children: [
                    IconButton(
                      tooltip: text.leave,
                      icon: const Icon(Icons.close, color: Colors.white70),
                      onPressed: () => Navigator.maybePop(context),
                    ),
                    ListenableBuilder(
                      listenable: c,
                      builder: (_, __) => IconButton(
                        tooltip: c.playing ? text.pause : text.play,
                        icon: Icon(c.playing ? Icons.pause : Icons.play_arrow,
                            color: Colors.white70),
                        onPressed: _launched && !c.isOver ? c.togglePlay : null,
                      ),
                    ),
                    ListenableBuilder(
                      listenable: c,
                      builder: (_, __) => Text(
                        '${text.round(c.match.round)} · ${c.roundTime.toStringAsFixed(0)} s',
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 12),
                      ),
                    ),
                  ]),
                ),
                if (!_launched)
                  Positioned.fill(
                    child: Center(
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 36, vertical: 18)),
                        onPressed: () {
                          setState(() => _launched = true);
                          c.play();
                        },
                        child: Text(text.launch,
                            style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 2)),
                      ),
                    ),
                  ),
                if (c.isOver)
                  Positioned.fill(
                      child: _Result(
                          controller: c, rewards: _rewards, onAgain: _again)),
              ]);
            }),
          ),
        ),
      ),
    );
  }
}

class _Result extends StatelessWidget {
  const _Result(
      {required this.controller, required this.onAgain, this.rewards});
  final ArenaController controller;
  final VoidCallback onAgain;
  final List<String>? rewards;

  @override
  Widget build(BuildContext context) {
    final text = ArenaText.current;
    final w = controller.winnerSide;
    final title = w == null ? text.draw : (w == 0 ? text.youWin : text.youLose);
    return ColoredBox(
      color: Colors.black54,
      child: Center(
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(title,
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w900)),
              if (rewards case final lines? when lines.isNotEmpty) ...[
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints:
                      const BoxConstraints(maxHeight: 160, maxWidth: 320),
                  child: SingleChildScrollView(
                    child: Column(children: [
                      for (final l in lines)
                        Text(l, textAlign: TextAlign.center)
                    ]),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(mainAxisSize: MainAxisSize.min, children: [
                OutlinedButton(
                    onPressed: () => Navigator.maybePop(context),
                    child: Text(text.leave)),
                const SizedBox(width: 12),
                FilledButton(onPressed: onAgain, child: Text(text.again)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(text, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.maybePop(context),
                child: Text(ArenaText.current.backToArena),
              ),
            ]),
          ),
        ),
      );
}
