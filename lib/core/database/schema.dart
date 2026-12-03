/// مخطط SQLite الكامل — تحليل المرحلة الأولى §3.
///
/// المبادئ:
/// 1. المال أعداد صحيحة بالقروش — لا REAL ولا double أبدًا.
/// 2. الكميات أعداد صحيحة بالملي-وحدة (×1000).
/// 3. سجل حركات واحد (`ledger_entries`) هو مصدر الحقيقة الوحيد للأرصدة —
///    كل رصيد يُحسب منه، ولا عمود رصيد مخزَّن.
/// 4. لا DELETE على السجلات المالية — الإلغاء والمرتجع والجرد سجلات
///    عكسية جديدة.
/// 5. منع التكرار عبر `idempotency_key` الفريد.
/// 6. التواريخ نص ISO 8601 (وقت محلي) — تُقارن معجميًا وتُصفّى بالنطاق.
/// 7. قيود إشارة سطور السجل في `onCreate` فقط (المرحلة 9) — التطبيق
///    لم يُشحن بعد فلا قواعد بيانات مستخدمين موجودة، فبقي الإصدار 1
///    بلا هجرة. `retail_price_piasters >= 0` هنا؛ الـ `> 0` يُفرض
///    في حالات الاستخدام لا في المخطط.
class Schema {
  Schema._();

  /// كل جمل CREATE TABLE / INDEX بترتيب الإنشاء.
  static const List<String> createStatements = [
    '''
    CREATE TABLE items (
      id                      TEXT PRIMARY KEY,
      name                    TEXT NOT NULL,
      name_normalized         TEXT NOT NULL,
      unit                    TEXT NOT NULL DEFAULT 'حبة',
      retail_price_piasters   INTEGER NOT NULL
                              CHECK (retail_price_piasters >= 0),
      wholesale_price_piasters INTEGER
                              CHECK (wholesale_price_piasters IS NULL
                                     OR wholesale_price_piasters >= 0),
      cost_price_piasters     INTEGER
                              CHECK (cost_price_piasters IS NULL
                                     OR cost_price_piasters >= 0),
      alert_threshold_milli   INTEGER NOT NULL DEFAULT 5000
                              CHECK (alert_threshold_milli >= 0),
      min_wholesale_qty_milli INTEGER
                              CHECK (min_wholesale_qty_milli IS NULL
                                     OR min_wholesale_qty_milli > 0),
      is_active               INTEGER NOT NULL DEFAULT 1
                              CHECK (is_active IN (0, 1)),
      created_at              TEXT NOT NULL,
      updated_at              TEXT NOT NULL
    )
    ''',
    '''
    CREATE INDEX idx_items_name_normalized
      ON items(name_normalized)
    ''',
    '''
    CREATE INDEX idx_items_active ON items(is_active)
    ''',
    '''
    CREATE TABLE ledger_entries (
      id                    TEXT PRIMARY KEY,
      idempotency_key       TEXT NOT NULL UNIQUE,
      sale_group_id         TEXT,
      item_id               TEXT REFERENCES items(id),
      kind                  TEXT NOT NULL CHECK (kind IN (
                                'sale', 'purchase', 'expense',
                                'return', 'cancel', 'stocktake')),
      sale_type             TEXT CHECK (sale_type IS NULL OR sale_type IN (
                                'retail', 'wholesale')),
      quantity_milli        INTEGER,
      unit_price_piasters   INTEGER
                            CHECK (unit_price_piasters IS NULL
                                   OR unit_price_piasters >= 0),
      cost_price_piasters   INTEGER,
      line_total_piasters   INTEGER NOT NULL,
      payment_method        TEXT CHECK (payment_method IS NULL OR
                                payment_method IN ('cash', 'transfer')),
      note                  TEXT,
      created_at            TEXT NOT NULL,
      -- إشارة الكمية حسب نوع السطر: بيع سالب، مرتجع/إلغاء/شراء
      -- موجب، جرد أي إشارة (قد يكون صفرًا)، مصروف بلا كمية.
      CHECK (
        (kind = 'sale' AND quantity_milli < 0) OR
        (kind IN ('return', 'cancel', 'purchase')
          AND quantity_milli > 0) OR
        (kind = 'stocktake' AND quantity_milli IS NOT NULL) OR
        (kind = 'expense' AND quantity_milli IS NULL)
      ),
      -- الجرد إجماليه 0 دائمًا.
      CHECK (kind <> 'stocktake' OR line_total_piasters = 0),
      -- الصنف إلزامي لكل سطر إلا المصروف (بلا صنف).
      CHECK (
        (kind = 'expense' AND item_id IS NULL) OR
        (kind <> 'expense' AND item_id IS NOT NULL)
      )
    )
    ''',
    '''
    CREATE INDEX idx_ledger_item
      ON ledger_entries(item_id, created_at DESC)
    ''',
    '''
    CREATE INDEX idx_ledger_group ON ledger_entries(sale_group_id)
    ''',
    '''
    CREATE INDEX idx_ledger_kind_created
      ON ledger_entries(kind, created_at DESC)
    ''',
    '''
    CREATE INDEX idx_ledger_created ON ledger_entries(created_at DESC)
    ''',
    // `idx_ledger_idempotency` حُذف في المرحلة 9: `UNIQUE` على
    // `idempotency_key` ينشئ فهرسه تلقائيًا، فكان الفهرس مكررًا.
    '''
    CREATE TABLE settings (
      key   TEXT PRIMARY KEY,
      value TEXT NOT NULL
    )
    ''',
    '''
    CREATE TABLE synonyms (
      id                  INTEGER PRIMARY KEY AUTOINCREMENT,
      word_normalized     TEXT NOT NULL,
      synonym_normalized  TEXT NOT NULL,
      UNIQUE (word_normalized, synonym_normalized)
    )
    ''',
    '''
    CREATE INDEX idx_synonyms_word ON synonyms(word_normalized)
    ''',
    '''
    CREATE INDEX idx_synonyms_synonym
      ON synonyms(synonym_normalized)
    ''',
  ];

  /// أسماء الجداول الأربعة (للاختبارات والتحقق).
  static const List<String> tableNames = [
    'items',
    'ledger_entries',
    'settings',
    'synonyms',
  ];

  /// الهجرات المرقّمة: الإصدار → جمل SQL.
  ///
  /// قاعدة البيانات الإصدار 1 = المخطط الكامل أعلاه في `onCreate`.
  /// أي تغيير لاحق يكون هجرة هنا في `onUpgrade` — لا حذف ولا إعادة
  /// إنشاء لقاعدة مثبتة.
  static const Map<int, List<String>> migrations = {};
}
