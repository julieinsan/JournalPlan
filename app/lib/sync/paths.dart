/// Drive paths, relative to the `JournalPlan/` folder (PRODUCT-SPEC
/// "Data model and Drive layout"). The outbox stores these.
library;

/// `2026/days/2026-12-03.json` for the date key `2026-12-03`.
String dayFilePath(String dateKey) =>
    '${dateKey.substring(0, 4)}/days/$dateKey.json';
