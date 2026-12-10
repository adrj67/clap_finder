# Clap Finder

App Android desarrollada en Flutter que detecta palmadas para ayudarte a encontrar tu celular. Al detectar un aplauso, el dispositivo vibra, reproduce una alarma sonora y enciende la linterna.

## Características

- Detección de palmadas en primer plano y con pantalla apagada (Foreground Service).
- Alarma completa: vibración, sonido y linterna.
- Sensibilidad ajustable mediante slider (rango de -30 a 0 dBFS).
- Cooldown de 10 segundos entre detecciones para evitar bucles.
- Encendido de pantalla al detectar la palmada.
- Cierre limpio del servicio al cerrar la app desde el gestor de tareas.

## Requisitos

- Flutter SDK (probado con la versión actual estable).
- Dispositivo Android con micrófono y flash. Probado en Samsung Galaxy A13 (Android 14).

## Instalación y ejecución

```bash
git clone <url-del-repo>
cd clap_finder
flutter pub get
flutter run

## Uso
Abrí la app y presioná "Iniciar escucha".

Concedé los permisos de micrófono y notificaciones cuando se soliciten.

Aplaudí cerca del teléfono. La app vibrará, sonará y encenderá la linterna.

Ajustá la sensibilidad con el slider si la detección es muy estricta o demasiado sensible.

Presioná "Detener" para finalizar la escucha.

## Limitaciones y notas sobre Android 14
Foreground Service de tipo microphone: A partir de Android 14, es obligatorio declarar el tipo de servicio y solicitar el permiso FOREGROUND_SERVICE_MICROPHONE. El servicio debe iniciarse con la app en primer plano; si se intenta desde segundo plano, el sistema lanza una excepción.

Permiso POST_NOTIFICATIONS: Necesario para mostrar la notificación persistente del servicio en Android 13+. Se solicita en runtime.

Encendido de pantalla: Se usa FlutterForegroundTask.wakeUpScreen(). En Android 14, el permiso USE_FULL_SCREEN_INTENT está restringido para apps que no sean de llamadas o alarmas, pero este método funcionó en el dispositivo de prueba.

Optimización de batería en Samsung (One UI): One UI puede matar el servicio en segundo plano. Se recomienda desactivar la optimización de batería para Clap Finder en los ajustes del dispositivo (Ajustes > Aplicaciones > Clap Finder > Batería > Sin restricciones).

Cooldown fijo de 10 segundos: Se implementó porque onPlayerComplete de audioplayers no se disparaba de forma confiable en el dispositivo de prueba. El cooldown cubre la duración del sonido de alarma (~9.5s).

Dependencias principales
flutter_foreground_task: Foreground Service para mantener la escucha activa con pantalla apagada.

record: Captura de amplitud del micrófono.

audioplayers: Reproducción del sonido de alarma.

torch_light: Control de la linterna.

vibration: Vibración del dispositivo.

permission_handler: Solicitud de permisos en runtime.

## Estado del proyecto
Fase 1 (primer plano) y Fase 2 (Foreground Service) completadas y funcionales. Próximas mejoras posibles:

Reemplazar el cooldown fijo por onPlayerComplete si audioplayers lo soporta de forma estable.

Agregar tests de widget.

Documentar el proceso de build para release.


### Qué incluye y por qué

- **Características**: lo que hace la app, para que alguien que entra al repo entienda el propósito en 10 segundos.
- **Requisitos**:Version de Flutter y dispositivo probado, para que no esperen que funcione en cualquier cosa.
- **Uso**: los pasos concretos, incluyendo la concesión de permisos.
- **Limitaciones de Android 14**: la parte más valiosa. Documenta por qué el servicio es de tipo `microphone`, por qué se necesita `POST_NOTIFICATIONS`, y la restricción de inicio en primer plano[citation:14]. Eso le ahorra horas de debugging a cualquiera que toque el código después.
- **Nota sobre One UI**: específica para tu Galaxy A13, pero aplica a cualquier Samsung. Es un problema real que puede hacer que la app "no funcione" sin explicación.
- **Cooldown fijo**: documenta la decisión técnica (aunque no sea la ideal) y por qué se tomó.
- **Dependencias**: con enlaces a pub.dev, útil para revisar versiones o alternativas.
- **Estado**: qué está hecho y qué falta, para retomar el proyecto sin perder contexto.

### Commit

```bash
git add README.md
git commit -m "docs: agregar README con instrucciones y limitaciones de Android 14"
git push