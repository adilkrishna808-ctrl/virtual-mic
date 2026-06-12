import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'providers/main_provider.dart';
import 'screens/main_screen.dart';
import 'screens/permission_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
  ));
  runApp(
    ChangeNotifierProvider(
      create: (_) => MainProvider(),
      child: const VirtualMicApp(),
    ),
  );
}

class VirtualMicApp extends StatelessWidget {
  const VirtualMicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'VirtualMic Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF050510),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF00FF88),
          secondary: Color(0xFF4444BB),
          surface: Color(0xFF0A0A1E),
        ),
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
  bool _permissionsGranted = false;
  bool _permanentlyDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPermissions();
    });
  }

  Future<void> _checkPermissions() async {
    final granted = await context.read<MainProvider>().checkPermissions();
    if (mounted) setState(() => _permissionsGranted = granted);
  }

  Future<void> _requestPermissions() async {
    final result = await context.read<MainProvider>().requestPermissions();
    if (mounted) {
      setState(() {
        _permissionsGranted = result.granted;
        _permanentlyDenied = result.permanentlyDenied;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_permissionsGranted) return const MainScreen();
    return PermissionScreen(
      isPermanentlyDenied: _permanentlyDenied,
      onRequest: _requestPermissions,
    );
  }
}
