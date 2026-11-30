import 'dart:async';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../services/secure_storage.dart';
import '../../../core/services/market_stream_service.dart';
import '../../../core/version_utils.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../alerts/presentation/alerts_dashboard_screen.dart';
import 'onboarding_screen.dart';
import '../../../main.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> with SingleTickerProviderStateMixin {
  late AnimationController _animationController;
  late Animation<double> _scaleAnimation;
  late Animation<double> _opacityAnimation;
  bool _needsUpdate = false;
  String? _errorMessage;
  String? _updateUrl;
  String? _startupError;
  Widget? _nextScreen;
  bool _isInitDone = false;
  bool _isFirstLoop = true;

  @override
  void initState() {
    super.initState();

    _animationController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2000),
    );

    _scaleAnimation = CurvedAnimation(
      parent: _animationController,
      curve: const Interval(0.0, 0.25, curve: Curves.easeOutBack),
    );

    _opacityAnimation = CurvedAnimation(
      parent: _animationController,
      curve: const Interval(0.0, 0.25, curve: Curves.easeIn),
    );

    _playAnimationLoop();
    _initializeApp();
    MarketStreamService.instance.initialize();
  }

  @override
  void dispose() {
    _animationController.dispose();
    super.dispose();
  }

  Future<void> _playAnimationLoop() async {
    while (mounted && (!_isInitDone || _startupError != null)) {
      _animationController.reset();
      await _animationController.forward();
      _isFirstLoop = false;
    }
    final nextScreen = _nextScreen;
    if (mounted && nextScreen != null && ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => nextScreen),
      );
    }
  }

  Future<void> _initializeApp() async {
    try {
      await initializeAuth();
      await _checkForRequiredUpdate();
      if (!_needsUpdate && mounted) {
        _nextScreen = await _resolveNextScreen();
      }
    } catch (e) {
      debugPrint('Could not restore sign-in (${e.runtimeType}).');
      _startupError = 'Could not check your sign-in. Please try again.';
    } finally {
      if (mounted) setState(() => _isInitDone = true);
    }
  }

  void _retryInitialization() {
    if (!_isInitDone) return;
    setState(() {
      _isInitDone = false;
      _startupError = null;
    });
    _initializeApp();
  }

  Future<void> _checkForRequiredUpdate() async {
    try {
      final packageInfo = await PackageInfo.fromPlatform();
      final response = await Supabase.instance.client
          .from('app_settings')
          .select('minimum_version, update_url')
          .single()
          .timeout(const Duration(seconds: 6));

      final String minimumVersion = response['minimum_version'];
      final String updateUrl = response['update_url'];
      if (mounted && VersionUtils.isVersionLessThan(packageInfo.version, minimumVersion)) {
        setState(() {
          _needsUpdate = true;
          _updateUrl = updateUrl;
          _errorMessage = 'Update Required. Please download the latest version of FXH Forex & Crypto Alerts to continue.';
        });
      }
    } catch (error) {
      debugPrint('Could not check for an app update (${error.runtimeType}).');
    }
  }

  Future<Widget> _resolveNextScreen() async {
    final auth = Supabase.instance.client.auth;
    if (auth.currentSession?.isExpired ?? false) {
      try {
        await auth.refreshSession().timeout(const Duration(seconds: 10));
      } on AuthException {
        if (auth.currentSession != null) rethrow;
      }
    }

    final session = auth.currentSession;
    if (session != null) {
      await SecureSupabaseLocalStorage.instance.saveSession(session);
      final username = session.user.userMetadata?['username'] as String?;
      return username == null || username.trim().isEmpty
          ? const OnboardingScreen(showProfileSetupInitially: true)
          : const AlertsDashboardScreen();
    }

    final prefs = await SharedPreferences.getInstance();
    return (prefs.getBool('onboarding_completed') ?? false)
        ? const AuthScreen()
        : const OnboardingScreen();
  }

  Future<void> _launchUpdateUrl() async {
    if (_updateUrl == null) return;
    final url = Uri.parse(_updateUrl!);
    if (await canLaunchUrl(url)) {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final isLight = Theme.of(context).brightness == Brightness.light;

    return Scaffold(
      backgroundColor: isLight ? const Color(0xFFF7F9FA) : const Color(0xFF0E0E10),
      body: Stack(
        children: [
          Center(
            child: AnimatedBuilder(
              animation: _animationController,
              builder: (context, child) {
                final t = _animationController.value;
                final double currentOpacity = _isFirstLoop ? _opacityAnimation.value : 1.0;
                final double currentScale = _isFirstLoop ? _scaleAnimation.value : 1.0;

                double cyanOffsetX = 0.0;
                double cyanOffsetY = 0.0;
                double magentaOffsetX = 0.0;
                double magentaOffsetY = 0.0;

                if (t >= 0.5) {
                  final glitchTime = (t - 0.5) / 0.5;
                  final envelope = (1.0 - glitchTime) * (1.0 - glitchTime);
                  final angle = glitchTime * 95.0;
                  final waveX = sin(angle) * cos(angle * 0.7);
                  final waveY = cos(angle * 1.3);

                  cyanOffsetX = -10.0 * waveX * envelope;
                  cyanOffsetY = -1.5 * waveY * envelope;
                  magentaOffsetX = 10.0 * waveX * envelope;
                  magentaOffsetY = 1.5 * waveY * envelope;
                }

                return Opacity(
                  opacity: currentOpacity,
                  child: Transform.scale(
                    scale: currentScale,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.translate(
                          offset: Offset(cyanOffsetX, cyanOffsetY),
                          child: SvgPicture.string(
                            kCyanLogoSvg,
                            width: 204,
                            height: 98,
                          ),
                        ),
                        Transform.translate(
                          offset: Offset(magentaOffsetX, magentaOffsetY),
                          child: SvgPicture.string(
                            kMagentaLogoSvg,
                            width: 204,
                            height: 98,
                          ),
                        ),
                        SvgPicture.string(
                          isLight
                              ? kWhiteLogoSvg.replaceAll('#F4F7FF', '#1E293B')
                              : kWhiteLogoSvg,
                          width: 204,
                          height: 98,
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 40.0, vertical: 32.0),
                child: _startupError != null
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_startupError!, textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          ElevatedButton(
                            onPressed: _retryInitialization,
                            child: const Text('TRY AGAIN'),
                          ),
                        ],
                      )
                    : _needsUpdate
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _errorMessage ?? 'Update Required',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Colors.grey,
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 24),
                          ElevatedButton(
                            onPressed: _launchUpdateUrl,
                            style: ElevatedButton.styleFrom(
                              backgroundColor: colorScheme.primary,
                              foregroundColor: Colors.black,
                            ),
                            child: const Text('DOWNLOAD LATEST VERSION'),
                          ),
                        ],
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'A Fxhitman Product',
                            style: TextStyle(
                              fontFamily: 'Poppins',
                              color: Colors.grey[600],
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

const String kCyanLogoSvg = '''
<svg width="204" height="98" viewBox="0 0 204 98" fill="none" xmlns="http://www.w3.org/2000/svg">
<g opacity="0.7">
<path d="M29.6616 0H25.7716C23.0862 0 20.9092 1.85916 20.9092 4.15254V92.1864C20.9092 94.4798 23.0862 96.339 25.7716 96.339H29.6616C32.3471 96.339 34.5241 94.4798 34.5241 92.1864V4.15254C34.5241 1.85916 32.3471 0 29.6616 0Z" fill="#00E8FF"/>
<path d="M73.4237 0H25.7716C23.0862 0 20.9092 1.85916 20.9092 4.15254V7.47458C20.9092 9.76796 23.0862 11.6271 25.7716 11.6271H73.4237C76.1091 11.6271 78.2861 9.76796 78.2861 7.47458V4.15254C78.2861 1.85916 76.1091 0 73.4237 0Z" fill="#00E8FF"/>
<path d="M60.7813 34.8814H25.7716C23.0862 34.8814 20.9092 36.7405 20.9092 39.0339V42.3559C20.9092 44.6493 23.0862 46.5085 25.7716 46.5085H60.7813C63.4668 46.5085 65.6438 44.6493 65.6438 42.3559V39.0339C65.6438 36.7405 63.4668 34.8814 60.7813 34.8814Z" fill="#00E8FF"/>
<path d="M83.1479 3.32205H98.7078L131.772 93.017H116.213L83.1479 3.32205Z" fill="#00E8FF"/>
<path d="M131.772 3.32205H116.213L83.1479 93.017H98.7078L131.772 3.32205Z" fill="#00E8FF"/>
<path d="M152.195 0H148.305C145.619 0 143.442 1.85916 143.442 4.15254V92.1864C143.442 94.4798 145.619 96.339 148.305 96.339H152.195C154.88 96.339 157.057 94.4798 157.057 92.1864V4.15254C157.057 1.85916 154.88 0 152.195 0Z" fill="#00E8FF"/>
<path d="M192.067 0H188.177C185.492 0 183.315 1.85916 183.315 4.15254V92.1864C183.315 94.4798 185.492 96.339 188.177 96.339H192.067C194.753 96.339 196.93 94.4798 196.93 92.1864V4.15254C196.93 1.85916 194.753 0 192.067 0Z" fill="#00E8FF"/>
<path d="M192.067 41.5254H148.305C145.619 41.5254 143.442 43.3846 143.442 45.678V49C143.442 51.2934 145.619 53.1525 148.305 53.1525H192.067C194.752 53.1525 196.929 51.2934 196.929 49V45.678C196.929 43.3846 194.752 41.5254 192.067 41.5254Z" fill="#00E8FF"/>
</g>
<g opacity="0.85">
<mask id="mask0_26_852" style="mask-type:luminance" maskUnits="userSpaceOnUse" x="13" y="3" width="182" height="19">
<path d="M189.636 3.32207H18.4772C15.7917 3.32207 13.6147 5.18123 13.6147 7.47462V17.4407C13.6147 19.7341 15.7917 21.5933 18.4772 21.5933H189.636C192.321 21.5933 194.498 19.7341 194.498 17.4407V7.47462C194.498 5.18123 192.321 3.32207 189.636 3.32207Z" fill="white"/>
</mask>
<g mask="url(#mask0_26_852)">
<g opacity="0.65">
<path d="M38.8989 3.8147e-05H35.0089C32.3235 3.8147e-05 30.1465 1.85919 30.1465 4.15258V92.1865C30.1465 94.4799 32.3235 96.339 35.0089 96.339H38.8989C41.5844 96.339 43.7614 94.4799 43.7614 92.1865V4.15258C43.7614 1.85919 41.5844 3.8147e-05 38.8989 3.8147e-05Z" fill="#00E8FF"/>
<path d="M82.661 3.8147e-05H35.0089C32.3235 3.8147e-05 30.1465 1.85919 30.1465 4.15258V7.47461C30.1465 9.768 32.3235 11.6272 35.0089 11.6272H82.661C85.3465 11.6272 87.5234 9.768 87.5234 7.47461V4.15258C87.5234 1.85919 85.3465 3.8147e-05 82.661 3.8147e-05Z" fill="#00E8FF"/>
<path d="M92.3867 3.32209H107.947L141.011 93.017H125.451L92.3867 3.32209Z" fill="#00E8FF"/>
<path d="M161.434 3.8147e-05H157.544C154.858 3.8147e-05 152.681 1.85919 152.681 4.15258V92.1865C152.681 94.4799 154.858 96.339 157.544 96.339H161.434C164.119 96.339 166.296 94.4799 166.296 92.1865V4.15258C166.296 1.85919 164.119 3.8147e-05 161.434 3.8147e-05Z" fill="#00E8FF"/>
<path d="M201.306 3.8147e-05H197.416C194.731 3.8147e-05 192.554 1.85919 192.554 4.15258V92.1865C192.554 94.4799 194.731 96.339 197.416 96.339H201.306C203.992 96.339 206.169 94.4799 206.169 92.1865V4.15258C206.169 1.85919 203.992 3.8147e-05 201.306 3.8147e-05Z" fill="#00E8FF"/>
</g>
</g>
<mask id="mask2_26_852" style="mask-type:luminance" maskUnits="userSpaceOnUse" x="12" y="81" width="182" height="17">
<path d="M188.662 81.3898H17.5041C14.8186 81.3898 12.6416 83.249 12.6416 85.5424V93.8475C12.6416 96.1408 14.8186 98 17.5041 98H188.662C191.348 98 193.525 96.1408 193.525 93.8475V85.5424C193.525 83.249 191.348 81.3898 188.662 81.3898Z" fill="white"/>
</mask>
<g mask="url(#mask2_26_852)">
<g opacity="0.55">
<path d="M91.4141 3.32203H106.974L140.039 93.0169H124.479L91.4141 3.32203Z" fill="#00E8FF"/>
<path d="M140.039 3.32203H124.479L91.4141 93.0169H106.974L140.039 3.32203Z" fill="#00E8FF"/>
</g>
</g>
</g>
</svg>
''';

const String kMagentaLogoSvg = '''
<svg width="204" height="98" viewBox="0 0 204 98" fill="none" xmlns="http://www.w3.org/2000/svg">
<g opacity="0.55">
<path d="M36.4687 0H32.5788C29.8933 0 27.7163 1.85916 27.7163 4.15254V92.1864C27.7163 94.4798 29.8933 96.339 32.5788 96.339H36.4687C39.1542 96.339 41.3312 94.4798 41.3312 92.1864V4.15254C41.3312 1.85916 39.1542 0 36.4687 0Z" fill="#FF2BD6"/>
<path d="M80.2308 0H32.5788C29.8933 0 27.7163 1.85916 27.7163 4.15254V7.47458C27.7163 9.76796 29.8933 11.6271 32.5788 11.6271H80.2308C82.9163 11.6271 85.0933 9.76796 85.0933 7.47458V4.15254C85.0933 1.85916 82.9163 0 80.2308 0Z" fill="#FF2BD6"/>
<path d="M67.5884 34.8814H32.5788C29.8933 34.8814 27.7163 36.7405 27.7163 39.0339V42.3559C27.7163 44.6493 29.8933 46.5085 32.5788 46.5085H67.5884C70.2739 46.5085 72.4509 44.6493 72.4509 42.3559V39.0339C72.4509 36.7405 70.2739 34.8814 67.5884 34.8814Z" fill="#FF2BD6"/>
<path d="M89.9551 3.32205H105.515L138.58 93.017H123.02L89.9551 3.32205Z" fill="#FF2BD6"/>
<path d="M138.58 3.32205H123.02L89.9551 93.017H105.515L138.58 3.32205Z" fill="#FF2BD6"/>
<path d="M159.002 0H155.112C152.427 0 150.25 1.85916 150.25 4.15254V92.1864C150.25 94.4798 152.427 96.339 155.112 96.339H159.002C161.687 96.339 163.864 94.4798 163.864 92.1864V4.15254C163.864 1.85916 161.687 0 159.002 0Z" fill="#FF2BD6"/>
<path d="M198.874 0H194.985C192.299 0 190.122 1.85916 190.122 4.15254V92.1864C190.122 94.4798 192.299 96.339 194.985 96.339H198.874C201.56 96.339 203.737 94.4798 203.737 92.1864V4.15254C203.737 1.85916 201.56 0 198.874 0Z" fill="#FF2BD6"/>
<path d="M198.874 41.5254H155.112C152.427 41.5254 150.25 43.3846 150.25 45.678V49C150.25 51.2934 152.427 53.1525 155.112 53.1525H198.874C201.56 53.1525 203.737 51.2934 203.737 49V45.678C203.737 43.3846 201.56 41.5254 198.874 41.5254Z" fill="#FF2BD6"/>
</g>
<g opacity="0.85">
<mask id="mask1_26_852" style="mask-type:luminance" maskUnits="userSpaceOnUse" x="0" y="41" width="181" height="23">
<path d="M175.048 41.5255H5.83495C2.61239 41.5255 0 43.7564 0 46.5085V58.9661C0 61.7182 2.61239 63.9492 5.83495 63.9492H175.048C178.271 63.9492 180.883 61.7182 180.883 58.9661V46.5085C180.883 43.7564 178.271 41.5255 175.048 41.5255Z" fill="white"/>
</mask>
<g mask="url(#mask1_26_852)">
<g opacity="0.55">
<path d="M25.2842 1.52588e-05H21.3942C18.7087 1.52588e-05 16.5317 1.85917 16.5317 4.15256V92.1864C16.5317 94.4798 18.7087 96.339 21.3942 96.339H25.2842C27.9696 96.339 30.1466 94.4798 30.1466 92.1864V4.15256C30.1466 1.85917 27.9696 1.52588e-05 25.2842 1.52588e-05Z" fill="#FF2BD6"/>
<path d="M56.4039 34.8814H21.3942C18.7087 34.8814 16.5317 36.7405 16.5317 39.0339V42.3559C16.5317 44.6493 18.7087 46.5085 21.3942 46.5085H56.4039C59.0893 46.5085 61.2663 44.6493 61.2663 42.3559V39.0339C61.2663 36.7405 59.0893 34.8814 56.4039 34.8814Z" fill="#FF2BD6"/>
<path d="M127.397 3.32207H111.837L78.772 93.017H94.3318L127.397 3.32207Z" fill="#FF2BD6"/>
<path d="M187.691 41.5254H143.929C141.243 41.5254 139.066 43.3846 139.066 45.678V49C139.066 51.2934 141.243 53.1526 143.929 53.1526H187.691C190.376 53.1526 192.553 51.2934 192.553 49V45.678C192.553 43.3846 190.376 41.5254 187.691 41.5254Z" fill="#FF2BD6"/>
</g>
</g>
</g>
</svg>
''';

const String kWhiteLogoSvg = '''
<svg width="204" height="98" viewBox="0 0 204 98" fill="none" xmlns="http://www.w3.org/2000/svg">
<g opacity="0.98">
<path d="M33.0644 0H29.1745C26.489 0 24.312 1.85916 24.312 4.15254V92.1864C24.312 94.4798 26.489 96.339 29.1745 96.339H33.0644C35.7499 96.339 37.9269 94.4798 37.9269 92.1864V4.15254C37.9269 1.85916 35.7499 0 33.0644 0Z" fill="#F4F7FF"/>
<path d="M76.8265 0H29.1745C26.489 0 24.312 1.85916 24.312 4.15254V7.47458C24.312 9.76796 26.489 11.6271 29.1745 11.6271H76.8265C79.512 11.6271 81.689 9.76796 81.689 7.47458V4.15254C81.689 1.85916 79.512 0 76.8265 0Z" fill="#F4F7FF"/>
<path d="M64.1841 34.8814H29.1745C26.489 34.8814 24.312 36.7405 24.312 39.0339V42.3559C24.312 44.6493 26.489 46.5085 29.1745 46.5085H64.1841C66.8696 46.5085 69.0466 44.6493 69.0466 42.3559V39.0339C69.0466 36.7405 66.8696 34.8814 64.1841 34.8814Z" fill="#F4F7FF"/>
<path d="M86.5508 3.32205H102.111L135.175 93.017H119.615L86.5508 3.32205Z" fill="#F4F7FF"/>
<path d="M135.175 3.32205H119.615L86.5508 93.017H102.111L135.175 3.32205Z" fill="#F4F7FF"/>
<path d="M155.599 0H151.709C149.024 0 146.847 1.85916 146.847 4.15254V92.1864C146.847 94.4798 149.024 96.339 151.709 96.339H155.599C158.285 96.339 160.462 94.4798 160.462 92.1864V4.15254C160.462 1.85916 158.285 0 155.599 0Z" fill="#F4F7FF"/>
<path d="M195.47 0H191.58C188.895 0 186.718 1.85916 186.718 4.15254V92.1864C186.718 94.4798 188.895 96.339 191.58 96.339H195.47C198.156 96.339 200.333 94.4798 200.333 92.1864V4.15254C200.333 1.85916 198.156 0 195.47 0Z" fill="#F4F7FF"/>
<path d="M195.471 41.5254H151.709C149.024 41.5254 146.847 43.3846 146.847 45.678V49C146.847 51.2934 149.024 53.1525 151.709 53.1525H195.471C198.157 53.1525 200.334 51.2934 200.334 49V45.678C200.334 43.3846 198.157 41.5254 195.471 41.5254Z" fill="#F4F7FF"/>
</g>
</svg>
''';
