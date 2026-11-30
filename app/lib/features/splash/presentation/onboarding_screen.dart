import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../auth/presentation/auth_screen.dart';
import '../../alerts/presentation/alerts_dashboard_screen.dart';

class ProfileAvatar {
  final String label;
  final Color color;
  final IconData icon;

  const ProfileAvatar({
    required this.label,
    required this.color,
    required this.icon,
  });
}

// Section 3.3: Exact Preset Trader Avatars from Blueprint
const List<ProfileAvatar> kPresetAvatars = [
  ProfileAvatar(label: 'Sniper', color: Color(0xFFF9C436), icon: Icons.radar_rounded),
  ProfileAvatar(label: 'Bull',   color: Color(0xFF2ECC71), icon: Icons.trending_up_rounded),
  ProfileAvatar(label: 'Bear',   color: Color(0xFFFF4C29), icon: Icons.trending_down_rounded),
  ProfileAvatar(label: 'Cyber',  color: Color(0xFF00BCD4), icon: Icons.psychology_rounded),
  ProfileAvatar(label: 'Vibe',   color: Color(0xFF7B61FF), icon: Icons.bolt_rounded),
  ProfileAvatar(label: 'Crown',  color: Color(0xFFE91E63), icon: Icons.workspace_premium_rounded),
];

const Set<String> _kUsernameBlacklistExact = {
  'admin',
  'administrator',
  'moderator',
  'support',
  'system',
  'staff',
  'root',
  'null',
  'undefined',
  'fxhitman',
};

class OnboardingScreen extends StatefulWidget {
  final bool showProfileSetupInitially;
  const OnboardingScreen({super.key, this.showProfileSetupInitially = false});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final PageController _pageController = PageController();
  int _currentPage = 0;
  bool _showProfileSetup = false;
  final TextEditingController _usernameController = TextEditingController();
  final TextEditingController _referralController = TextEditingController();
  int _selectedAvatarIndex = 0;
  bool _isLoading = false;
  List<String> _usernameSuggestions = [];
  int _setupStep = 0;
  String _selectedTraderType = 'retail';

  void _generateSuggestions(String baseName) {
    final ms = DateTime.now().millisecond;
    setState(() {
      _usernameSuggestions = [
        '$baseName${ms % 900 + 100}',
        '${baseName}_trade',
        '${baseName}_fx',
      ];
    });
  }

  @override
  void initState() {
    super.initState();
    _showProfileSetup = widget.showProfileSetupInitially;
  }

  final List<OnboardingData> _pages = [
    OnboardingData(
      title: '24/7 Server-Side Scanning',
      subtitle: 'Our cloud servers scan Forex Majors, Gold (XAU/USD), and Crypto 24/7 around the clock, so your phone doesn\'t have to.',
      type: 'scan',
    ),
    OnboardingData(
      title: 'Never Miss a Breakout',
      subtitle: 'Instant loud push alarms for London/NY session breakouts, Gold sweeps, and 24/7 Bitcoin & Altcoin levels.',
      type: 'spike',
    ),
    OnboardingData(
      title: 'Sniper Precision Execution',
      subtitle: 'Receive alerts with exact entry parameters, SMC tags, and HTF bias notes to maximize your edge in real-time.',
      type: 'sniper',
    ),
  ];

  @override
  void dispose() {
    _pageController.dispose();
    _usernameController.dispose();
    _referralController.dispose();
    super.dispose();
  }

