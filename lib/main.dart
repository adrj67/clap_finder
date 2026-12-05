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
        
        // Si la alarma está activa, no detectar nada
        if (_alarmActive) return;
        
        // Umbral de detección (ajustado para evitar el botón de apagar pantalla)
        // -10 puede ser muy sensible. Prueba con -5 o -3.
        if (current > -5) {
          _alarmActive = true;
          FlutterForegroundTask.wakeUpScreen();
          _triggerVibration();
          _triggerSound();
          _triggerTorch();
          
          // Esperar a que termine la alarma (5 segundos) y luego reactivar
          await Future.delayed(const Duration(seconds: 10));
          
          // Reiniciar el recorder para limpiar el buffer de audio
          await _ampSub?.cancel();
          _ampSub = null;
          await _recorder.stop();
          await Future.delayed(const Duration(milliseconds: 1000));
          await _startAmplitudeListener();
          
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

  @override
  void initState() {
    super.initState();
    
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
          ],
        ),
      ),
    );
  }
}
/*
class _ClapFinderHomeState extends State<ClapFinderHome> {
  final AudioPlayer _audioPlayer = AudioPlayer();
  Timer? _torchTimer;
  bool _isListening = false;

  final AudioRecorder _recorder = AudioRecorder();
  StreamSubscription<Amplitude>? _ampSub;

  Future<void> _start() async {
    // Evitar inicio repetido
    if (await FlutterForegroundTask.isRunningService) {
      debugPrint('El servicio ya está en ejecución, omitiendo inicio repetido');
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

    // Grabar en el hilo principal de la UI
    if (await _recorder.hasPermission()) {
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.pcm16bits),
        path: '${Directory.systemTemp.path}/clap_amp.pcm',
      );
      _ampSub = _recorder.onAmplitudeChanged(const Duration(milliseconds: 120))
          .listen((amp) {
        final current = amp.current;
        if (current > -10) {
          FlutterForegroundTask.wakeUpScreen();
          _triggerVibration();
          _triggerSound();
          _triggerTorch();
        }
      });
    }

    setState(() => _isListening = true);
  }

  Future<void> _stop() async {
    await _ampSub?.cancel();
    await _recorder.stop();
    await FlutterForegroundTask.stopService();
    setState(() => _isListening = false);
  }

  void _onReceiveTaskData(Object data) {
    if (data is Map && data['action'] == 'trigger_alarm') {
      _triggerVibration();
      _triggerSound();
      _triggerTorch();
    }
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

  @override
  void initState() {
    super.initState();
    FlutterForegroundTask.addTaskDataCallback(_onReceiveTaskData);
  }

  @override
  void dispose() {
    FlutterForegroundTask.removeTaskDataCallback(_onReceiveTaskData);
    _audioPlayer.dispose();
    _torchTimer?.cancel();
    TorchLight.disableTorch().catchError((_) {});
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
          ],
        ),
      ),
    );
  }
}*/