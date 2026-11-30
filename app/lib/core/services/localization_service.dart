import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LocalizationService {
  static String _currentLang = 'en';
  static final ValueNotifier<String> languageNotifier = ValueNotifier<String>('en');

  static String get currentLanguage => _currentLang;

  static const Map<String, String> _languages = {
    'en': 'English',
    'sw': 'Kiswahili',
    'fr': 'Français',
  };

  static Map<String, String> get languages => _languages;

  static final Map<String, Map<String, String>> _localizedValues = {
    'en': {
      'settings': 'Settings',
      'preferences': 'Preferences',
      'push_notifications': 'Push Notifications',
      'push_subtitle': 'Real-time price triggers',
      'vibration': 'Vibration',
      'vibration_subtitle': 'Haptic feedback on alerts',
      'sound_effects': 'Sound Effects',
      'sound_subtitle': 'Custom alert tones',
      'quiet_hours': 'Quiet Hours',
      'quiet_subtitle': 'Silence alerts during bedtime',
      'language': 'Language',
      'referrals_rewards': 'Referrals & Rewards',
      'system': 'System',
      'connection_status': 'Connection Status',
      'app_version': 'App Version',
      'legal_regulatory': 'Legal & Regulatory',
      'terms_service': 'Terms of Service',
      'privacy_policy': 'Privacy Policy',
      'help_support': 'Help & Support',
      'help_support_center': 'Help & Support Center',
      'notification_troubleshooting': 'Notification Troubleshooting',
      'danger_zone': 'Danger Zone',
      'logout_session': 'Logout Session',
      'delete_account': 'Delete Account',
      'backup_restore': 'Backup & Restore',
      'export_alerts': 'Export Alerts (Backup)',
      'import_alerts': 'Import Alerts (Restore)',
      'live_feed': 'Live Feed',
      'create_alert': 'Create Alert',
      'alerts_history': 'Alerts',
      'price_target': 'Price Target',
      'activate_alert': 'Activate Alert',
      'invite_friends_pro': 'Invite Friends & Get Pro Free',
      'pro_desc': 'Unlock FXH Pro for lifetime by inviting 3 friends who upgrade.',
      'current_lang': 'English',
      'tutorial_title': 'Language Selection',
      'tutorial_desc': 'You can change the application language here to English, Kiswahili, or French anytime.',
      'next_step': 'NEXT STEP',
      'get_started': 'GET STARTED',
      'feed_title': 'Live Forex & Crypto Feed',
      'feed_desc': 'This is your live market feed | it updates every tick with server-side precision across Forex, Gold & Crypto.\n\n💡 Pro Tip: Long press any asset card for quick actions (Set Alert & Favorite)!',
      'create_title': 'Set Alerts',
      'create_desc': 'Tap + to set a target alert on any Forex pair, Gold, or Crypto asset. We\'ll wake your phone the moment price touches it.\n\n⚠️ Disclaimer: All alerts are for informational purposes only.',
      'history_title': 'Alert History Logs',
      'history_desc': 'Your alert history lives here. Review every trigger in your post-session analysis.\n\n⚡ Tap-to-Route: Tapping any triggered notification routes you straight to this tab.',
    },
    'sw': {
      'settings': 'Mipangilio',
      'preferences': 'Mapendeleo',
      'push_notifications': 'Arifa za Kushinikiza',
      'push_subtitle': 'Vichocheo vya bei vya wakati halisi',
      'vibration': 'Mtetemo',
      'vibration_subtitle': 'Mtetemo kwenye arifa',
      'sound_effects': 'Sauti',
      'sound_subtitle': 'Sauti maalum za arifa',
      'quiet_hours': 'Saa za Kimya',
      'quiet_subtitle': 'Nyamazisha arifa wakati wa kulala',
      'language': 'Lugha',
      'referrals_rewards': 'Rufaa na Zawadi',
      'system': 'Mfumo',
      'connection_status': 'Hali ya Muunganisho',
      'app_version': 'Toleo la App',
      'legal_regulatory': 'Kisheria na Udhibiti',
      'terms_service': 'Masharti ya Huduma',
      'privacy_policy': 'Sera ya Faragha',
      'help_support': 'Msaada na Usaidizi',
      'help_support_center': 'Kituo cha Msaada na Usaidizi',
      'notification_troubleshooting': 'Kutatua Matatizo ya Arifa',
      'danger_zone': 'Eneo la Hatari',
      'logout_session': 'Ondoka kwenye Kipindi',
      'delete_account': 'Futa Akaunti',
      'backup_restore': 'Hifadhi na Rejesha',
      'export_alerts': 'Hifadhi Arifa (Backup)',
      'import_alerts': 'Rejesha Arifa (Restore)',
      'live_feed': 'Mlisho Halisi',
      'create_alert': 'Weka Arifa',
      'alerts_history': 'Arifa',
      'price_target': 'Lengo la Bei',
      'activate_alert': 'Anzisha Arifa',
      'invite_friends_pro': 'Alika Marafiki & Pata Pro Bure',
      'pro_desc': 'Fungua FXH Pro ya maisha kwa kualika marafiki 3 wanaoboresha.',
      'current_lang': 'Kiswahili',
      'tutorial_title': 'Uteuzi wa Lugha',
      'tutorial_desc': 'Unaweza kubadilisha lugha ya programu hapa kwenda Kiingereza, Kiswahili, au Kifaransa wakati wowote.',
      'next_step': 'HATUA INAYOFUATA',
      'get_started': 'ANZA SASA',
      'feed_title': 'Mlisho wa Bei wa Wakati Halisi',
      'feed_desc': 'Huu ni mlisho wako wa Forex, Gold na Crypto wa wakati halisi.',
      'create_title': 'Weka Arifa',
      'create_desc': 'Gonga + ili kuweka arifa ya lengo.',
      'history_title': 'Kumbukumbu za Arifa',
      'history_desc': 'Historia ya arifa zako iko hapa.',
    },
    'fr': {
      'settings': 'Paramètres',
      'preferences': 'Préférences',
      'push_notifications': 'Notifications Push',
      'push_subtitle': 'Déclencheurs de prix en temps réel',
      'vibration': 'Vibration',
      'vibration_subtitle': 'Retour haptique sur les alertes',
      'sound_effects': 'Effets Sonores',
      'sound_subtitle': 'Tonalités d\'alerte personnalisées',
      'quiet_hours': 'Heures de Silence',
      'quiet_subtitle': 'Silencer les alertes pendant le sommeil',
      'language': 'Langue',
      'referrals_rewards': 'Parrainages & Récompenses',
      'system': 'Système',
      'connection_status': 'Statut de Connexion',
      'app_version': 'Version de l\'App',
      'legal_regulatory': 'Juridique et Réglementaire',
      'terms_service': 'Conditions d\'utilisation',
      'privacy_policy': 'Politique de Confidentialité',
      'help_support': 'Aide & Support',
      'help_support_center': 'Centre d\'Aide et Support',
      'notification_troubleshooting': 'Dépannage des Notifications',
      'danger_zone': 'Zone de Danger',
      'logout_session': 'Déconnexion de Session',
      'delete_account': 'Supprimer le Compte',
      'backup_restore': 'Sauvegarde & Restauration',
      'export_alerts': 'Exporter les Alertes (Sauvegarde)',
      'import_alerts': 'Importer les Alertes (Restauration)',
      'live_feed': 'Flux en Direct',
      'create_alert': 'Créer une Alerte',
      'alerts_history': 'Alertes',
      'price_target': 'Objectif de Prix',
      'activate_alert': 'Activer l\'Alerte',
      'invite_friends_pro': 'Inviter des Amis & Obtenir Pro Gratuit',
      'pro_desc': 'Débloquez FXH Pro à vie en invitant 3 amis qui s\'abonnent.',
      'current_lang': 'Français',
      'tutorial_title': 'Sélection de la Langue',
      'tutorial_desc': 'Vous pouvez changer la langue de l\'application ici à tout moment.',
      'next_step': 'ÉTAPE SUIVANTE',
      'get_started': 'COMMENCER',
      'feed_title': 'Flux Forex & Crypto en Direct',
      'feed_desc': 'Ceci est votre flux de prix en direct pour Forex, Or et Crypto.',
      'create_title': 'Définir des Alertes',
      'create_desc': 'Appuyez sur + pour définir une alerte cible.',
      'history_title': 'Historique des Alertes',
      'history_desc': 'Votre historique d\'alertes vit ici.',
    }
  };

  static Future<void> initialize() async {
    final prefs = await SharedPreferences.getInstance();
    _currentLang = prefs.getString('app_language') ?? 'en';
    languageNotifier.value = _currentLang;
  }

  static Future<void> setLanguage(String langCode) async {
    if (_localizedValues.containsKey(langCode)) {
      _currentLang = langCode;
      languageNotifier.value = langCode;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('app_language', langCode);
    }
  }

  static String translate(String key) {
    return _localizedValues[_currentLang]?[key] ?? _localizedValues['en']?[key] ?? key;
  }
}

extension TranslateExtension on String {
  String tr() {
    return LocalizationService.translate(this);
  }
}
