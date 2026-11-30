import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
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

class MessageModel {
  final String text;
  final bool isUser;
  final DateTime timestamp;

  MessageModel({
    required this.text,
    required this.isUser,
    required this.timestamp,
  });
}

class AiSupportChatScreen extends StatefulWidget {
  const AiSupportChatScreen({super.key});

  @override
  State<AiSupportChatScreen> createState() => _AiSupportChatScreenState();
}

class _AiSupportChatScreenState extends State<AiSupportChatScreen> {
  final TextEditingController _messageController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  final List<MessageModel> _messages = [];
  bool _isThinking = false;

  static const String _systemInstructions = """
You are the official FXH Forex & Crypto Alerts Helpline & Market Assistant AI Agent.
Your goal is to assist traders using the FXH Forex & Crypto Alerts mobile app with:
1. Notification & custom alarm troubleshooting on Android (Xiaomi/Redmi, Samsung, Oppo, Vivo) and iOS.
2. Market structure, SMC tags ([OB], [FVG], [BOS], [CHoCH], [Liquidity Sweep]), HTF bias notes, and pip/risk calculation for Forex Majors, Gold (XAU/USD), Silver, and Crypto (BTC/USDT, ETH/USDT, SOL/USDT).
3. Explaining app features: Auto-Reset alerts, My 6 Quick Switch favorites, and Pro referral milestones (invite 3 friends who upgrade to unlock lifetime Pro).
Always remain concise, helpful, and remind users that trading carries risk.
""";

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(() {
      if (mounted) setState(() {});
    });
    _messages.add(MessageModel(
      text: "Hello! I am your FXH Forex & Crypto AI Assistant. How can I help you with your Gold, Forex, or Crypto alerts and phone settings today?",
      isUser: false,
      timestamp: DateTime.now(),
    ));
  }

  Future<void> _chatWithLiveAgent() async {
    final url = Uri.parse('https://t.me/Thefxhitman');
    try {
      await launchUrl(url, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint("Could not launch live agent url: $e");
    }
  }

  Future<void> _sendMessage() async {
    final text = _messageController.text.trim();
    if (text.isEmpty) return;

    _messageController.clear();
    setState(() {
      _messages.add(MessageModel(text: text, isUser: true, timestamp: DateTime.now()));
      _isThinking = true;
    });

    _scrollToBottom();

    String responseText;
    try {
      responseText = await _queryGroq(text);
    } catch (e) {
      responseText = "⚠️ Connection error. Please verify your internet connection or use the 'LIVE AGENT' button above.";
    }

    if (mounted) {
      setState(() {
        _messages.add(MessageModel(text: responseText, isUser: false, timestamp: DateTime.now()));
        _isThinking = false;
      });
      _scrollToBottom();
    }
  }

  Future<String> _queryGroq(String userQuery) async {
    String apiKey = const String.fromEnvironment('GROQ_API_KEY');
    if (apiKey.isEmpty) {
      try {
        apiKey = dotenv.env['GROQ_API_KEY'] ?? '';
      } catch (_) {
        apiKey = '';
      }
    }

    if (apiKey.isEmpty) {
      return "⚠️ Groq API key is not configured. Please use the LIVE AGENT button above to chat on Telegram!";
    }

    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.parse('https://api.groq.com/openai/v1/chat/completions');
      final request = await client.postUrl(uri);

      request.headers.contentType = ContentType.json;
      request.headers.add('Authorization', 'Bearer $apiKey');

      final history = _messages.skip(1).take(8).map((msg) {
        return {
          'role': msg.isUser ? 'user' : 'assistant',
          'content': msg.text,
        };
      }).toList();

      final body = {
        'model': 'llama-3.3-70b-versatile',
        'messages': [
          {'role': 'system', 'content': _systemInstructions},
          ...history,
          {'role': 'user', 'content': userQuery},
        ],
        'temperature': 0.3,
        'max_tokens': 500,
      };

      request.write(jsonEncode(body));
      final response = await request.close().timeout(const Duration(seconds: 15));

      if (response.statusCode == 200) {
        final responseBody = await response.transform(utf8.decoder).join();
        final json = jsonDecode(responseBody);
        return json['choices'][0]['message']['content'] ?? "No response received.";
      } else {
        return "⚠️ Server busy (HTTP ${response.statusCode}). Please tap 'LIVE AGENT' at the top!";
      }
    } catch (e) {
      return "⚠️ Connection error. Please check your internet connection.";
    } finally {
      client.close();
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  void dispose() {
    _messageController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    super.dispose();
  }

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
          'FXH Support & Market AI',
          style: GoogleFonts.poppins(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
            child: InkWell(
              onTap: _chatWithLiveAgent,
              borderRadius: BorderRadius.circular(20),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: kSuccess.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: kSuccess.withValues(alpha: 0.3), width: 1),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.support_agent_rounded, size: 14, color: kSuccess),
                    const SizedBox(width: 6),
                    Text(
                      'LIVE AGENT',
                      style: GoogleFonts.poppins(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: kSuccess,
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
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView.builder(
                controller: _scrollController,
                physics: const BouncingScrollPhysics(),
                padding: const EdgeInsets.all(16),
                itemCount: _messages.length,
                itemBuilder: (context, index) {
                  final message = _messages[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Align(
                      alignment: message.isUser ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
                        decoration: BoxDecoration(
                          color: message.isUser ? kBrandYellow : kBgSurface,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: message.isUser ? kBrandYellow : kBorderMuted),
                        ),
                        child: Text(
                          message.text,
                          style: GoogleFonts.poppins(
                            fontSize: 13,
                            color: message.isUser ? Colors.black : kTextPrimary,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
            if (_isThinking)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
                child: Text(
                  "FXH AI is thinking...",
                  style: GoogleFonts.poppins(fontSize: 12, color: kTextSecondary),
                ),
              ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                decoration: BoxDecoration(
                  color: kBgSurface,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: kBorderMuted, width: 1.5),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _messageController,
                        focusNode: _focusNode,
                        style: GoogleFonts.poppins(color: Colors.white, fontSize: 13),
                        onSubmitted: (_) => _isThinking ? null : _sendMessage(),
                        decoration: InputDecoration(
                          hintText: 'Ask about Gold/Forex setups or notifications...',
                          hintStyle: GoogleFonts.poppins(color: kTextMuted, fontSize: 13),
                          border: InputBorder.none,
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _isThinking ? null : _sendMessage,
                      icon: const Icon(Icons.arrow_forward_rounded, color: kBrandYellow),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
