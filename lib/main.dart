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
  State<NovelAgentBootstrapShell> createState() => _NovelAgentBootstrapShellState();
}

class _NovelAgentBootstrapShellState extends State<NovelAgentBootstrapShell>
    with WidgetsBindingObserver {
  late final Future<NovelAgentController> _controllerFuture;
  NovelAgentController? _controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controllerFuture = NovelAgentBootstrap.createController();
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
      _controller?.flush();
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
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          themeMode: ThemeMode.system,
          theme: ThemeData(useMaterial3: true, brightness: Brightness.light),
          darkTheme: ThemeData(useMaterial3: true, brightness: Brightness.dark),
          home: const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
        );
      },
    );
  }
}
