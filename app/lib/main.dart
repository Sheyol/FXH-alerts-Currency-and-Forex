import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'features/splash/presentation/splash_screen.dart';
import 'features/auth/presentation/reset_password_screen.dart';
import 'core/services/notification_service.dart';
import 'core/services/market_stream_service.dart';
import 'firebase_options.dart';
import 'services/secure_storage.dart';
import 'security/device_security.dart';

// ─── Theme State & Persistence ───────────────────────────────────────────────
class ThemeController extends ChangeNotifier {
  static const String _key = 'theme_mode';
  final SharedPreferences _prefs;
  ThemeMode _themeMode;

  ThemeController(this._prefs) : _themeMode = _loadThemeMode(_prefs);

  ThemeMode get themeMode => _themeMode;

  static ThemeMode _loadThemeMode(SharedPreferences prefs) {
    final name = prefs.getString(_key);
    if (name == null) return ThemeMode.system;
    return ThemeMode.values.firstWhere(
      (e) => e.name == name,
      orElse: () => ThemeMode.system,
    );
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    if (_themeMode == mode) return;
    _themeMode = mode;
    notifyListeners();
    await _prefs.setString(_key, mode.name);
  }
}

class ThemeProvider extends InheritedNotifier<ThemeController> {
  const ThemeProvider({
    super.key,
    required ThemeController controller,
    required super.child,
  }) : super(notifier: controller);

  static ThemeController of(BuildContext context) {
    final provider = context.dependOnInheritedWidgetOfExactType<ThemeProvider>();
    assert(provider != null, 'No ThemeProvider found in context');
    return provider!.notifier!;
  }
}

// ─── Theme Configurations (Exact Blueprint Specification) ────────────────────
class AppTheme {
  static final ThemeData darkTheme = ThemeData(
    brightness: Brightness.dark,
    scaffoldBackgroundColor: const Color(0xFF121212),
    colorScheme: const ColorScheme.dark(
      primary: Color(0xFFF9C436),    // Brand Yellow
      secondary: Color(0xFFFF4C29),  // Red accent
      surface: Color(0xFF1A1A1A),
      onPrimary: Colors.black,
      onSecondary: Colors.white,
      onSurface: Color(0xFFF5F5F5),
    ),
    useMaterial3: true,
    textTheme: GoogleFonts.poppinsTextTheme(ThemeData.dark().textTheme),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFF1A1A1A),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFF9C436), width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFFF9C436),
        foregroundColor: Colors.black,
        minimumSize: const Size(double.infinity, 56),
        shape: const StadiumBorder(),
        textStyle: GoogleFonts.poppins(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    ),
  );

  static final ThemeData lightTheme = ThemeData(
    brightness: Brightness.light,
    scaffoldBackgroundColor: const Color(0xFFF7F9FA), // Clean off-white
    colorScheme: const ColorScheme.light(
      primary: Color(0xFFD4A313),    // Darkened Brand Gold for light-mode contrast
      secondary: Color(0xFFFF4C29),  // Red accent
      surface: Color(0xFFFFFFFF),    // Clean white cards
      onPrimary: Colors.white,
      onSecondary: Colors.white,
      onSurface: Color(0xFF1E293B),  // Soft slate grey
    ),
    useMaterial3: true,
    textTheme: GoogleFonts.poppinsTextTheme(ThemeData.light().textTheme),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: const Color(0xFFFFFFFF),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFE1E8ED), width: 1),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: const BorderSide(color: Color(0xFFD4A313), width: 1.5),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        backgroundColor: const Color(0xFFD4A313),
        foregroundColor: Colors.white,
        minimumSize: const Size(double.infinity, 56),
        shape: const StadiumBorder(),
        textStyle: GoogleFonts.poppins(
          fontSize: 16,
          fontWeight: FontWeight.bold,
          letterSpacing: 0.5,
        ),
      ),
    ),
  );
}

bool _authInitialized = false;

class AppConfig {
  static const supabaseUrl = String.fromEnvironment(
    'SUPABASE_URL',
    defaultValue: 'https://nftmwmeawrurwupcswhl.supabase.co',
  );
  static const supabaseAnonKey = String.fromEnvironment(
    'SUPABASE_ANON_KEY',
    defaultValue: 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Im5mdG13bWVhd3J1cnd1cGNzd2hsIiwicm9sZSI6ImFub24iLCJpYXQiOjE3NzgxODQyMDgsImV4cCI6MjA5Mzc2MDIwOH0.zTwmLLN-X_C8K0rVntbUn5W7c4Pkj7fBgRP_4GFMhQU',
  );
}

