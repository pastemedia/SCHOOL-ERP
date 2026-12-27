import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Supported locales for Omega School ERP:
/// - en: English
/// - hi: Hindi (Devanagari)
/// - mni: Manipuri (Bengali script)
/// - mni_Mtei: Manipuri (Meitei Mayek script)
class AppLocalizations {
  final Locale locale;

  const AppLocalizations(this.locale);

  static const List<Locale> supportedLocales = [
    Locale('en'),
    Locale('hi'),
    Locale('mni'),
    Locale.fromSubtags(languageCode: 'mni', scriptCode: 'Mtei'),
  ];

  static AppLocalizations of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations) ??
        const AppLocalizations(Locale('en'));
  }

  static const LocalizationsDelegate<AppLocalizations> delegate = _AppLocalizationsDelegate();

  String get localeKey {
    if (locale.languageCode == 'mni' && locale.scriptCode == 'Mtei') return 'mni_Mtei';
    if (locale.languageCode == 'mni') return 'mni';
    if (locale.languageCode == 'hi') return 'hi';
    return 'en';
  }

  static const Map<String, Map<String, String>> _strings = {
    'en': {
      'appTitle': 'Omega School ERP',
      'dashboard': 'Dashboard',
      'admissions': 'Admissions',
      'students': 'Students',
      'attendance': 'Attendance',
      'familyFees': 'Fees',
      'fees': 'Fees & Cashier',
      'finance': 'Ledger',
      'exams': 'Exams',
      'documents': 'Documents',
      'notices': 'Notices',
      'reports': 'Reports',
      'settings': 'Settings',
      'serverManager': 'Server Manager',
      'parentPortal': 'Parent Portal',
      'connectSchool': 'Connect to Existing School',
      'pairQr': 'Pair via QR Code',
      'login': 'Sign In',
      'logout': 'Sign Out',
      'offlineDraftNotice': 'Offline mode: drafts are queued safely. Official fee receipts require server confirmation.',
      'language': 'Language',
      'pendingSync': 'Pending Sync',
      'timetable': 'Timetable',
      'hrPayroll': 'HR & Payroll',
      'campusOps': 'Campus Ops',
      'homework': 'Homework',
      'smartboards': 'Smartboards',
      'myStaffPortal': 'My Leave & Pay',
    },
    'hi': {
      'appTitle': 'ओमेगा स्कूल ईआरपी',
      'dashboard': 'डैशबोर्ड',
      'admissions': 'प्रवेश',
      'students': 'छात्र',
      'attendance': 'उपस्थिति',
      'familyFees': 'शुल्क',
      'fees': 'शुल्क एवं कैशियर',
      'finance': 'खाता बही',
      'exams': 'परीक्षाएँ',
      'documents': 'दस्तावेज़',
      'notices': 'सूचनाएँ',
      'reports': 'रिपोर्ट',
      'settings': 'सेटिंग्स',
      'serverManager': 'सर्वर प्रबंधक',
      'parentPortal': 'अभिभावक पोर्टल',
      'connectSchool': 'मौजूदा स्कूल से जुड़ें',
      'pairQr': 'QR कोड से जोड़ें',
      'login': 'लॉग इन करें',
      'logout': 'लॉग आउट',
      'offlineDraftNotice': 'ऑफ़लाइन मोड: ड्राफ़्ट स्थानीय रूप से सुरक्षित हैं। आधिकारिक शुल्क रसीद के लिए सर्वर पुष्टि आवश्यक है।',
      'language': 'भाषा',
      'pendingSync': 'सिंक लंबित',
      'timetable': 'समय-सारणी',
      'hrPayroll': 'स्टाफ एवं वेतन',
      'campusOps': 'परिसर सेवाएँ',
      'homework': 'गृहकार्य',
      'smartboards': 'स्मार्टबोर्ड',
      'myStaffPortal': 'मेरा अवकाश व वेतन',
    },
    'mni': {
      'appTitle': 'ওমেগা স্কুল ইআরপি',
      'dashboard': 'ড্যাশবোর্ড',
      'admissions': 'এডমিসন',
      'students': 'মহৈরোয়শিং',
      'attendance': 'হাজিরা',
      'familyFees': 'ফি',
      'fees': 'ফি অমসুং ক্যাসিয়র',
      'finance': 'লেজর',
      'exams': 'পরীক্ষা',
      'documents': 'দোকুমেন্ট',
      'notices': 'পাউ',
      'reports': 'রিপোর্ট',
      'settings': 'সেটিং',
      'serverManager': 'সর্ভার মেনেজর',
      'parentPortal': 'মমা-মপা পোর্টাল',
      'connectSchool': 'স্কুলদা শম্নবা',
      'pairQr': 'QR কোডনা শম্নবা',
      'login': 'চঙবা',
      'logout': 'থোকপা',
      'offlineDraftNotice': 'ওফলাইন মোড: ড্রাফ্টশিং লোকেলদা থম্লে। ওফিসিয়েল ফি রসিদকীদমক সর্ভার কন্ফার্মেসন দরকার ওই।',
      'language': 'লোন',
      'pendingSync': 'সিঙ্ক ঙাইরি',
      'timetable': 'টাইমটেবল',
      'hrPayroll': 'স্টাফ অমসুং পে-রোল',
      'campusOps': 'কেম্পস ওপস',
      'homework': 'হোমৱার্ক',
      'smartboards': 'স্মার্টবোর্ড',
      'myStaffPortal': 'ঐগী ছুটি অমসুং তোলোব',
    },
    'mni_Mtei': {
      'appTitle': 'ꯑꯣꯃꯦꯒꯥ ꯁ꯭ꯀꯨꯜ ꯏ.ꯑꯥꯔ.ꯄꯤ.',
      'dashboard': 'ꯗꯦꯁꯕꯣꯔ꯭ꯗ',
      'admissions': 'ꯑꯦꯗꯃꯤꯁꯟ',
      'students': 'ꯃꯍꯩꯔꯣꯏꯁꯤꯡ',
      'attendance': 'ꯍꯥꯖꯤꯔꯥ',
      'familyFees': 'ꯐꯤ',
      'fees': 'ꯐꯤ ꯑꯃꯁꯨꯡ ꯀꯦꯁꯤꯌꯔ',
      'finance': 'ꯂꯦꯖꯔ',
      'exams': 'ꯄꯔꯤꯛꯁꯥ',
      'documents': 'ꯗꯣꯀꯨꯃꯦꯟꯠ',
      'notices': 'ꯄꯥꯎ',
      'reports': 'ꯔꯤꯄꯣꯔ꯭ꯠ',
      'settings': 'ꯁꯦꯇꯤꯡ',
      'serverManager': 'ꯁꯔꯚꯔ ꯃꯦꯅꯦꯖꯔ',
      'parentPortal': 'ꯃꯃꯥ-ꯃꯄꯥ ꯄꯣꯔ꯭ꯇꯜ',
      'connectSchool': 'ꯁ꯭ꯀꯨꯜꯗ ꯁꯝꯅꯕ',
      'pairQr': 'QR ꯀꯣꯗꯅ ꯁꯝꯅꯕ',
      'login': 'ꯆꯪꯕ',
      'logout': 'ꯊꯣꯛꯄ',
      'offlineDraftNotice': 'ꯑꯣꯐꯂꯥꯏꯟ ꯃꯣꯗ: ꯗ꯭ꯔꯥꯐ꯭ꯠꯁꯤꯡ ꯂꯣꯀꯦꯜꯗ ꯊꯝꯂꯦ꯫ ꯑꯣꯐꯤꯁꯤꯑꯦꯜ ꯐꯤ ꯔꯁꯤꯗꯀꯤꯗꯃꯛ ꯁꯔꯚꯔ ꯀꯟꯐꯥꯔꯃꯦꯁꯟ ꯗꯔꯀꯥꯔ ꯑꯣꯏ꯫',
      'language': 'ꯂꯣꯟ',
      'pendingSync': 'ꯁꯤꯡꯛ ꯉꯥꯏꯔꯤ',
      'timetable': 'ꯇꯥꯏꯝꯇꯦꯕꯜ',
      'hrPayroll': 'ꯁ꯭ꯇꯥꯐ ꯑꯃꯁꯨꯡ ꯄꯦꯔꯣꯜ',
      'campusOps': 'ꯀꯦꯝꯄꯁ ꯑꯣꯞꯁ',
      'homework': 'ꯍꯣꯝꯋꯥꯔ꯭ꯛ',
      'smartboards': 'ꯁ꯭ꯃꯥꯔꯠꯕꯣꯔ꯭ꯗ',
      'myStaffPortal': 'ꯑꯩꯒꯤ ꯂꯤꯚ ꯑꯃꯁꯨꯡ ꯄꯦ',
    },
  };

  String t(String key) => _strings[localeKey]?[key] ?? _strings['en']?[key] ?? key;

  static String localeDisplayName(Locale locale) {
    if (locale.languageCode == 'mni' && locale.scriptCode == 'Mtei') return 'ꯃꯤꯇꯩ ꯃꯌꯦꯛ (Meitei Mayek)';
    if (locale.languageCode == 'mni') return 'মৈতৈলোন্ (Bengali)';
    if (locale.languageCode == 'hi') return 'हिन्दी (Hindi)';
    return 'English';
  }
}

