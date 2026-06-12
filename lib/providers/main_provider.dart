import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

class BtDevice {
  final String name;
  final String address;
  final int rssi;
  final bool bonded;
  final bool connected;

  const BtDevice({
    required this.name,
    required this.address,
    this.rssi = -70,
    this.bonded = false,
    this.connected = false,
  });

  BtDevice copyWith({bool? connected}) =>
      BtDevice(name: name, address: address, rssi: rssi, bonded: bonded,
          connected: connected ?? this.connected);
}

class PermissionResult {
  final bool granted;
  final bool permanentlyDenied;
  const PermissionResult({required this.granted, required this.permanentlyDenied});
}

class MainProvider extends ChangeNotifier {
  static const _method = MethodChannel('virtualmicpro/audio');
  static const _amplitudeEvents = EventChannel('virtualmicpro/amplitude');
  static const _deviceEvents = EventChannel('virtualmicpro/devices');

  bool _isMicActive = false;
  double _amplitude = 0.0;
  bool _isScanning = false;
  BtDevice? _connectedDevice;
  List<BtDevice> _devices = [];
  bool _disconnectedAlert = false;
  String? _errorMessage;

  bool get isMicActive => _isMicActive;
  double get amplitude => _amplitude;
  bool get isScanning => _isScanning;
  BtDevice? get connectedDevice => _connectedDevice;
  List<BtDevice> get devices => _devices;
  bool get disconnectedAlert => _disconnectedAlert;
  String? get errorMessage => _errorMessage;

  StreamSubscription? _amplitudeSub;
  StreamSubscription? _deviceSub;

  MainProvider() {
    _listenAmplitude();
    _listenDevices();
    _loadPairedDevices();
  }

  void _listenAmplitude() {
    _amplitudeSub = _amplitudeEvents.receiveBroadcastStream().listen((value) {
      _amplitude = (value as num).toDouble();
      notifyListeners();
    });
  }

  void _listenDevices() {
    _deviceSub = _deviceEvents.receiveBroadcastStream().listen((raw) {
      final map = Map<String, dynamic>.from(raw as Map);
      final event = map['event'] as String;

      switch (event) {
        case 'list':
          final rawList = (map['devices'] as List).cast<Map>();
          final newDevices = rawList.map((d) => _mapToDevice(Map<String, dynamic>.from(d))).toList();
          _mergeDevices(newDevices);
          break;
        case 'device':
          final d = _mapToDevice(Map<String, dynamic>.from(map['device'] as Map));
          _upsertDevice(d);
          break;
        case 'scanDone':
          _isScanning = false;
          break;
        case 'disconnected':
          final address = map['address'] as String?;
          if (_connectedDevice?.address == address) {
            _connectedDevice = null;
            if (_isMicActive) {
              _isMicActive = false;
            }
            _disconnectedAlert = true;
          }
          _updateConnectedFlag(address ?? '', false);
          break;
      }
      notifyListeners();
    });
  }

  Future<void> _loadPairedDevices() async {
    try {
      final raw = await _method.invokeMethod<List>('getPairedDevices');
      if (raw != null) {
        final newDevices = raw.map((d) => _mapToDevice(Map<String, dynamic>.from(d as Map))).toList();
        _mergeDevices(newDevices);
        notifyListeners();
      }
    } catch (_) {}
  }

  // ─── Mic toggle ─────────────────────────────────────────────────────────────
  Future<void> toggleMic() async {
    try {
      if (_isMicActive) {
        await _method.invokeMethod('stopMic');
        _isMicActive = false;
        _amplitude = 0;
      } else {
        await _method.invokeMethod('startMic');
        _isMicActive = true;
      }
      notifyListeners();
    } on PlatformException catch (e) {
      _errorMessage = e.message;
      notifyListeners();
    }
  }

  // ─── Scanning ────────────────────────────────────────────────────────────────
  Future<void> startScan() async {
    _isScanning = true;
    notifyListeners();
    try {
      await _method.invokeMethod('scanDevices');
    } catch (_) {
      _isScanning = false;
      notifyListeners();
    }
  }

  // ─── Connect device ──────────────────────────────────────────────────────────
  Future<void> connectDevice(BtDevice device) async {
    try {
      await _method.invokeMethod('connectDevice', {'address': device.address});
      _connectedDevice = device.copyWith(connected: true);
      _updateConnectedFlag(device.address, true);
      notifyListeners();
    } on PlatformException catch (e) {
      _errorMessage = 'Connection failed: ${e.message}';
      notifyListeners();
    }
  }

  void dismissAlert() {
    _disconnectedAlert = false;
    _errorMessage = null;
    notifyListeners();
  }

  // ─── Permissions ─────────────────────────────────────────────────────────────
  Future<bool> checkPermissions() async {
    final mic = await Permission.microphone.status;
    final bt = await Permission.bluetoothConnect.status;
    return mic.isGranted && (bt.isGranted || bt.isLimited);
  }

  Future<PermissionResult> requestPermissions() async {
    final results = await [
      Permission.microphone,
      Permission.bluetoothConnect,
      Permission.bluetoothScan,
    ].request();

    final micGranted = results[Permission.microphone]?.isGranted ?? false;
    final btGranted = results[Permission.bluetoothConnect]?.isGranted ?? false;
    final allGranted = micGranted && btGranted;
    final anyPermanent = results.values.any((s) => s.isPermanentlyDenied);
    return PermissionResult(granted: allGranted, permanentlyDenied: anyPermanent);
  }

  // ─── Helpers ──────────────────────────────────────────────────────────────────
  BtDevice _mapToDevice(Map<String, dynamic> map) => BtDevice(
    name: map['name'] as String? ?? 'Unknown',
    address: map['address'] as String? ?? '',
    rssi: (map['rssi'] as num?)?.toInt() ?? -70,
    bonded: map['bonded'] as bool? ?? false,
    connected: map['connected'] as bool? ?? false,
  );

  void _mergeDevices(List<BtDevice> incoming) {
    final map = <String, BtDevice>{for (final d in _devices) d.address: d};
    for (final d in incoming) { map[d.address] = d; }
    _devices = map.values.toList()
      ..sort((a, b) => (b.bonded ? 1 : 0).compareTo(a.bonded ? 1 : 0));
  }

  void _upsertDevice(BtDevice d) {
    final idx = _devices.indexWhere((x) => x.address == d.address);
    if (idx >= 0) _devices[idx] = d; else _devices.add(d);
    _devices.sort((a, b) => (b.bonded ? 1 : 0).compareTo(a.bonded ? 1 : 0));
  }

  void _updateConnectedFlag(String address, bool connected) {
    _devices = _devices.map((d) => d.copyWith(connected: d.address == address ? connected : false)).toList();
  }

  @override
  void dispose() {
    _amplitudeSub?.cancel();
    _deviceSub?.cancel();
    super.dispose();
  }
}
