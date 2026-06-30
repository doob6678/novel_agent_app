import 'dart:async';

import 'package:flutter/material.dart';

import 'app/bootstrap.dart';
import 'app/chat_shell_skeleton.dart';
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
  late final Future<void> _bootstrapFuture;
  NovelAgentController? _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    final controllerCompleter = Completer<NovelAgentController>();
    _controllerFuture = controllerCompleter.future;
    _bootstrapFuture = Future<void>(() async {
      await WidgetsBinding.instance.endOfFrame;
      final controller = await NovelAgentBootstrap.createController(
        loadImmediately: false,
      );
      if (!mounted) {
        return;
      }
      _controller = controller;
      controllerCompleter.complete(controller);
      unawaited(() async {
        await controller.load(hydrateMessages: false);
        await controller.hydrateActiveConversationMessages();
        await controller.recoverInterruptedGeneration();
      }());
    });
    unawaited(
      _bootstrapFuture.catchError((error, stackTrace) {
        if (!controllerCompleter.isCompleted) {
          controllerCompleter.completeError(error, stackTrace);
        }
      }),
    );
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
      home: const ChatShellSkeletonScaffold(
        chatKey: ValueKey('boot-chat-skeleton'),
        composerKey: ValueKey('boot-composer-skeleton'),
      ),
    );
  }
}
