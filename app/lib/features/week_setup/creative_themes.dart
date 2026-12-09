/// The weekday creative themes (PRODUCT-SPEC "Creative practice"). A fixed
/// list until Phase 3 brings the prompt deck and lets themes be swapped.
library;

class CreativeTheme {
  const CreativeTheme(this.name, this.tool, this.example);

  final String name;

  /// What it's made with.
  final String tool;
  final String example;
}

/// Monday to Sunday.
const List<CreativeTheme> weekdayThemes = [
  CreativeTheme(
    'Micro-fiction',
    'Writing + timer',
    'A story in 100 words that starts with a door left open',
  ),
  CreativeTheme(
    'Sketch',
    'Sketch canvas',
    'Draw the view from where you’re sitting, in 10 minutes',
  ),
  CreativeTheme(
    'Six-word memoir',
    'Writing',
    'Describe this week in exactly six words',
  ),
  CreativeTheme(
    'Photo',
    'Camera or photo picker',
    'Find something red and photograph it from an odd angle',
  ),
  CreativeTheme('Constraint poem', 'Writing', 'A poem without the letter E'),
  CreativeTheme(
    'Doodle or creative code',
    'Sketch canvas or code pad',
    'Draw a pattern with 20 lines of code',
  ),
  CreativeTheme(
    'Letter to future self',
    'Writing',
    'What do you want to remember about this month?',
  ),
];

/// The theme of [weekday] (`DateTime.monday` … `DateTime.sunday`).
CreativeTheme themeFor(int weekday) => weekdayThemes[weekday - 1];
