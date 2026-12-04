/// Default "Ask Razi" starter questions. Every entry MUST have a prepared
/// answer in `assets/data/razi_seeds.json` keyed `"<lang>|<exact question>"`,
/// and every citation inside that answer must point at a real tag or verse —
/// a starter tap shows a cached reply with no network and no model call.
const List<String> raziStarterQuestionsId = [
  'Apa makna ayat tentang sabar?',
  'Jelaskan asbabun nuzul Surah Al-Fatihah',
  'Apa pesan utama Surah Al-Kahfi?',
  'Bagaimana Al-Qur\'an menjelaskan rezeki?',
  'Apa keutamaan membaca Ayat Kursi?',
  'Bagaimana cara menjaga salat dengan khusyuk?',
  'Apa ajaran Al-Qur\'an tentang berbuat baik kepada orang tua?',
  'Bagaimana Islam mengajarkan kita menghadapi kesulitan?',
  'Apa makna tawakal dalam Al-Qur\'an?',
  'Apa pesan Surah Al-Ikhlas tentang tauhid?',
];

const List<String> raziStarterQuestionsEn = [
  'What do the verses on patience mean?',
  'Explain the context of Surah Al-Fatihah',
  'What is the main message of Surah Al-Kahf?',
  'How does the Qur\'an describe provision (rizq)?',
  'What is the virtue of reciting Ayat al-Kursi?',
  'How can I pray with greater focus?',
  'What does the Qur\'an teach about kindness to parents?',
  'How does Islam teach us to face hardship?',
  'What does reliance on Allah mean in the Qur\'an?',
  'What does Surah Al-Ikhlas teach about the oneness of God?',
];

/// How many starter cards are visible at once.
const int kRaziStarterWindow = 3;
