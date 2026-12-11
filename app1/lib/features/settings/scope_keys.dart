/// Consent scope keys. `assessmentDetails` is the opt-in (privacy by default) that
/// lets a counsellor see individual answers, added in the backend update. Without
/// it, counsellors see only scores, bands and flags.
const counsellorScopes = [
  'screening',
  'assessmentDetails',
  'mood',
  'activity',
  'games',
  'chatSummaries',
];

/// Adults (18+) only. Minors are covered by guardian consent.
const parentScopes = ['parentProgress', 'parentCrisisAlerts'];