class _AppLocalizationsDelegate extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) =>
      locale.languageCode == 'en' || locale.languageCode == 'hi' || locale.languageCode == 'mni';

  @override
  Future<AppLocalizations> load(Locale locale) =>
      SynchronousFuture<AppLocalizations>(AppLocalizations(locale));

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

/// Prevents Flutter from crashing with "No MaterialLocalizations found" when `mni` / `mni_Mtei` is active.
class FallbackMaterialLocalizationsDelegate extends LocalizationsDelegate<MaterialLocalizations> {
  const FallbackMaterialLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'mni';

  @override
  Future<MaterialLocalizations> load(Locale locale) =>
      SynchronousFuture<MaterialLocalizations>(const DefaultMaterialLocalizations());

  @override
  bool shouldReload(FallbackMaterialLocalizationsDelegate old) => false;
}

/// Prevents Flutter from crashing with "No CupertinoLocalizations found" when `mni` / `mni_Mtei` is active.
class FallbackCupertinoLocalizationsDelegate extends LocalizationsDelegate<CupertinoLocalizations> {
  const FallbackCupertinoLocalizationsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'mni';

  @override
  Future<CupertinoLocalizations> load(Locale locale) =>
      SynchronousFuture<CupertinoLocalizations>(const DefaultCupertinoLocalizations());

  @override
  bool shouldReload(FallbackCupertinoLocalizationsDelegate old) => false;
}
