import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

const Color kBgBase = Color(0xFF121212);
const Color kBgSurface = Color(0xFF1A1A1A);
const Color kBrandYellow = Color(0xFFF9C436);
const Color kRedAccent = Color(0xFFFF4C29);
const Color kTextPrimary = Color(0xFFF5F5F5);
const Color kTextSecondary = Color(0xFFC4C4C4);
const Color kTextMuted = Color(0xFF9CA3AF);
const Color kBorderMuted = Color(0xFF2A2A2A);
const Color kSuccess = Color(0xFF2ECC71);

class TroubleshootingScreen extends StatefulWidget {
  final VoidCallback onReplayTutorial;

  const TroubleshootingScreen({
    super.key,
    required this.onReplayTutorial,
  });

  @override
  State<TroubleshootingScreen> createState() => _TroubleshootingScreenState();
}

class _TroubleshootingScreenState extends State<TroubleshootingScreen> {
  String _selectedBrand = 'Xiaomi';
  bool _notificationPermissionGranted = false;
  bool _batteryOptimizationIgnored = false;

  @override
  void initState() {
    super.initState();
    _checkPermissions();
  }

  Future<void> _checkPermissions() async {
    final notificationStatus = await Permission.notification.status;
    final batteryStatus = await Permission.ignoreBatteryOptimizations.status;
    if (mounted) {
      setState(() {
        _notificationPermissionGranted = notificationStatus.isGranted;
        _batteryOptimizationIgnored = batteryStatus.isGranted;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final baseBgColor = theme.scaffoldBackgroundColor;
    final surfaceBgColor = theme.colorScheme.surface;
    final textPrimaryColor = theme.colorScheme.onSurface;
    final textSecondaryColor = isDark ? const Color(0xFFC4C4C4) : const Color(0xFF475569);
    final borderMutedColor = isDark ? const Color(0xFF2A2A2A) : const Color(0xFFE2E8F0);

    final oemSteps = {
      'Xiaomi': '• Settings → Apps → Manage Apps → FXH Forex & Crypto\n'
          '• Enable "Autostart"\n'
          '• Tap "Battery Saver" → Select "No Restrictions"\n'
          '• Tap "Other Permissions" → Enable "Display pop-up windows while running in the background"',
      'Samsung': '• Settings → Apps → FXH Forex & Crypto → Battery → Select "Unrestricted"\n'
          '• Settings → Device Care → Battery → Add FXH to "Never sleeping apps"',
      'Oppo/Realme': '• Settings → Battery → Battery Optimization → Choose "Don\'t Optimize"\n'
          '• Enable "Allow Background Activity" & "Autostart"',
      'Vivo': '• Settings → Battery → Background Power Consumption → Allow\n'
          '• i-Manager → App Manager → Enable "Allow Self-Starting"',
      'Other': '• Settings → Apps → FXH Forex & Crypto → Battery → "Unrestricted"',
    };

    return Scaffold(
      backgroundColor: baseBgColor,
      appBar: AppBar(
        backgroundColor: surfaceBgColor,
        elevation: 0,
        leading: IconButton(
          icon: Icon(Icons.arrow_back_ios_new_rounded, color: textPrimaryColor, size: 18),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Notification Troubleshooting',
          style: GoogleFonts.poppins(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: textPrimaryColor,
          ),
        ),
        centerTitle: true,
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'System Diagnostics',
              style: GoogleFonts.poppins(
                fontSize: 18,
                fontWeight: FontWeight.bold,
                color: kBrandYellow,
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: surfaceBgColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderMutedColor, width: 1),
              ),
              child: Column(
                children: [
                  _buildDiagnosticRow('Notification Permissions', _notificationPermissionGranted),
                  const Divider(color: kBorderMuted, height: 24),
                  _buildDiagnosticRow('Ignore Battery Optimizations', _batteryOptimizationIgnored),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton(
                    onPressed: () async {
                      await openAppSettings();
                      _checkPermissions();
                    },
                    child: const Text('Open Settings'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: () async {
                      await Permission.ignoreBatteryOptimizations.request();
                      _checkPermissions();
                    },
                    child: const Text('Allow BG Work'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 28),
            Text(
              'OEM Optimization Guide',
              style: GoogleFonts.poppins(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: textPrimaryColor,
              ),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: oemSteps.keys.map((brand) {
                  final isSelected = _selectedBrand == brand;
                  return GestureDetector(
                    onTap: () => setState(() => _selectedBrand = brand),
                    child: Container(
                      margin: const EdgeInsets.only(right: 8),
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      decoration: BoxDecoration(
                        color: isSelected ? kBrandYellow : surfaceBgColor,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: isSelected ? kBrandYellow : borderMutedColor),
                      ),
                      child: Text(
                        brand,
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: isSelected ? Colors.black : textSecondaryColor,
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: surfaceBgColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderMutedColor),
              ),
              child: Text(
                oemSteps[_selectedBrand]!,
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  color: textSecondaryColor,
                  height: 1.5,
                ),
              ),
            ),
            const SizedBox(height: 20),
            ListTile(
              tileColor: surfaceBgColor,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: borderMutedColor),
              ),
              leading: const Icon(Icons.open_in_new_rounded, color: kBrandYellow),
              title: Text('DontKillMyApp Guide', style: GoogleFonts.poppins(fontWeight: FontWeight.bold, color: textPrimaryColor)),
              onTap: () async {
                final url = Uri.parse('https://dontkillmyapp.com');
                if (await canLaunchUrl(url)) {
                  await launchUrl(url, mode: LaunchMode.externalApplication);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDiagnosticRow(String title, bool isOk) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: BoxDecoration(
            color: (isOk ? kSuccess : kRedAccent).withValues(alpha: 0.14),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            isOk ? 'ENABLED' : 'REQUIRED',
            style: GoogleFonts.poppins(
              fontSize: 10,
              fontWeight: FontWeight.bold,
              color: isOk ? kSuccess : kRedAccent,
            ),
          ),
        ),
      ],
    );
  }
}
