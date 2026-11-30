import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_windowmanager_plus/flutter_windowmanager_plus.dart';
import '../../../services/secure_storage.dart';
import '../../../main.dart' show initializeAuth;
import '../../alerts/presentation/alerts_dashboard_screen.dart';
import '../../splash/presentation/onboarding_screen.dart';
import 'email_verification_screen.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  bool _isLogin = true;
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _rememberMe = false;
  bool _acceptPrivacy = false;
  DateTime? _lastLoginAttempt;

  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    FlutterWindowManagerPlus.addFlags(FlutterWindowManagerPlus.FLAG_SECURE);
  }

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    FlutterWindowManagerPlus.clearFlags(FlutterWindowManagerPlus.FLAG_SECURE);
    super.dispose();
  }

  Future<void> _handleAuth() async {
    if (_isLoading) return;
    final email = _emailController.text.trim();
    final password = _passwordController.text.trim();

    if (email.isEmpty || password.isEmpty) {
      _showSnackbar('Please fill in all fields');
      return;
    }

    if (!_isLogin) {
      final confirmPassword = _confirmPasswordController.text.trim();
      if (password != confirmPassword) {
        _showSnackbar('Passwords do not match');
        return;
      }
      if (password.length < 8) {
        _showSnackbar('Password must be at least 8 characters.');
        return;
      }
      if (!_acceptPrivacy) {
        _showSnackbar('Please accept the Privacy Policy');
        return;
      }
    }

    if (_lastLoginAttempt != null &&
        DateTime.now().difference(_lastLoginAttempt!).inSeconds < 3) {
      _showSnackbar('Please wait a moment before trying again.');
      return;
    }
    _lastLoginAttempt = DateTime.now();

    setState(() => _isLoading = true);

    try {
      final connectivityResult = await Connectivity().checkConnectivity();
      if (!mounted) return;
      if (connectivityResult.every((r) => r == ConnectivityResult.none)) {
        _showSnackbar('No internet connection. Please connect and try again.');
        return;
      }

      await initializeAuth().timeout(const Duration(seconds: 10));
      final sessionStorage = SecureSupabaseLocalStorage.instance;
      if (_isLogin) {
        final previousChoice = sessionStorage.rememberSession;
        sessionStorage.rememberSession = _rememberMe;
        final AuthResponse response;
        try {
          response = await Supabase.instance.client.auth.signInWithPassword(
            email: email,
            password: password,
          );
        } catch (_) {
          sessionStorage.rememberSession = previousChoice;
          rethrow;
        }

        final session = response.session!;
        try {
          await sessionStorage.saveSession(session);
        } catch (_) {
          _showSnackbar('Could not save your Remember Me choice.');
        }

        if (mounted) {
          final username = session.user.userMetadata?['username'] as String?;
          final nextScreen = username == null || username.trim().isEmpty
              ? const OnboardingScreen(showProfileSetupInitially: true)
              : const AlertsDashboardScreen();
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(builder: (_) => nextScreen),
          );
        }
      } else {
        sessionStorage.rememberSession = true;
        final response = await Supabase.instance.client.auth.signUp(
          email: email,
          password: password,
        );

        if (mounted) {
          if (response.session != null) {
            final userMetadata = response.user?.userMetadata;
            final username = userMetadata?['username'] as String?;
            if (username == null || username.trim().isEmpty) {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(
                  builder: (_) => const OnboardingScreen(showProfileSetupInitially: true),
                ),
              );
            } else {
              Navigator.of(context).pushReplacement(
                MaterialPageRoute(builder: (_) => const AlertsDashboardScreen()),
              );
            }
          } else {
            Navigator.of(context).pushReplacement(
              MaterialPageRoute(
                builder: (_) => EmailVerificationScreen(email: email),
              ),
            );
          }
        }
      }
    } on AuthException catch (e) {
      final msg = e.message.toLowerCase();
      if (msg.contains('email not confirmed') || msg.contains('not confirmed') || e.code == 'email_not_confirmed') {
        if (mounted) {
          Navigator.of(context).pushReplacement(
            MaterialPageRoute(
              builder: (_) => EmailVerificationScreen(email: email),
            ),
          );
        }
      } else if (msg.contains('invalid login') || msg.contains('invalid credentials') || msg.contains('wrong password')) {
        _showSnackbar('Incorrect email or password. Please try again.');
      } else if (msg.contains('user already registered') || msg.contains('already exists')) {
        _showSnackbar('An account with this email already exists.');
      } else if (msg.contains('weak password') || msg.contains('password should be')) {
        _showSnackbar('Password is too weak. Use at least 8 characters.');
      } else {
        _showSnackbar('Something went wrong. Please try again later.');
      }
    } catch (e) {
      _showSnackbar('Connection failed. Please check your internet and try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _handleForgotPassword() async {
    final formKey = GlobalKey<FormState>();
    var resetEmail = _emailController.text.trim();
    final email = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Reset password'),
        content: Form(
          key: formKey,
          child: TextFormField(
            initialValue: resetEmail,
            autofocus: true,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            decoration: const InputDecoration(labelText: 'Email address'),
            onChanged: (value) => resetEmail = value.trim(),
            validator: (value) => RegExp(r'^[^@\s]+@[^@\s]+$').hasMatch(value?.trim() ?? '')
                ? null
                : 'Enter a valid email address.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.of(context).pop(resetEmail);
              }
            },
            child: const Text('Send reset link'),
          ),
        ],
      ),
    );
    if (email == null || !mounted) return;

    setState(() => _isLoading = true);

    try {
      final connectivity = await Connectivity().checkConnectivity();
      if (connectivity.every((result) => result == ConnectivityResult.none)) {
        _showSnackbar('No internet connection. Please connect and try again.');
        return;
      }
      await initializeAuth().timeout(const Duration(seconds: 10));
      await Supabase.instance.client.auth.resetPasswordForEmail(
        email,
        redirectTo: kIsWeb
            ? '${Uri.base.origin}${Uri.base.path}'
            : 'io.supabase.fxhalerts://login-callback',
      );
      _showSnackbar(
        'If the account exists, check your email for the reset link. Open it on this device.',
        isError: false,
      );
    } on AuthException catch (error) {
      _showSnackbar(error.statusCode == '429'
          ? 'Wait a minute before requesting another reset link.'
          : 'Could not send a reset link. Please try again.');
    } catch (_) {
      _showSnackbar('Could not send a reset link. Please try again.');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showSnackbar(String message, {bool isError = true}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? const Color(0xFFFF4C29) : const Color(0xFF2ECC71),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24.0, vertical: 20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 40),
              Text(
                _isLogin ? 'Welcome Back.' : 'Create Account.',
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _isLogin
                    ? 'Log in to manage your Forex, Gold & Crypto alerts.'
                    : 'Start receiving 24/7 server-side Forex & Crypto alerts.',
                style: TextStyle(color: Colors.grey[400], fontSize: 16),
              ),
              const SizedBox(height: 48),
              TextField(
                controller: _emailController,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(
                  hintText: 'Email Address',
                  prefixIcon: Icon(Icons.email_outlined, color: Colors.grey, size: 20),
                ),
              ),
              const SizedBox(height: 20),
              TextField(
                controller: _passwordController,
                obscureText: _obscurePassword,
                decoration: InputDecoration(
                  hintText: 'Password',
                  prefixIcon: const Icon(Icons.lock_outline, color: Colors.grey, size: 20),
                  suffixIcon: IconButton(
                    icon: Icon(
                      _obscurePassword ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      color: Colors.grey,
                      size: 20,
                    ),
                    onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                  ),
                ),
              ),
              if (!_isLogin) ...[
                const SizedBox(height: 20),
                TextField(
                  controller: _confirmPasswordController,
                  obscureText: _obscurePassword,
                  decoration: const InputDecoration(
                    hintText: 'Confirm Password',
                    prefixIcon: Icon(Icons.lock_reset_outlined, color: Colors.grey, size: 20),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              if (_isLogin)
                Row(
                  children: [
                    SizedBox(
                      height: 24,
                      width: 24,
                      child: Checkbox(
                        value: _rememberMe,
                        onChanged: _isLoading
                            ? null
                            : (val) => setState(() => _rememberMe = val ?? false),
                        activeColor: colorScheme.primary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text('Remember me', style: TextStyle(color: Colors.grey, fontSize: 14)),
                    const Spacer(),
                    TextButton(
                      onPressed: _isLoading ? null : _handleForgotPassword,
                      child: Text(
                        'Forgot Password?',
                        style: TextStyle(color: colorScheme.primary, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                )
              else
                Row(
                  children: [
                    SizedBox(
                      height: 24,
                      width: 24,
                      child: Checkbox(
                        value: _acceptPrivacy,
                        onChanged: (val) => setState(() => _acceptPrivacy = val ?? false),
                        activeColor: colorScheme.primary,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'I accept the Privacy Policy and Terms of Service',
                        style: TextStyle(color: Colors.grey[400], fontSize: 13),
                      ),
                    ),
                  ],
                ),
              const SizedBox(height: 40),
              ElevatedButton(
                onPressed: _isLoading ? null : _handleAuth,
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                      )
                    : Text(_isLogin ? 'LOG IN' : 'SIGN UP'),
              ),
              const SizedBox(height: 24),
              Center(
                child: TextButton(
                  onPressed: _isLoading
                      ? null
                      : () => setState(() => _isLogin = !_isLogin),
                  child: RichText(
                    text: TextSpan(
                      text: _isLogin ? "Don't have an account? " : "Already have an account? ",
                      style: const TextStyle(color: Colors.grey),
                      children: [
                        TextSpan(
                          text: _isLogin ? 'Sign up' : 'Log in',
                          style: TextStyle(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
