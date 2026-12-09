# Guía de Configuración de Firebase (Auth + Google Sign-In)

Esta guía explica los pasos pendientes en **Firebase Console** y en el proyecto para que el inicio de sesión con **Google** (`Continuar con Google`) y **Correo/Contraseña** funcionen en Android e iOS sin errores de configuración.

---

## 1. Activar los proveedores en Firebase Console

1. Entra a [Firebase Console](https://console.firebase.google.com/) y abre el proyecto **`uno-sensorial`**.
2. Ve a **Compilación → Authentication → Sign-in method**.
3. Asegúrate de habilitar ambos proveedores:
   - **Correo electrónico/contraseña** (RF-01, RF-02, RF-03).
   - **Google** (flujo rápido de 1 toque):
     - Actívalo, elige un **Correo electrónico de asistencia del proyecto** y guarda los cambios.

---

## 2. Registrar huellas SHA-1 y SHA-256 de Android (obligatorio para Google Sign-In)

Sin las huellas del keystore de Android, `android/app/google-services.json` queda con `"oauth_client": []` y el selector de cuentas de Google falla con `canceled` o `[16] Account reauth failed`.

1. Obtén las huellas de tu máquina (debug) ejecutando en la raíz del repo:
   ```bash
   cd android
   ./gradlew :app:signingReport
   ```
   Copia los valores **SHA1** y **SHA-256** de la variante `debug` (y también los de `release` si vas a firmar un APK de producción).
2. En Firebase Console, ve a **Configuración del proyecto** (ícono de engranaje) → **Tus apps** → selecciona la app Android **`com.tsuna2001.uno_game`**.
3. Haz clic en **Agregar huella digital** y pega el **SHA-1** y luego el **SHA-256**.

---

## 3. Re-descargar `android/app/google-services.json`

1. En esa misma sección de Firebase Console (**Configuración del proyecto → App Android**), descarga nuevamente **`google-services.json`**.
2. Reemplaza el archivo en:
   ```text
   android/app/google-services.json
   ```
3. Verifica que el campo `"oauth_client"` **ya no esté vacío** (`[]`). Debe contener al menos:
   - Un cliente Android (`"client_type": 1`).
   - Un cliente Web (`"client_type": 3`) — su `client_id` es el **Web Client ID** usado por `google_sign_in`.

---

## 4. Configurar el Web Client ID (`serverClientId`) para evitar `DEVELOPER_ERROR`

`google_sign_in` v7 usa Credential Manager en Android y requiere el **Web Client ID** (`"client_type": 3` en `android/app/google-services.json`, o el que aparece en Firebase Console → Authentication → Google → *Configuración del SDK web*) para generar el `idToken` de Firebase. Sin esto, Android suele fallar con `DEVELOPER_ERROR`, `canceled` o `[16] Account reauth failed`.

1. Copia el `client_id` del bloque `"client_type": 3` dentro de `android/app/google-services.json` (termina en `.apps.googleusercontent.com`).
2. Pégalo como `defaultValue` en `lib/services/auth_service.dart`:
   ```dart
   static const String _serverClientId = String.fromEnvironment(
     'GOOGLE_SERVER_CLIENT_ID',
     defaultValue: 'TU_WEB_CLIENT_ID.apps.googleusercontent.com',
   );
   ```
   Así funcionará directamente con `flutter run` sin pasar flags adicionales.
3. *(Opcional)* También puedes sobrescribirlo al compilar con:
   ```bash
   flutter run --dart-define=GOOGLE_SERVER_CLIENT_ID=TU_WEB_CLIENT_ID.apps.googleusercontent.com
   ```

---

## 5. Configuración pendiente de iOS (RNF-14)

`lib/firebase_options.dart` ya tiene `DefaultFirebaseOptions.ios` (`com.tsuna2001.unoGame`), pero falta la configuración nativa en `ios/Runner/`:

1. Descarga **`GoogleService-Info.plist`** desde Firebase Console (App iOS `com.tsuna2001.unoGame`) y colócalo en `ios/Runner/GoogleService-Info.plist` (agregándolo al target `Runner` en Xcode), **o** ejecuta en macOS:
   ```bash
   flutterfire configure
   ```
2. Para **Google Sign-In en iOS**, agrega en `ios/Runner/Info.plist` el esquema `CFBundleURLSchemes` con el valor `REVERSED_CLIENT_ID` que viene dentro de `GoogleService-Info.plist`.

---

## 6. Limpiar, compilar y probar

Después de reemplazar `google-services.json`:

```bash
flutter clean
flutter pub get
flutter run
```

Prueba en un dispositivo o emulador con Google Play Services:
1. Toca **Continuar con Google** → debe abrir el selector de cuentas de Google, aceptar y entrar directo al menú principal.
2. Cierra y vuelve a abrir la app → debe mantener la sesión iniciada (RF-04).
3. Ve a **Configuración → Cerrar sesión** → debe volver a `LoginView` y permitir elegir otra cuenta la próxima vez.

> **Nota sobre RF-07 (Sonido):** Los switches y sliders de música/efectos ya se guardan por usuario en Hive (`SettingsViewModel`), pero aún no hay reproductor ni archivos de audio conectados en la app. Cuando se agregue el servicio de audio, deberá leer `musicaActiva`, `efectosActivos`, `volumenMusica` y `volumenEfectos` desde `SettingsViewModel`.
