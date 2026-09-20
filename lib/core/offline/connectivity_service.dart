// connectivity_service.dart
import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';

/// 📡 Servicio de detectar conectividad SOLO para móvil
class ConnectivityService {
  static ConnectivityService? _instance;
  static ConnectivityService get instance => _instance ??= ConnectivityService._();

  ConnectivityService._();

  StreamController<bool>? _connectionController;
  bool _isConnected = true;
  bool _isInitialized = false;

  Stream<bool> get connectionStream {
    if (kIsWeb) {
      return Stream.value(true);
    }

    _connectionController ??= StreamController<bool>.broadcast();

    if (!_isInitialized) {
      _initializeConnectivity();
    }

    return _connectionController!.stream;
  }

  bool get isConnected {
    if (kIsWeb) return true;
    return _isConnected;
  }

  Future<void> _initializeConnectivity() async {
    if (kIsWeb) return;

    try {
      final connectivity = Connectivity();

      // connectivity_plus >= 6: checkConnectivity() y onConnectivityChanged
      // devuelven List<ConnectivityResult> (puede haber varias interfaces
      // activas a la vez), no un único ConnectivityResult.
      final results = await connectivity.checkConnectivity();
      _updateConnectionStatus(results);

      connectivity.onConnectivityChanged.listen((List<ConnectivityResult> results) {
        _updateConnectionStatus(results);
      });

      _isInitialized = true;
      print('📡 ConnectivityService inicializado en móvil');
    } catch (e) {
      print('⚠️ Error inicializando conectividad: $e');
      _isConnected = true;
    }
  }

  void _updateConnectionStatus(List<ConnectivityResult> results) {
    if (kIsWeb) return;

    final wasConnected = _isConnected;

    const tiposConConexion = {
      ConnectivityResult.wifi,
      ConnectivityResult.mobile,
      ConnectivityResult.ethernet,
      ConnectivityResult.vpn,
      ConnectivityResult.bluetooth,
      ConnectivityResult.other,
    };

    // Conectado si CUALQUIERA de las interfaces reportadas tiene conexión.
    _isConnected = results.any(tiposConConexion.contains) &&
        !(results.length == 1 && results.first == ConnectivityResult.none);

    if (wasConnected != _isConnected) {
      print('📡 Conectividad cambió: ${_isConnected ? "🟢 ONLINE" : "🔴 OFFLINE"}');
      print('   Tipos de conexión: $results');
      _connectionController?.add(_isConnected);
    }
  }

  Future<bool> checkRealConnection() async {
    if (kIsWeb) return true;

    try {
      final connectivity = Connectivity();
      final results = await connectivity.checkConnectivity();

      const tiposConConexion = {
        ConnectivityResult.wifi,
        ConnectivityResult.mobile,
        ConnectivityResult.ethernet,
      };
      final hasConnection = results.any(tiposConConexion.contains);

      print('📡 Verificación de conexión: $results -> ${hasConnection ? "ONLINE" : "OFFLINE"}');
      return hasConnection;
    } catch (e) {
      print('📡 Error verificando conexión real: $e');
      return false;
    }
  }

  void dispose() {
    _connectionController?.close();
    _connectionController = null;
    _isInitialized = false;
  }
}
