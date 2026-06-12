import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/main_provider.dart';
import '../widgets/mic_visual.dart';
import '../widgets/waveform_visualizer.dart';
import '../widgets/power_switch.dart';
import '../widgets/bluetooth_drawer.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _scaffoldKey,
      endDrawer: const BluetoothDrawer(),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [Color(0xFF050510), Color(0xFF0A0A1E)],
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
          ),
        ),
        child: SafeArea(
          child: Consumer<MainProvider>(
            builder: (context, provider, child) {
              // Proactively show alerts/errors
              if (provider.disconnectedAlert || provider.errorMessage != null) {
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  final message = provider.errorMessage ?? 'Bluetooth device disconnected';
                  provider.dismissAlert();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(message),
                      backgroundColor: Colors.redAccent,
                      duration: const Duration(seconds: 4),
                    ),
                  );
                });
              }

              final isConnected = provider.connectedDevice != null;
              final routeText = isConnected
                  ? 'Route: ${provider.connectedDevice!.name}'
                  : 'Route: Internal Speaker';

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Top Status Bar / Header
                  _buildAppBar(context, provider),

                  // Audio details bar
                  _buildStatusBar(isConnected, routeText, provider.isMicActive),

                  // Center Microphone area (80% of central space)
                  Expanded(
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: 0.8,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 24.0),
                          child: MicVisual(isActive: provider.isMicActive),
                        ),
                      ),
                    ),
                  ),

                  // Live Waveform Visualizer
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24.0),
                    child: SizedBox(
                      height: 54,
                      child: WaveformVisualizer(amplitude: provider.amplitude),
                    ),
                  ),

                  const SizedBox(height: 32),

                  // Power Switch
                  PowerSwitch(
                    value: provider.isMicActive,
                    onChanged: (val) => provider.toggleMic(),
                  ),

                  const SizedBox(height: 48),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildAppBar(BuildContext context, MainProvider provider) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'VIRTUALMIC',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 20,
                  fontWeight: FontWeight.w900,
                  letterSpacing: 1.5,
                ),
              ),
              Text(
                'LIVE VOICE TRANSMITTER',
                style: TextStyle(
                  color: Colors.grey,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.0,
                ),
              ),
            ],
          ),
          Stack(
            clipBehavior: Clip.none,
            children: [
              IconButton(
                icon: const Icon(Icons.bluetooth_audio_rounded, size: 28),
                color: provider.connectedDevice != null ? Colors.blueAccent : Colors.white,
                onPressed: () {
                  _scaffoldKey.currentState?.openEndDrawer();
                },
              ),
              if (provider.connectedDevice != null)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFF10B981),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusBar(bool isConnected, String routeText, bool isMicActive) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 8.0),
      padding: const EdgeInsets.symmetric(horizontal: 12.0, vertical: 8.0),
      decoration: BoxDecoration(
        color: const Color(0xFF0D0D1A),
        border: Border.all(color: const Color(0xFF15152F)),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: isMicActive ? const Color(0xFF10B981) : Colors.orange,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                isMicActive ? 'STREAMING' : 'STANDBY',
                style: TextStyle(
                  color: isMicActive ? const Color(0xFF10B981) : Colors.orange,
                  fontSize: 11,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          Text(
            routeText,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const Text(
            'LATENCY: ~12ms',
            style: TextStyle(
              color: Colors.cyanAccent,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}
