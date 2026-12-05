import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api_service.dart';
import 'home_page.dart';
import 'landing_page.dart';
import 'local_store.dart';
import 'local_classifier.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LocalStore.init();
  await LocalClassifier.init();
  runApp(const NotaCerdasApp());
}

class NotaCerdasApp extends StatelessWidget {
  const NotaCerdasApp({super.key});

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF6558E8);
    return MaterialApp(
      title: 'Nota Cerdas',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme:
            ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light),
        scaffoldBackgroundColor: const Color(0xFFF6F7FB),
        fontFamily: 'Arial',
      ),
      home: const AppGate(),
    );
  }
}

class AppGate extends StatefulWidget {
  const AppGate({super.key});

  @override
  State<AppGate> createState() => _AppGateState();
}

class _AppGateState extends State<AppGate> {
  late final Future<bool> _session = _hasSession();

  Future<bool> _hasSession() async {
    final prefs = await SharedPreferences.getInstance();
    final loggedIn = prefs.getBool('isLoggedIn') ?? false;
    final userId = prefs.getInt('user_id') ?? 0;
    if (!loggedIn || userId <= 0) return false;
    // Token tidak harus dapat divalidasi ketika perangkat sedang offline.
    final token = await ApiService.getToken();
    return token != null && token.isNotEmpty;
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<bool>(
      future: _session,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        return snapshot.data == true ? const HomePage() : const LandingPage();
      },
    );
  }
}
