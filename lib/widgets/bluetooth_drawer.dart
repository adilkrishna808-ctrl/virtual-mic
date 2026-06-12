import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../providers/main_provider.dart';

class BluetoothDrawer extends StatelessWidget {
  const BluetoothDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    return Drawer(
      backgroundColor: const Color(0xFF0A0A1E),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Drawer Header
            _buildHeader(context),
            const Divider(color: Color(0xFF1E1E38), height: 1),

            // Device List
            Expanded(
              child: Consumer<MainProvider>(
                builder: (context, provider, child) {
                  final devices = provider.devices;
                  if (devices.isEmpty && !provider.isScanning) {
                    return _buildEmptyState(context);
                  }
                  return ListView.separated(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    itemCount: devices.length + (provider.isScanning ? 1 : 0),
                    separatorBuilder: (context, index) => const Divider(
                      color: Color(0xFF15152F),
                      height: 1,
                      indent: 16,
                      endIndent: 16,
                    ),
                    itemBuilder: (context, index) {
                      if (index == devices.length) {
                        return const Padding(
                          padding: EdgeInsets.all(16.0),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: Colors.blueAccent,
                              ),
                            ),
                          ),
                        );
                      }

                      final device = devices[index];
                      return _buildDeviceTile(context, provider, device);
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(16.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Row(
            children: [
              Icon(Icons.bluetooth, color: Colors.blueAccent),
              SizedBox(width: 10),
              Text(
                'Bluetooth Devices',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          Consumer<MainProvider>(
            builder: (context, provider, child) {
              return TextButton.icon(
                onPressed: provider.isScanning ? null : () => provider.startScan(),
                icon: provider.isScanning
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.blueAccent,
                        ),
                      )
                    : const Icon(Icons.refresh, size: 16, color: Colors.blueAccent),
                label: Text(
                  provider.isScanning ? 'Scanning...' : 'Scan',
                  style: TextStyle(
                    color: provider.isScanning ? Colors.grey : Colors.blueAccent,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  backgroundColor: const Color(0xFF15152F),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.bluetooth_searching, size: 48, color: Colors.grey.shade600),
          const SizedBox(height: 16),
          Text(
            'No Bluetooth devices found',
            style: TextStyle(color: Colors.grey.shade400, fontSize: 15),
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => context.read<MainProvider>().startScan(),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.blueAccent,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(20),
              ),
            ),
            child: const Text('Start Scan'),
          ),
        ],
      ),
    );
  }

  Widget _buildDeviceTile(BuildContext context, MainProvider provider, BtDevice device) {
    final isConnected = device.connected;
    final isConnecting = provider.connectedDevice?.address == device.address &&
        !provider.connectedDevice!.connected;

    Color tileBg = const Color(0xFF0F0F26);
    if (isConnected) {
      tileBg = const Color(0xFF10B981).withOpacity(0.08);
    } else if (isConnecting) {
      tileBg = Colors.blueAccent.withOpacity(0.05);
    }

    return Container(
      color: tileBg,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: Row(
        children: [
          // Device icon or active state
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isConnected ? const Color(0xFF10B981).withOpacity(0.2) : const Color(0xFF1E1E38),
            ),
            child: Icon(
              isConnected ? Icons.bluetooth_connected : Icons.bluetooth,
              color: isConnected ? const Color(0xFF10B981) : Colors.grey.shade400,
              size: 20,
            ),
          ),
          const SizedBox(width: 12),

          // Name and address
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  device.name,
                  style: TextStyle(
                    color: isConnected ? const Color(0xFF10B981) : Colors.white,
                    fontSize: 15,
                    fontWeight: isConnected ? FontWeight.bold : FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 4),
                Text(
                  device.address,
                  style: TextStyle(
                    color: Colors.grey.shade500,
                    fontSize: 12,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 4),
                // Status Badges
                Row(
                  children: [
                    if (device.bonded)
                      Container(
                        margin: const EdgeInsets.only(right: 6),
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: const Color(0xFF1E1E38),
                        ),
                        child: const Text(
                          'PAIRED',
                          style: TextStyle(color: Colors.blueAccent, fontSize: 9, fontWeight: FontWeight.bold),
                        ),
                      ),
                    if (isConnected)
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(4),
                          color: const Color(0xFF10B981).withOpacity(0.2),
                        ),
                        child: const Text(
                          'ACTIVE',
                          style: TextStyle(color: const Color(0xFF10B981), fontSize: 9, fontWeight: FontWeight.bold),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),

          // RSSI indicator + connect button
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              _buildRssiBars(device.rssi),
              const SizedBox(height: 8),
              if (!isConnected)
                SizedBox(
                  height: 28,
                  child: ElevatedButton(
                    onPressed: isConnecting ? null : () => provider.connectDevice(device),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.blueAccent.shade700,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: Text(
                      isConnecting ? 'Connecting' : 'Connect',
                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRssiBars(int rssi) {
    int activeBars = 1;
    Color barColor = Colors.red;

    if (rssi >= -60) {
      activeBars = 4;
      barColor = const Color(0xFF10B981);
    } else if (rssi >= -70) {
      activeBars = 3;
      barColor = Colors.lightGreen;
    } else if (rssi >= -85) {
      activeBars = 2;
      barColor = Colors.orange;
    }

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: List.generate(4, (index) {
        final barHeight = (index + 1) * 3.0;
        final isActive = index < activeBars;
        return Container(
          margin: const EdgeInsets.symmetric(horizontal: 1),
          width: 3.5,
          height: barHeight,
          decoration: BoxDecoration(
            color: isActive ? barColor : Colors.grey.shade800,
            borderRadius: BorderRadius.circular(1),
          ),
        );
      }),
    );
  }
}
