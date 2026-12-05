/// Drive paths, relative to the `JournalPlan/` folder (PRODUCT-SPEC
/// "Data model and Drive layout"). The outbox stores these.
library;

/// `2026/days/2026-12-03.json` for the date key `2026-12-03`.
String dayFilePath(String dateKey) =>
    '${dateKey.substring(0, 4)}/days/$dateKey.json';

/// The habit library (and, later, reminder times and theme).
const String settingsFilePath = 'settings.json';

/// `2026/journal/2026-12-03.md` for the date key `2026-12-03`.
String journalFilePath(String dateKey) =>
    '${dateKey.substring(0, 4)}/journal/$dateKey.md';
