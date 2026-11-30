import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:url_launcher/url_launcher.dart';
import 'ai_support_chat_screen.dart';
import 'troubleshooting_screen.dart';

const Color kBgBase = Color(0xFF121212);
const Color kBgSurface = Color(0xFF1A1A1A);
const Color kBrandYellow = Color(0xFFF9C436);
const Color kRedAccent = Color(0xFFFF4C29);
const Color kTextPrimary = Color(0xFFF5F5F5);
const Color kTextSecondary = Color(0xFFC4C4C4);
const Color kTextMuted = Color(0xFF9CA3AF);
const Color kBorderMuted = Color(0xFF2A2A2A);
const Color kSuccess = Color(0xFF2ECC71);

class HelpSupportScreen extends StatefulWidget {
  final bool isPro;
  final VoidCallback onReplayTutorial;

  const HelpSupportScreen({
    super.key,
    required this.isPro,
    required this.onReplayTutorial,
  });

  @override
  State<HelpSupportScreen> createState() => _HelpSupportScreenState();
}

class _HelpSupportScreenState extends State<HelpSupportScreen> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kBgBase,
      appBar: AppBar(
        backgroundColor: kBgSurface,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: Colors.white, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Help & Support Center',
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Colors.white,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: kBgSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kBorderMuted, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'How can we help you?',
                    style: GoogleFonts.poppins(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                      letterSpacing: -0.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Get instant automated answers from our Support AI, configure background alarm permissions, or contact our team directly.',
                    style: GoogleFonts.poppins(
                      fontSize: 13,
                      color: kTextSecondary,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            GestureDetector(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (context) => TroubleshootingScreen(
                      onReplayTutorial: widget.onReplayTutorial,
                    ),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: kBgSurface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: kRedAccent.withValues(alpha: 0.4), width: 1.5),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: kRedAccent.withValues(alpha: 0.15),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.build_circle_rounded, color: kRedAccent, size: 32),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Notification & Alarm Issues?',
                            style: GoogleFonts.poppins(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Fix alerts not ringing in background, battery settings, and custom WAV sounds.',
                            style: GoogleFonts.poppins(
                              fontSize: 12,
                              color: kTextSecondary,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: kTextSecondary),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 28),
            Text(
              'Support Resources',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: kBgSurface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: kBorderMuted, width: 1),
              ),
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.psychology_rounded, color: kBrandYellow),
                    title: Text('Chat with Support AI', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                    subtitle: Text('Instant market & app troubleshooting assistant', style: GoogleFonts.poppins(fontSize: 11, color: kTextMuted)),
                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: kTextMuted),
                    onTap: () {
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (context) => const AiSupportChatScreen(),
                        ),
                      );
                    },
                  ),
                  const Divider(color: kBorderMuted, height: 1),
                  ListTile(
                    leading: const Icon(Icons.play_lesson_rounded, color: kSuccess),
                    title: Text('Replay App Guide', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                    subtitle: Text('Run the interactive onboarding tutorial again', style: GoogleFonts.poppins(fontSize: 11, color: kTextMuted)),
                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: kTextMuted),
                    onTap: () {
                      Navigator.pop(context);
                      widget.onReplayTutorial();
                    },
                  ),
                  const Divider(color: kBorderMuted, height: 1),
                  ListTile(
                    leading: const Icon(Icons.chat_bubble_outline_rounded, color: kRedAccent),
                    title: Text('Chat with Support', style: GoogleFonts.poppins(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white)),
                    subtitle: Text('Get direct help via Telegram Support Chat', style: GoogleFonts.poppins(fontSize: 11, color: kTextMuted)),
                    trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 14, color: kTextMuted),
                    onTap: () async {
                      final url = Uri.parse('https://t.me/Thefxhitman');
                      try {
                        await launchUrl(url, mode: LaunchMode.externalApplication);
                      } catch (e) {
                        debugPrint("Could not launch Telegram: $e");
                      }
                    },
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
