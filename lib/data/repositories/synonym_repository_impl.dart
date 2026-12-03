import 'package:sqflite/sqflite.dart';

import '../../core/search/normalize.dart';
import '../../domain/repositories/repositories.dart';

/// تنفيذ [SynonymRepository] فوق SQLite.
///
/// الكلمات تُطبَّع قبل الحفظ والبحث، فيطابق «شاهي» مرادفَ «شاي»
/// حتى مع اختلاف الهمزات والتاء المربوطة.
/// بذرة المرادفات تُحدَّد في المرحلة 4 من أسماء أصناف الدكان الحقيقية.
class SqfliteSynonymRepository implements SynonymRepository {
  @override
  Future<void> add(
    DatabaseExecutor db, {
    required String word,
    required String synonym,
  }) async {
    final w = normalizeArabic(word);
    final s = normalizeArabic(synonym);
    if (w.isEmpty || s.isEmpty || w == s) return;
    await db.insert(
      'synonyms',
      {'word_normalized': w, 'synonym_normalized': s},
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
  }

  @override
  Future<List<String>> synonymsFor(DatabaseExecutor db, String word) async {
    final w = normalizeArabic(word);
    if (w.isEmpty) return [];
    final rows = await db.query(
      'synonyms',
      columns: ['synonym_normalized'],
      where: 'word_normalized = ?',
      whereArgs: [w],
    );
    return rows.map((r) => r['synonym_normalized'] as String).toList();
  }

  @override
  Future<List<String>> wordsHavingSynonym(
    DatabaseExecutor db,
    String synonym,
  ) async {
    final s = normalizeArabic(synonym);
    if (s.isEmpty) return [];
    final rows = await db.query(
      'synonyms',
      columns: ['word_normalized'],
      where: 'synonym_normalized = ?',
      whereArgs: [s],
    );
    return rows.map((r) => r['word_normalized'] as String).toList();
  }

  @override
  Future<List<(String, String)>> listAll(DatabaseExecutor db) async {
    final rows = await db.query(
      'synonyms',
      columns: ['word_normalized', 'synonym_normalized'],
      orderBy: 'word_normalized ASC, synonym_normalized ASC',
    );
    return [
      for (final row in rows)
        (
          row['word_normalized'] as String,
          row['synonym_normalized'] as String,
        ),
    ];
  }
}