Future<void> _initializeNotificationServices() async {

  try {
    if (Firebase.apps.isEmpty) {
      await Firebase.initializeApp(
        options: DefaultFirebaseOptions.currentPlatform,
      );
    }
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  } catch (e) {
    debugPrint('Firebase initialization failed: $e');
  }

  try {
    await NotificationService.initialize();
    await NotificationService.showPersistentNotification();
  } catch (e) {
    debugPrint('Notification Service initialization failed: $e');
  }
}

Future<void>? _authStartup;
Future<void> initializeAuth() => _authStartup ??= _startAuth().catchError((Object error) {
  _authStartup = null;
  throw error;
});

Future<void> _startAuth() async {
  if (_authInitialized) return;

  final securityStatus = await DeviceSecurity.getDeviceSecurityStatus().timeout(
    const Duration(seconds: 2), onTimeout: () => <String, dynamic>{},
  );
  final headers = {
    'x-device-id': securityStatus['device_id']?.toString() ?? 'unknown',
    'x-device-rooted': securityStatus['is_rooted']?.toString() ?? 'false',
  };

  final sessionStorage = SecureSupabaseLocalStorage.instance;
  // Check storage before Supabase creates its singleton so startup can retry.
  await sessionStorage.initialize();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl.trim(),
    publishableKey: AppConfig.supabaseAnonKey.trim(),
    authOptions: FlutterAuthClientOptions(localStorage: sessionStorage),
    headers: headers,
  );

  Supabase.instance.client.auth.onAuthStateChange.listen(
    (data) {
      if (data.event != AuthChangeEvent.passwordRecovery) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        navigatorKey.currentState?.pushAndRemoveUntil(
          MaterialPageRoute(builder: (_) => const ResetPasswordScreen()),
          (route) => false,
        );
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    },
    onError: (Object error) {
      debugPrint('Supabase auth request failed (${error.runtimeType}).');
      if (error is AuthException &&
          (const {'otp_expired', 'flow_state_not_found', 'flow_state_expired'}
                  .contains(error.code) ||
              error.message.startsWith('Code verifier could not be found'))) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final context = navigatorKey.currentState?.context;
          if (context != null) {
            ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
              content: Text('This link could not be opened. Request a new link on this device.'),
            ));
          }
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      }
    },
  );

  _authInitialized = true;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await _initializeNotificationServices();

  final prefs = await SharedPreferences.getInstance();
  final themeController = ThemeController(prefs);

  runApp(
    ThemeProvider(
      controller: themeController,
      child: const MyApp(),
    ),
  );
}

final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    final themeController = ThemeProvider.of(context);
    return MaterialApp(
      navigatorKey: navigatorKey,
      title: 'FXH Forex & Crypto Alerts',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.lightTheme,
      darkTheme: AppTheme.darkTheme,
      themeMode: themeController.themeMode,
      builder: (context, child) {
        return ConnectivityWrapper(child: child!);
      },
      home: const SplashScreen(),
    );
  }
}

class ConnectivityWrapper extends StatefulWidget {
  final Widget child;
  const ConnectivityWrapper({super.key, required this.child});

  @override
  State<ConnectivityWrapper> createState() => _ConnectivityWrapperState();
}

class _ConnectivityWrapperState extends State<ConnectivityWrapper> {
  bool _isOffline = false;
  bool _showBackOnline = false;
  StreamSubscription? _subscription;

  @override
  void initState() {
    super.initState();
    _isOffline = !MarketStreamService.instance.isOnline;
    _subscription = MarketStreamService.instance.connectivityStream.listen((isOnline) {
      if (mounted) {
        if (_isOffline && isOnline) {
          setState(() {
            _isOffline = false;
            _showBackOnline = true;
          });
          Future.delayed(const Duration(seconds: 3), () {
            if (mounted) setState(() => _showBackOnline = false);
          });
        } else if (!_isOffline && !isOnline) {
          setState(() {
            _isOffline = true;
            _showBackOnline = false;
          });
        }
      }
    });

  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(child: widget.child),
        AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          height: (_isOffline || _showBackOnline) ? 32 : 0,
          width: double.infinity,
          color: _isOffline ? const Color(0xFFFF4C29) : const Color(0xFF2ECC71),
          child: Material(
            color: Colors.transparent,
            child: Center(
              child: Text(
                _isOffline ? 'No Internet Connection' : 'Back Online',
                style: GoogleFonts.poppins(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
