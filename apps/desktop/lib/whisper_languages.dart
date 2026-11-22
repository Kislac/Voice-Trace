class WhisperLanguage {
  const WhisperLanguage(this.code, this.english, this.native);

  final String code;
  final String english;
  final String native;

  String get label => '$english - $native';

  bool matches(String query) {
    final normalized = query.trim().toLowerCase();
    return label.toLowerCase().contains(normalized) || code == normalized;
  }
}

const whisperLanguages = <WhisperLanguage>[
  WhisperLanguage('af', 'Afrikaans', 'Afrikaans'),
  WhisperLanguage('sq', 'Albanian', 'Shqip'),
  WhisperLanguage('am', 'Amharic', 'አማርኛ'),
  WhisperLanguage('ar', 'Arabic', 'العربية'),
  WhisperLanguage('hy', 'Armenian', 'Հայերեն'),
  WhisperLanguage('as', 'Assamese', 'অসমীয়া'),
  WhisperLanguage('az', 'Azerbaijani', 'Azərbaycanca'),
  WhisperLanguage('ba', 'Bashkir', 'Башҡортса'),
  WhisperLanguage('eu', 'Basque', 'Euskara'),
  WhisperLanguage('be', 'Belarusian', 'Беларуская'),
  WhisperLanguage('bn', 'Bengali', 'বাংলা'),
  WhisperLanguage('bs', 'Bosnian', 'Bosanski'),
  WhisperLanguage('br', 'Breton', 'Brezhoneg'),
  WhisperLanguage('bg', 'Bulgarian', 'Български'),
  WhisperLanguage('my', 'Burmese', 'မြန်မာဘာသာ'),
  WhisperLanguage('yue', 'Cantonese', '粵語'),
  WhisperLanguage('ca', 'Catalan', 'Català'),
  WhisperLanguage('zh', 'Chinese', '中文'),
  WhisperLanguage('hr', 'Croatian', 'Hrvatski'),
  WhisperLanguage('cs', 'Czech', 'Čeština'),
  WhisperLanguage('da', 'Danish', 'Dansk'),
  WhisperLanguage('nl', 'Dutch', 'Nederlands'),
  WhisperLanguage('en', 'English', 'English'),
  WhisperLanguage('et', 'Estonian', 'Eesti'),
  WhisperLanguage('fo', 'Faroese', 'Føroyskt'),
  WhisperLanguage('fi', 'Finnish', 'Suomi'),
  WhisperLanguage('fr', 'French', 'Français'),
  WhisperLanguage('gl', 'Galician', 'Galego'),
  WhisperLanguage('ka', 'Georgian', 'ქართული'),
  WhisperLanguage('de', 'German', 'Deutsch'),
  WhisperLanguage('el', 'Greek', 'Ελληνικά'),
  WhisperLanguage('gu', 'Gujarati', 'ગુજરાતી'),
  WhisperLanguage('ht', 'Haitian Creole', 'Kreyòl ayisyen'),
  WhisperLanguage('ha', 'Hausa', 'Hausa'),
  WhisperLanguage('haw', 'Hawaiian', 'ʻŌlelo Hawaiʻi'),
  WhisperLanguage('he', 'Hebrew', 'עברית'),
  WhisperLanguage('hi', 'Hindi', 'हिन्दी'),
  WhisperLanguage('hu', 'Hungarian', 'Magyar'),
  WhisperLanguage('is', 'Icelandic', 'Íslenska'),
  WhisperLanguage('id', 'Indonesian', 'Bahasa Indonesia'),
  WhisperLanguage('it', 'Italian', 'Italiano'),
  WhisperLanguage('ja', 'Japanese', '日本語'),
  WhisperLanguage('jw', 'Javanese', 'Basa Jawa'),
  WhisperLanguage('kn', 'Kannada', 'ಕನ್ನಡ'),
  WhisperLanguage('kk', 'Kazakh', 'Қазақша'),
  WhisperLanguage('km', 'Khmer', 'ខ្មែរ'),
  WhisperLanguage('ko', 'Korean', '한국어'),
  WhisperLanguage('lo', 'Lao', 'ລາວ'),
  WhisperLanguage('la', 'Latin', 'Latina'),
  WhisperLanguage('lv', 'Latvian', 'Latviešu'),
  WhisperLanguage('ln', 'Lingala', 'Lingála'),
  WhisperLanguage('lt', 'Lithuanian', 'Lietuvių'),
  WhisperLanguage('lb', 'Luxembourgish', 'Lëtzebuergesch'),
  WhisperLanguage('mk', 'Macedonian', 'Македонски'),
  WhisperLanguage('mg', 'Malagasy', 'Malagasy'),
  WhisperLanguage('ms', 'Malay', 'Bahasa Melayu'),
  WhisperLanguage('ml', 'Malayalam', 'മലയാളം'),
  WhisperLanguage('mt', 'Maltese', 'Malti'),
  WhisperLanguage('mi', 'Maori', 'Māori'),
  WhisperLanguage('mr', 'Marathi', 'मराठी'),
  WhisperLanguage('mn', 'Mongolian', 'Монгол'),
  WhisperLanguage('ne', 'Nepali', 'नेपाली'),
  WhisperLanguage('no', 'Norwegian', 'Norsk'),
  WhisperLanguage('nn', 'Nynorsk', 'Nynorsk'),
  WhisperLanguage('oc', 'Occitan', 'Occitan'),
  WhisperLanguage('ps', 'Pashto', 'پښتو'),
  WhisperLanguage('fa', 'Persian', 'فارسی'),
  WhisperLanguage('pl', 'Polish', 'Polski'),
  WhisperLanguage('pt', 'Portuguese', 'Português'),
  WhisperLanguage('pa', 'Punjabi', 'ਪੰਜਾਬੀ'),
  WhisperLanguage('ro', 'Romanian', 'Română'),
  WhisperLanguage('ru', 'Russian', 'Русский'),
  WhisperLanguage('sa', 'Sanskrit', 'संस्कृतम्'),
  WhisperLanguage('sr', 'Serbian', 'Српски'),
  WhisperLanguage('sn', 'Shona', 'ChiShona'),
  WhisperLanguage('sd', 'Sindhi', 'سنڌي'),
  WhisperLanguage('si', 'Sinhala', 'සිංහල'),
  WhisperLanguage('sk', 'Slovak', 'Slovenčina'),
  WhisperLanguage('sl', 'Slovenian', 'Slovenščina'),
  WhisperLanguage('so', 'Somali', 'Soomaali'),
  WhisperLanguage('es', 'Spanish', 'Español'),
  WhisperLanguage('su', 'Sundanese', 'Basa Sunda'),
  WhisperLanguage('sw', 'Swahili', 'Kiswahili'),
  WhisperLanguage('sv', 'Swedish', 'Svenska'),
  WhisperLanguage('tl', 'Tagalog', 'Tagalog'),
  WhisperLanguage('tg', 'Tajik', 'Тоҷикӣ'),
  WhisperLanguage('ta', 'Tamil', 'தமிழ்'),
  WhisperLanguage('tt', 'Tatar', 'Татарча'),
  WhisperLanguage('te', 'Telugu', 'తెలుగు'),
  WhisperLanguage('th', 'Thai', 'ไทย'),
  WhisperLanguage('bo', 'Tibetan', 'བོད་སྐད་'),
  WhisperLanguage('tr', 'Turkish', 'Türkçe'),
  WhisperLanguage('tk', 'Turkmen', 'Türkmençe'),
  WhisperLanguage('uk', 'Ukrainian', 'Українська'),
  WhisperLanguage('ur', 'Urdu', 'اردو'),
  WhisperLanguage('uz', 'Uzbek', 'Oʻzbekcha'),
  WhisperLanguage('vi', 'Vietnamese', 'Tiếng Việt'),
  WhisperLanguage('cy', 'Welsh', 'Cymraeg'),
  WhisperLanguage('yi', 'Yiddish', 'ייִדיש'),
  WhisperLanguage('yo', 'Yoruba', 'Yorùbá'),
];

WhisperLanguage? whisperLanguageByCode(String? code) {
  for (final language in whisperLanguages) {
    if (language.code == code) return language;
  }
  return null;
}
