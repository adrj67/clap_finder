import 'dart:async';
import 'dart:io';
import 'dart:ui';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_foreground_task/flutter_foreground_task.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:record/record.dart';
import 'package:torch_light/torch_light.dart';
import 'package:vibration/vibration.dart';

void main() {
  FlutterForegroundTask.initCommunicationPort();
  runApp(const ClapFinderApp());
}

class ClapFinderApp extends StatelessWidget {
  const ClapFinderApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(home: const ClapFinderHome());
  }
}

@pragma('vm:entry-point')
void startCallback() {
  if (Platform.isAndroid) {
    DartPluginRegistrant.ensureInitialized();
  }
  FlutterForegroundTask.setTaskHandler(ClapTaskHandler());
}

class ClapTaskHandler extends TaskHandler {
  @override
  Future<void> onStart(DateTime timestamp, TaskStarter starter) async {
    debugPrint('TaskHandler iniciado (solo mantiene el proceso vivo)');
  }

  @override
  void onRepeatEvent(DateTime timestamp) {}

  @override
  Future<void> onDestroy(DateTime timestamp, bool isTimeout) async {
    debugPrint('TaskHandler detenido');
  }
}

class ClapFinderHome extends StatefulWidget {
  const ClapFinderHome({super.key});
  @override
  State<ClapFinderHome> createState() => _ClapFinderHomeState();
}

class _ClapFinderHomeState extends State<ClapFinderHome> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  final AudioRecorder _recorder = AudioRecorder();
  Timer? _torchTimer;
  StreamSubscription<Amplitude>? _ampSub;
  bool _isListening = false;
  bool _alarmActive = false;
  double _sensitivityThreshold = -5.0; // valor inicial
  StreamSubscription? _playerCompleteSub;

  Future<void> _start() async {
    if (await FlutterForegroundTask.isRunningService) {
      setState(() => _isListening = true);
      return;
    }

    if (!await Permission.microphone.request().isGranted) return;
    await Permission.notification.request();

    FlutterForegroundTask.init(
      androidNotificationOptions: AndroidNotificationOptions(
        channelId: 'clap_finder',
        channelName: 'Clap Finder',
        onlyAlertOnce: true,
      ),
      iosNotificationOptions: const IOSNotificationOptions(
        showNotification: false,
        playSound: false,
      ),
      foregroundTaskOptions: ForegroundTaskOptions(
        eventAction: ForegroundTaskEventAction.nothing(),
        allowWakeLock: true,
        autoRunOnBoot: false,
      ),
    );

    final result = await FlutterForegroundTask.startService(
      serviceId: 1001,
      serviceTypes: const [ForegroundServiceTypes.microphone],
      notificationTitle: 'Clap Finder activo',
      notificationText: 'Escuchando palmadas...',
      callback: startCallback,
    );

    switch (result) {
      case ServiceRequestSuccess():
        debugPrint('Servicio iniciado correctamente');
      case ServiceRequestFailure(:final error):
        debugPrint('Error al iniciar servicio: $error');
        return;
    }

    await _startAmplitudeListener();
    setState(() => _isListening = true);
  }

  Future<void> _startAmplitudeListener() async {
    await _ampSub?.cancel();
    if (await _recorder.hasPermission()) {
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.pcm16bits),
        path: '${Directory.systemTemp.path}/clap_amp.pcm',
      );
      _ampSub = _recorder
        .onAmplitudeChanged(const Duration(milliseconds: 120))
        .listen((amp) async {
      final current = amp.current;
      
      // Si la alarma está activa, ignorar todo
      if (_alarmActive) return;
      
      if (current > _sensitivityThreshold) {
        _alarmActive = true;
        
        // Disparar alarma
        FlutterForegroundTask.wakeUpScreen();
        _triggerVibration();
        _triggerSound();
        _triggerTorch();
        
        // Pausar el recorder para que no capture el sonido de la alarma
        // y no compita por el foco de audio
        await _recorder.pause();
        
        // Cooldown: esperar a que termine la alarma (10s cubre los ~9.5s del sonido)
        await Future.delayed(const Duration(seconds: 10));
        
        // Reanudar el recorder y limpiar el buffer
        await _recorder.resume();
        await Future.delayed(const Duration(milliseconds: 300));
        
        _alarmActive = false;
      }
    });
    }
  }

  Future<void> _stop() async {
    await _ampSub?.cancel();
    _ampSub = null;
    await _recorder.stop();
    await FlutterForegroundTask.stopService();
    setState(() => _isListening = false);
  }

  Future<void> _triggerVibration() async {
    final hasVibrator = await Vibration.hasVibrator();
    if (!hasVibrator) return;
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
        } catch (_) {}
      });
    } on EnableTorchNotAvailableException {
      debugPrint('Este dispositivo no tiene linterna');
    } catch (e) {
      debugPrint('Error al encender linterna: $e');
    }
  }

  Future<void> _reactivateDetector() async {
    // Reiniciar el recorder para limpiar el buffer
    await _ampSub?.cancel();
    _ampSub = null;
    await _recorder.stop();
    await Future.delayed(const Duration(milliseconds: 300));
    await _startAmplitudeListener();
    _alarmActive = false;
  }

  @override
  void initState() {
    super.initState();
    _playerCompleteSub = _audioPlayer.onPlayerComplete.listen((_) {
      _reactivateDetector();
    });
    // Configurar audioplayers para no competir por el foco de audio con la grabación
    _audioPlayer.setAudioContext(
      AudioContext(
        android: AudioContextAndroid(
          audioFocus: AndroidAudioFocus.none, // No solicitar foco exclusivo
          usageType: AndroidUsageType.alarm,   // Declarar como audio de alarma
          contentType: AndroidContentType.sonification,
        ),
        iOS: AudioContextIOS(
          category: AVAudioSessionCategory.playback,
          options: {AVAudioSessionOptions.mixWithOthers},
        ),
      ),
    );
  }

  @override
  void dispose() {
    _ampSub?.cancel();
    _recorder.dispose();
    _audioPlayer.dispose();
    _torchTimer?.cancel();
    TorchLight.disableTorch().catchError((_) {});
    _playerCompleteSub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Clap Finder')),
      body: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(_isListening ? 'Escuchando...' : 'Detenido',
                style: Theme.of(context).textTheme.headlineSmall),
            const SizedBox(height: 32),
            ElevatedButton(
              onPressed: _isListening ? _stop : _start,
              child: Text(_isListening ? 'Detener' : 'Iniciar escucha'),
            ),
            Text('Sensibilidad: ${_sensitivityThreshold.toStringAsFixed(0)} dBFS'),
              Slider(
                value: _sensitivityThreshold,
                min: -30,
                max: 0,
                divisions: 30,
                label: _sensitivityThreshold.toStringAsFixed(0),
                onChanged: (value) {
                  setState(() => _sensitivityThreshold = value);
                },
              ),
          ],
        ),
      ),
    );
  }
}