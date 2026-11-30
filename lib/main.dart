import 'dart:async';
import 'package:flutter/material.dart';
import 'package:detect_clap_sound_flutter/detect_clap_sound_flutter.dart';
import 'package:vibration/vibration.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:torch_light/torch_light.dart';

void main() {
  runApp(const ClapFinderApp());
}

class ClapFinderApp extends StatelessWidget {
  const ClapFinderApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Clap Finder',
      theme: ThemeData(colorSchemeSeed: Colors.blue, useMaterial3: true),
      home: const ClapFinderHome(),
    );
  }
}

class ClapFinderHome extends StatefulWidget {
  const ClapFinderHome({super.key});

  @override
  State<ClapFinderHome> createState() => _ClapFinderHomeState();
}

class _ClapFinderHomeState extends State<ClapFinderHome> {
  final DetectClapSoundFlutter _clapPlugin = DetectClapSoundFlutter();

  bool _isListening = false;
  bool _hasPermission = false;
  StreamSubscription<int>? _clapSubscription;
  int _clapCount = 0;

  // Umbral de sensibilidad: más bajo = más sensible.
  double _sensitivity = 28000; // valor por defecto del paquete

  final AudioPlayer _audioPlayer = AudioPlayer();

  Timer? _torchTimer;

  @override
  void initState() {
    super.initState();
    _checkPermission();
  }

  @override
  void dispose() {
    _clapSubscription?.cancel();
    _clapPlugin.dispose();
    _audioPlayer.dispose();
    _torchTimer?.cancel();
    TorchLight.disableTorch().catchError((_) {});
    super.dispose();
  }

  Future<void> _checkPermission() async {
    final status = await _clapPlugin.hasPermission();
    setState(() {
      _hasPermission = status ?? false;
    });
  }

  Future<void> _requestPermission() async {
    final status = await _clapPlugin.requestPermission();
    setState(() {
      _hasPermission = status ?? false;
    });
  }

  Future<void> _startListening() async {
    if (!_hasPermission) {
      await _requestPermission();
      if (!_hasPermission) return;
    }

    final config = DetectConfig(
      amplitudeSpikeThreshold: _sensitivity.toInt(),
    );

    _clapPlugin.startRecording(config: config);

    _clapSubscription = _clapPlugin.onListenDetectSound().listen((times) {
      setState(() {
        _clapCount += times;
      });
      // Acá después vamos a disparar vibración + sonido + linterna.
      debugPrint('¡Palmada detectada! Total: $_clapCount');
      _triggerVibration();
      _triggerSound();
      _triggerTorch();
    });

    setState(() {
      _isListening = true;
      _clapCount = 0;
    });
  }

  Future<void> _stopListening() async {
    await _clapSubscription?.cancel();
    _clapSubscription = null;
    await _clapPlugin.stopRecording();
    setState(() {
      _isListening = false;
    });
  }

  Future<void> _triggerVibration() async {
    final hasVibrator = await Vibration.hasVibrator() ?? false;
    if (!hasVibrator) {
      debugPrint('El dispositivo no tiene vibrador');
      return;
    }
    // Patrón: esperar 0ms, vibrar 500ms, esperar 200ms, vibrar 500ms
    await Vibration.vibrate(pattern: [0, 500, 200, 500]);
  }

  Future<void> _triggerSound() async {
    try {
      await _audioPlayer.stop();
      await _audioPlayer.play(AssetSource('alarm.mp3'));
    } catch (e) {
      debugPrint('Error al reproducir sonido: $e');
    }
  }

  Future<void> _triggerTorch() async {
    try {
      await TorchLight.enableTorch();
      _torchTimer?.cancel();
      _torchTimer = Timer(const Duration(seconds: 5), () async {
        try {
          await TorchLight.disableTorch();
        } catch (e) {
          debugPrint('Error al apagar linterna: $e');
        }
      });
    } on EnableTorchNotAvailableException {
      debugPrint('Este dispositivo no tiene linterna disponible');
    } catch (e) {
      debugPrint('Error al encender linterna: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Clap Finder')),
      body: Padding(
        padding: const EdgeInsets.all(24.0),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              _isListening ? 'Escuchando...' : 'Detenido',
              style: Theme.of(context).textTheme.headlineSmall,
            ),
            const SizedBox(height: 8),
            Text('Palmadas detectadas: $_clapCount'),
            const SizedBox(height: 32),
            ElevatedButton.icon(
              onPressed: _isListening ? _stopListening : _startListening,
              icon: Icon(_isListening ? Icons.stop : Icons.mic),
              label: Text(_isListening ? 'Detener escucha' : 'Iniciar escucha'),
            ),
            const SizedBox(height: 32),
            Text('Sensibilidad: ${_sensitivity.toInt()}'),
            Slider(
              value: _sensitivity,
              min: 10000,
              max: 50000,
              divisions: 40,
              label: _sensitivity.toInt().toString(),
              onChanged: _isListening
                  ? null
                  : (value) => setState(() => _sensitivity = value),
            ),
            if (!_hasPermission)
              const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text(
                  'Se necesita permiso de micrófono',
                  style: TextStyle(color: Colors.red),
                ),
              ),
          ],
        ),
      ),
    );
  }
}