  Future<void> _completeProfileSetup() async {
    final username = _usernameController.text.trim();
    if (username.length < 3) return;

    final navigator = Navigator.of(context);
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    final user = Supabase.instance.client.auth.currentUser;
    if (user == null) {
      scaffoldMessenger.showSnackBar(
        const SnackBar(content: Text('Session expired. Please log in again.')),
      );
      navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => const AuthScreen()),
      );
      return;
    }

    final lowercaseUsername = username.toLowerCase();
    if (_kUsernameBlacklistExact.contains(lowercaseUsername)) {
      scaffoldMessenger.showSnackBar(
        const SnackBar(
          content: Text('This username is already taken. Please try another one.'),
          backgroundColor: Colors.redAccent,
        ),
      );
      _generateSuggestions(username);
      return;
    }

    final referralCode = _referralController.text.trim().toUpperCase();
    String? referredByCode;

    setState(() => _isLoading = true);

    if (referralCode.isNotEmpty) {
      try {
        final referrer = await Supabase.instance.client
            .from('profiles')
            .select('id')
            .eq('referral_code', referralCode)
            .maybeSingle();

        if (referrer == null) {
          scaffoldMessenger.showSnackBar(
            const SnackBar(
              content: Text('Invalid referral code. Leave empty or enter a valid code.'),
              backgroundColor: Colors.redAccent,
            ),
          );
          setState(() => _isLoading = false);
          return;
        }
        referredByCode = referralCode;
      } catch (e) {
        debugPrint('Error validating referral code: $e');
      }
    }

    try {
      final existing = await Supabase.instance.client
          .from('profiles')
          .select('username')
          .ilike('username', username)
          .maybeSingle();

      if (existing != null) {
        scaffoldMessenger.showSnackBar(
          const SnackBar(
            content: Text('This username is already taken. Please try another one.'),
            backgroundColor: Colors.redAccent,
          ),
        );
        _generateSuggestions(username);
        return;
      }

      final newReferralCode = _generateReferralCode(username);

      try {
        await Supabase.instance.client.from('profiles').upsert({
          'id': user.id,
          'username': username,
          'avatar_index': _selectedAvatarIndex,
          'referral_code': newReferralCode,
          'referred_by': referredByCode,
          'trader_type': _selectedTraderType,
          'alert_mode': _selectedTraderType == 'smc' ? 'advanced' : 'simple',
        });
      } catch (dbErr) {
        try {
          await Supabase.instance.client.from('profiles').upsert({
            'id': user.id,
            'username': username,
            'avatar_index': _selectedAvatarIndex,
          });
        } catch (_) {}
      }

      await Supabase.instance.client.auth.updateUser(
        UserAttributes(
          data: {
            'username': username,
            'avatar_index': _selectedAvatarIndex,
            'trader_type': _selectedTraderType,
            'alert_mode': _selectedTraderType == 'smc' ? 'advanced' : 'simple',
          },
        ),
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool('onboarding_completed', true);
      await prefs.setString('trader_type', _selectedTraderType);
      await prefs.setBool('alert_creation_mode', _selectedTraderType == 'smc');

      navigator.pushReplacement(
        MaterialPageRoute(builder: (_) => const AlertsDashboardScreen()),
      );
    } catch (e) {
      try {
        await Supabase.instance.client.auth.updateUser(
          UserAttributes(
            data: {
              'username': username,
              'avatar_index': _selectedAvatarIndex,
              'trader_type': _selectedTraderType,
              'alert_mode': _selectedTraderType == 'smc' ? 'advanced' : 'simple',
            },
          ),
        );
        final prefs = await SharedPreferences.getInstance();
        await prefs.setBool('onboarding_completed', true);
        await prefs.setString('trader_type', _selectedTraderType);
        await prefs.setBool('alert_creation_mode', _selectedTraderType == 'smc');
        navigator.pushReplacement(
          MaterialPageRoute(builder: (_) => const AlertsDashboardScreen()),
        );
        return;
      } catch (_) {}

      scaffoldMessenger.showSnackBar(
        const SnackBar(
          content: Text('Something went wrong while saving your profile. Please try again.'),
          backgroundColor: Color(0xFFFF4C29),
        ),
      );
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  String _generateReferralCode(String username) {
    final clean = username.replaceAll(RegExp(r'[^a-zA-Z0-9]'), '').toUpperCase();
    final prefix = clean.length >= 3 ? clean.substring(0, 3) : '${clean}FXH'.substring(0, 3);
    final randomSuffix = (DateTime.now().microsecondsSinceEpoch % 1000).toString().padLeft(3, '7');
    return '$prefix$randomSuffix';
  }

  @override
  Widget build(BuildContext context) {
    if (_showProfileSetup) {
      return _buildProfileSetupView();
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0E0E10),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: PageView.builder(
                controller: _pageController,
                onPageChanged: (index) => setState(() => _currentPage = index),
                itemCount: _pages.length,
                itemBuilder: (context, index) {
                  final page = _pages[index];
                  switch (page.type) {
                    case 'scan':
                      return Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _buildServerScanGraphic(),
                        ),
                      );
                    case 'spike':
                      return Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _buildSnapChartGraphic(),
                        ),
                      );
                    default:
                      return Center(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: _buildSniperAlertGraphic(),
                        ),
                      );
                  }
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _pages[_currentPage].title,
                      style: GoogleFonts.poppins(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                        height: 1.1,
                        letterSpacing: -0.5,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _pages[_currentPage].subtitle,
                      style: GoogleFonts.nunito(
                        fontSize: 16,
                        color: Colors.grey[400],
                        height: 1.5,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(left: 32, right: 32, bottom: 48, top: 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: List.generate(
                      _pages.length,
                      (index) => AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        margin: const EdgeInsets.only(right: 8),
                        height: 8,
                        width: _currentPage == index ? 24 : 8,
                        decoration: BoxDecoration(
                          color: _currentPage == index
                              ? const Color(0xFFF9C436)
                              : Colors.grey[800],
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
                  GestureDetector(
                    key: const ValueKey('next_button'),
                    onTap: () async {
                      if (_currentPage == _pages.length - 1) {
                        final navigator = Navigator.of(context);
                        final prefs = await SharedPreferences.getInstance();
                        await prefs.setBool('onboarding_completed', true);
                        navigator.pushReplacement(
                          MaterialPageRoute(builder: (_) => const AuthScreen()),
                        );
                      } else {
                        _pageController.nextPage(
                          duration: const Duration(milliseconds: 500),
                          curve: Curves.easeInOut,
                        );
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8.0, horizontal: 12.0),
                      child: Text(
                        'Next',
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildProfileSetupView() {
    if (_setupStep == 0) {
      return _buildTradingStyleSelectionView();
    }

    final selectedAvatar = kPresetAvatars[_selectedAvatarIndex];

    return Scaffold(
      backgroundColor: const Color(0xFF0E0E10),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    if (_setupStep == 1) {
                      setState(() {
                        _setupStep = 0;
                      });
                      return;
                    }
                    final navigator = Navigator.of(context);
                    await Supabase.instance.client.auth.signOut();
                    navigator.pushReplacement(
                      MaterialPageRoute(builder: (_) => const AuthScreen()),
                    );
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
                    child: Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 24),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Set Up Profile',
                style: GoogleFonts.poppins(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Choose your trading identity and avatar.',
                style: GoogleFonts.nunito(
                  fontSize: 16,
                  color: Colors.grey[400],
                ),
              ),
              const SizedBox(height: 40),
              Center(
                child: Container(
                  width: 110,
                  height: 110,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selectedAvatar.color,
                  ),
                  child: Icon(
                    selectedAvatar.icon,
                    size: 54,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 32),
              Text(
                'Select Avatar',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.white70,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                height: 70,
                child: ListView.builder(
                  scrollDirection: Axis.horizontal,
                  physics: const BouncingScrollPhysics(),
                  itemCount: kPresetAvatars.length,
                  itemBuilder: (context, index) {
                    final avatar = kPresetAvatars[index];
                    final isSelected = _selectedAvatarIndex == index;
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _selectedAvatarIndex = index;
                        });
                      },
                      child: Container(
                        width: 60,
                        height: 60,
                        margin: const EdgeInsets.only(right: 12),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: avatar.color,
                          border: Border.all(
                            color: isSelected ? Colors.white : Colors.transparent,
                            width: 3,
                          ),
                        ),
                        child: Icon(
                          avatar.icon,
                          size: 28,
                          color: Colors.white,
                        ),
                      ),
                    );
                  },
                ),
              ),
              const SizedBox(height: 40),
              Text(
                'Username',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.white70,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _usernameController,
                maxLength: 15,
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
                onChanged: (_) {
                  setState(() {
                    _usernameSuggestions = [];
                  });
                },
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'Enter username',
                  hintStyle: TextStyle(color: Colors.grey[600]),
                  filled: true,
                  fillColor: const Color(0xFF1A1A1A),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: Color(0xFFF9C436), width: 1.5),
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Icon(Icons.lock_outline_rounded, color: Color(0xFFF9C436), size: 14),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Username is locked and cannot be changed after creation.',
                      style: GoogleFonts.nunito(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: const Color(0xFFF9C436),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 24),
              Text(
                'Referral Code (Optional)',
                style: GoogleFonts.poppins(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: Colors.white70,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _referralController,
                maxLength: 10,
                style: GoogleFonts.poppins(
                  color: Colors.white,
                  fontWeight: FontWeight.w600,
                  fontSize: 16,
                ),
                decoration: InputDecoration(
                  counterText: '',
                  hintText: 'Enter friend\'s code (e.g. FXH58X)',
                  hintStyle: TextStyle(color: Colors.grey[600]),
                  filled: true,
                  fillColor: const Color(0xFF1A1A1A),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(16),
                    borderSide: const BorderSide(color: Color(0xFFF9C436), width: 1.5),
                  ),
                ),
              ),
              if (_usernameSuggestions.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  'Suggested Usernames:',
                  style: GoogleFonts.poppins(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Colors.grey[400],
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: _usernameSuggestions.map((suggestion) {
                    return GestureDetector(
                      onTap: () {
                        setState(() {
                          _usernameController.text = suggestion;
                          _usernameSuggestions = [];
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1F1F1F),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: const Color(0xFFF9C436).withValues(alpha: 0.3),
                            width: 1,
                          ),
                        ),
                        child: Text(
                          suggestion,
                          style: GoogleFonts.poppins(
                            color: const Color(0xFFF9C436),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 48),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  onPressed: (_usernameController.text.trim().length >= 3 && !_isLoading)
                      ? _completeProfileSetup
                      : null,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFF9C436),
                    foregroundColor: Colors.black,
                    disabledBackgroundColor: const Color(0xFF2A2A2A),
                    disabledForegroundColor: Colors.grey[600],
                    minimumSize: const Size(double.infinity, 56),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text(
                          'COMPLETE SETUP',
                          style: GoogleFonts.poppins(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            letterSpacing: 0.5,
                          ),
                        ),
                ),
              ),
              const SizedBox(height: 40),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTradingStyleSelectionView() {
    return Scaffold(
      backgroundColor: const Color(0xFF0E0E10),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () async {
                    final navigator = Navigator.of(context);
                    await Supabase.instance.client.auth.signOut();
                    navigator.pushReplacement(
                      MaterialPageRoute(builder: (_) => const AuthScreen()),
                    );
                  },
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8.0, horizontal: 4.0),
                    child: Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 24),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Welcome to FXH',
                style: GoogleFonts.poppins(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: const Color(0xFFF9C436),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose Your Style',
                style: GoogleFonts.poppins(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                  letterSpacing: -1,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'What best describes your trading style? This personalizes your Forex & Crypto experience.',
                style: GoogleFonts.nunito(
                  fontSize: 15,
                  color: Colors.grey[400],
                ),
              ),
              const SizedBox(height: 36),
              _buildTraderStyleCard(
                type: 'retail',
                title: '📊 RETAIL TRADER',
                description: 'I trade using classic Support/Resistance, breakouts, chart patterns, and standard indicators.',
                icon: Icons.show_chart_rounded,
                color: const Color(0xFF2ECC71),
              ),
              const SizedBox(height: 16),
              _buildTraderStyleCard(
                type: 'smc',
                title: '🏛️ SMART MONEY (SMC) TRADER',
                description: 'I trade using Order Blocks, Fair Value Gaps (FVG), liquidity sweeps, and market structure shifts (CHoCH/BOS).',
                icon: Icons.radar_rounded,
                color: const Color(0xFFF9C436),
              ),
              const SizedBox(height: 16),
              _buildTraderStyleCard(
                type: 'newTrader',
                title: '🌱 NEW TO TRADING',
                description: 'I am still learning to trade. Keep the interface clean, simple, and helper-guided.',
                icon: Icons.child_care_rounded,
                color: const Color(0xFF00BCD4),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTraderStyleCard({
    required String type,
    required String title,
    required String description,
    required IconData icon,
    required Color color,
  }) {
    return GestureDetector(
      onTap: () {
        setState(() {
          _selectedTraderType = type;
          if (type == 'smc') {
            _selectedAvatarIndex = 0;
          } else if (type == 'retail') {
            _selectedAvatarIndex = 1;
          } else {
            _selectedAvatarIndex = 3;
          }
          _setupStep = 1;
        });
      },
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1A1A1A),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(
            color: const Color(0xFF2A2A2A),
            width: 1.5,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: color, size: 24),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    description,
                    style: GoogleFonts.nunito(
                      fontSize: 13,
                      color: Colors.grey[400],
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            const Align(
              alignment: Alignment.center,
              child: Icon(Icons.arrow_forward_ios_rounded, color: Colors.grey, size: 14),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildServerScanGraphic() {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 320,
          height: 240,
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E22),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 30,
                offset: const Offset(0, 15),
              ),
            ],
          ),
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'SERVER STATUS: ACTIVE',
                    style: GoogleFonts.poppins(
                      color: const Color(0xFF2ECC71),
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.5,
                    ),
                  ),
                  Text(
                    '24/7',
                    style: GoogleFonts.poppins(
                      color: Colors.grey[600],
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _buildInsightRow('XAU/USD (GOLD)', 'SCANNING...', const Color(0xFFF9C436)),
              _buildInsightRow('BTC/USDT', 'TARGET HIT', const Color(0xFF2ECC71)),
              _buildInsightRow('EUR/USD', 'SCANNING...', const Color(0xFFF9C436)),
              _buildInsightRow('GBP/JPY', 'WAITING...', Colors.blueAccent),
              _buildInsightRow('SOL/USDT', 'SCANNING...', const Color(0xFFF9C436)),
            ],
          ),
        ),
        Positioned(
          bottom: 30,
          child: Container(
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.95),
              borderRadius: BorderRadius.circular(30),
              border: Border.all(color: Colors.white.withValues(alpha: 0.2)),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  blurRadius: 25,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.radar_rounded, color: Colors.black, size: 24),
                const SizedBox(width: 8),
                Text(
                  'FXH SCANNER',
                  style: GoogleFonts.poppins(
                    color: Colors.black,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInsightRow(String title, String value, Color color) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            style: GoogleFonts.poppins(
              color: Colors.white70,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 0.5,
            ),
          ),
          Text(
            value,
            style: GoogleFonts.poppins(
              color: color,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSnapChartGraphic() {
    return Stack(
      alignment: Alignment.center,
      children: [
        Opacity(
          opacity: 0.15,
          child: SizedBox(
            width: 340,
            height: 240,
            child: CustomPaint(
              painter: _CandlestickChartPainter(drawGrid: false),
            ),
          ),
        ),
        Container(
          width: 170,
          height: 250,
          decoration: BoxDecoration(
            color: const Color(0xFF0E0E10),
            borderRadius: BorderRadius.circular(28),
            border: Border.all(color: const Color(0xFF2E2E34), width: 5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 25,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: Column(
            children: [
              Container(
                margin: const EdgeInsets.only(top: 5),
                width: 50,
                height: 12,
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.0),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white70, size: 10),
                    Text(
                      'Live Structure',
                      style: GoogleFonts.poppins(color: Colors.white, fontSize: 10, fontWeight: FontWeight.w600),
                    ),
                    const Icon(Icons.home_outlined, color: Colors.white70, size: 12),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1E22),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: Column(
                    children: [
                      Expanded(
                        child: CustomPaint(
                          size: Size.infinite,
                          painter: _CandlestickChartPainter(drawGrid: true),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'PAIR',
                            style: GoogleFonts.poppins(color: Colors.grey, fontSize: 6),
                          ),
                          Text(
                            'XAU/USD • BTC',
                            style: GoogleFonts.poppins(color: Colors.white, fontSize: 6, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSniperAlertGraphic() {
    return Stack(
      alignment: Alignment.center,
      children: [
        Container(
          width: 320,
          height: 240,
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E22),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.white.withValues(alpha: 0.05)),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.3),
                blurRadius: 30,
                offset: const Offset(0, 15),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: CustomPaint(
              painter: _SniperAlertPainter(),
            ),
          ),
        ),
        Positioned(
          top: 30,
          child: Container(
            width: 250,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: BoxDecoration(
              color: const Color(0xFF0E0E10).withValues(alpha: 0.9),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: const Color(0xFFF9C436).withValues(alpha: 0.3), width: 1.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 20,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF9C436).withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(Icons.bolt, color: Color(0xFFF9C436), size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'SNIPER ALERT',
                        style: GoogleFonts.poppins(
                          color: const Color(0xFFF9C436),
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.0,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'XAU/USD Gold Key Level Hit',
                        style: GoogleFonts.poppins(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class OnboardingData {
  final String title;
  final String subtitle;
  final String type;

  OnboardingData({
    required this.title,
    required this.subtitle,
    required this.type,
  });
}

class _CandlestickChartPainter extends CustomPainter {
  final bool drawGrid;
  _CandlestickChartPainter({this.drawGrid = true});

  @override
  void paint(Canvas canvas, Size size) {
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.05)
      ..strokeWidth = 1.0;

    if (drawGrid) {
      for (double i = 0; i < size.width; i += size.width / 8) {
        canvas.drawLine(Offset(i, 0), Offset(i, size.height), gridPaint);
      }
      for (double i = 0; i < size.height; i += size.height / 5) {
        canvas.drawLine(Offset(0, i), Offset(size.width, i), gridPaint);
      }
    }

    final candleData = [
      [0.3, 0.5, 0.2, 0.6, true],
      [0.5, 0.65, 0.4, 0.7, true],
      [0.65, 0.55, 0.5, 0.8, false],
      [0.55, 0.7, 0.5, 0.75, true],
      [0.7, 0.8, 0.65, 0.9, true],
      [0.8, 0.6, 0.55, 0.85, false],
      [0.6, 0.4, 0.35, 0.7, false],
      [0.4, 0.55, 0.3, 0.6, true],
    ];

    final barWidth = size.width / (candleData.length * 1.5);
    final spacing = barWidth * 0.5;

    for (int i = 0; i < candleData.length; i++) {
      final data = candleData[i];
      final openY = size.height * (1 - (data[0] as double));
      final closeY = size.height * (1 - (data[1] as double));
      final highY = size.height * (1 - (data[2] as double));
      final lowY = size.height * (1 - (data[3] as double));
      final isGreen = data[4] as bool;

      final color = isGreen ? const Color(0xFF2ECC71) : const Color(0xFFFF4C29);
      final candlePaint = Paint()
        ..color = color
        ..style = PaintingStyle.fill;
      final wickPaint = Paint()
        ..color = color
        ..strokeWidth = 1.5;

      final x = i * (barWidth + spacing) + spacing + barWidth / 2;
      canvas.drawLine(Offset(x, highY), Offset(x, lowY), wickPaint);

      final left = x - barWidth / 2;
      final right = x + barWidth / 2;
      final top = openY < closeY ? openY : closeY;
      final bottom = openY < closeY ? closeY : openY;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTRB(left, top, right, bottom),
          const Radius.circular(2),
        ),
        candlePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SniperAlertPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final linePaint = Paint()
      ..color = const Color(0xFFF9C436)
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    const dashedWidth = 4.0;
    const dashedSpace = 4.0;
    double startX = 0;
    final y = size.height * 0.45;

    while (startX < size.width) {
      canvas.drawLine(Offset(startX, y), Offset(startX + dashedWidth, y), linePaint);
      startX += dashedWidth + dashedSpace;
    }

    final pathPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.4)
      ..strokeWidth = 2.0
      ..style = PaintingStyle.stroke;

    final p = Path();
    p.moveTo(0, size.height * 0.85);
    p.quadraticBezierTo(size.width * 0.3, size.height * 0.9, size.width * 0.5, size.height * 0.65);
    p.quadraticBezierTo(size.width * 0.7, size.height * 0.45, size.width, size.height * 0.4);
    canvas.drawPath(p, pathPaint);

    final glowPaint = Paint()
      ..color = const Color(0xFFF9C436).withValues(alpha: 0.3)
      ..style = PaintingStyle.fill;
    final dotPaint = Paint()
      ..color = const Color(0xFFF9C436)
      ..style = PaintingStyle.fill;

    canvas.drawCircle(Offset(size.width * 0.7, y), 10, glowPaint);
    canvas.drawCircle(Offset(size.width * 0.7, y), 4, dotPaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
