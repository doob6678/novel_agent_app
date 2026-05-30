import 'dart:async';

import 'package:flutter/material.dart';

import 'app/bootstrap.dart';
import 'app/novel_agent_app.dart';
import 'core/novel_agent_controller.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NovelAgentBootstrapShell());
}

class NovelAgentBootstrapShell extends StatefulWidget {
  const NovelAgentBootstrapShell({super.key});

  @override
  State<NovelAgentBootstrapShell> createState() =>
      _NovelAgentBootstrapShellState();
}

class _NovelAgentBootstrapShellState extends State<NovelAgentBootstrapShell>
    with WidgetsBindingObserver {
  late final Future<NovelAgentController> _controllerFuture;
  NovelAgentController? _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controllerFuture =
        NovelAgentBootstrap.createController(loadImmediately: false)
          ..then((controller) {
            _controller = controller;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) {
                return;
              }
              unawaited(() async {
                await controller.load(hydrateMessages: false);
                await controller.hydrateActiveConversationMessages();
                await controller.recoverInterruptedGeneration();
              }());
            });
          });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      unawaited(_controller?.flush());
    } else if (state == AppLifecycleState.resumed) {
      final controller = _controller;
      if (controller != null) {
        unawaited(() async {
          await controller.refreshFromRepository();
          await controller.recoverInterruptedGeneration();
        }());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<NovelAgentController>(
      future: _controllerFuture,
      builder: (context, snapshot) {
        if (snapshot.hasData) {
          _controller = snapshot.data;
          return NovelAgentApp(controller: snapshot.data!);
        }
        return const FastBootApp();
      },
    );
  }
}

class FastBootApp extends StatelessWidget {
  const FastBootApp({super.key});

  @override
  Widget build(BuildContext context) {
    const lightBackground = Color(0xFFF0EFEA);
    const darkBackground = Color(0xFF120F0D);
    const warmSurface = Color(0xFF1B1714);
    const warmLine = Color(0xFF3A2C24);
    const warmPrimary = Color(0xFFE0A15A);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.system,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        scaffoldBackgroundColor: lightBackground,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: darkBackground,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFFB9794B),
          brightness: Brightness.dark,
          primary: const Color(0xFFE0A15A),
        ),
      ),
      home: const Scaffold(
        backgroundColor: darkBackground,
        body: SafeArea(
          child: Column(
            children: [
              SizedBox(
                height: 56,
                child: Row(
                  children: [
                    SizedBox(width: 8),
                    Icon(Icons.menu, color: Color(0xFFF2D9BD)),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Novel Agent',
                        style: TextStyle(
                          color: Color(0xFFF2D9BD),
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    _BootPill(width: 74),
                    SizedBox(width: 12),
                  ],
                ),
              ),
              Expanded(
                key: ValueKey('boot-chat-skeleton'),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(12, 8, 12, 8),
                  child: Column(
                    children: [
                      _BootBubble(widthFactor: 0.74, alignRight: false),
                      SizedBox(height: 12),
                      _BootBubble(widthFactor: 0.68, alignRight: true),
                      SizedBox(height: 12),
                      _BootBubble(widthFactor: 0.82, alignRight: false),
                      Spacer(),
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                key: ValueKey('boot-composer-skeleton'),
                decoration: BoxDecoration(
                  color: warmSurface,
                  border: Border(top: BorderSide(color: warmLine)),
                ),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(8, 6, 8, 10),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      SizedBox(
                        width: 38,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _BootIconSquare(),
                            SizedBox(height: 4),
                            _BootIconSquare(),
                          ],
                        ),
                      ),
                      SizedBox(width: 6),
                      Expanded(
                        child: SizedBox(
                          height: 44,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: Color(0xFF241E1A),
                              borderRadius: BorderRadius.all(
                                Radius.circular(8),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 6),
                      _BootIconSquare(),
                      SizedBox(width: 2),
                      _BootIconSquare(),
                      SizedBox(width: 2),
                      SizedBox.square(
                        dimension: 40,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: warmPrimary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BootPill extends StatelessWidget {
  const _BootPill({required this.width});

  final double width;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: 22,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: const Color(0xFF2B211C),
          borderRadius: BorderRadius.circular(8),
        ),
      ),
    );
  }
}

class _BootBubble extends StatelessWidget {
  const _BootBubble({required this.widthFactor, required this.alignRight});

  final double widthFactor;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignRight ? Alignment.centerRight : Alignment.centerLeft,
      child: FractionallySizedBox(
        widthFactor: widthFactor,
        child: const SizedBox(
          height: 72,
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Color(0xFF1B1714),
              borderRadius: BorderRadius.all(Radius.circular(8)),
              border: Border.fromBorderSide(
                BorderSide(color: Color(0xFF3A2C24)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BootIconSquare extends StatelessWidget {
  const _BootIconSquare();

  @override
  Widget build(BuildContext context) {
    return const SizedBox.square(
      dimension: 36,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: Color(0xFF2B211C),
          borderRadius: BorderRadius.all(Radius.circular(18)),
        ),
      ),
    );
  }
}
