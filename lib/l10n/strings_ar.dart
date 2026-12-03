/// كل النصوص العربية الظاهرة للمستخدم في ملف واحد.
///
/// - الواجهة عربية RTL بالكامل.
/// - الأرقام غربية (0-9).
/// - العملة: الجنيه السوداني فقط (SDG).
/// - لا نص عربي مختبئ في الويدجتات — كل نص يمر من هنا.
class StringsAr {
  StringsAr._();

  // عام
  static const String appName = 'دكاني';
  static const String currencySymbol = 'ج.س';
  static const String currencyName = 'جنيه سوداني';
  static const String currencyCode = 'SDG';

  // الشاشات (مدمجة بقرار المستخدم 2026-12-03 18:00 CAT)
  static const String dashboard = 'لوحة التحكم';
  static const String sale = 'البيع';
  static const String itemsAndStock = 'الأصناف والمخزون';
  static const String expenses = 'المصروفات';
  static const String stocktake = 'الجرد';
  static const String reports = 'التقارير';
  static const String backup = 'النسخ الاحتياطي';
  static const String settings = 'الإعدادات';

  // الداش بورد — حالة الفراغ (المرحلة 2)
  static const String dashboardEmptyTitle = 'دكانك كله هنا';
  static const String dashboardEmptyBody =
      'سجّل أصنافك، وبيع في ضغطتين، وتابع مخزونك ومصروفاتك — '
      'كل شيء على تلفونك وبدون إنترنت.';
  static const String dashboardEmptyHint =
      'ابدأ بإضافة أول صنف من شاشة الأصناف.';
  static const String todaySales = 'مبيعات اليوم';
  static const String todayExpenses = 'مصروفات اليوم';
  static const String todayNetProfit = 'صافي ربح اليوم';
  static const String noDataYet = '—';

  // بوابة التشغيل
  static const String startupLoading = 'جارٍ فتح دكاني…';
  static const String startupFailed = 'تعذّر فتح التطبيق';
  static const String startupErrorHint =
      'انسخ الخطأ أدناه وأرسله لنا إن تكرر.';
  static const String retry = 'إعادة المحاولة';

  // الإعدادات (المرحلة 3: الاسم يُحفظ نهائيًا في قاعدة البيانات)
  static const String shopName = 'اسم الدكان';
  static const String shopNameHint = 'مثال: دكان الحاج أحمد';
  static const String currency = 'العملة';
  static const String settingsNote =
      'الاسم يُحفظ في قاعدة البيانات على تلفونك، ويظهر في شريط الداش بورد.';

  // الأصناف والمخزون (المرحلة 4)
  static const String searchItemsHint = 'ابحث عن صنف…';
  static const String addItem = 'إضافة صنف';
  static const String addItemTitle = 'إضافة صنف';
  static const String editItemTitle = 'تعديل الصنف';
  static const String itemsStockEmptyTitle = 'لسه ما أضفت أي صنف';
  static const String itemsStockEmptyBody =
      'اضغط «إضافة صنف» وسجّل أول صنف باسم وسعر قطاعي وكمية — '
      'والباقي اختياري.';
  static String noResultsFor(String query) =>
      'لا توجد نتائج مطابقة لـ «$query»';
  static const String stockLabel = 'المخزون';
  static const String retailPriceLabel = 'قطاعي';
  static const String wholesalePriceLabel = 'جملة';
  static const String wholesaleSameAsRetail = 'نفس القطاعي';
  static const String lowStock = 'ناقص';
  static const String receiveGoods = 'استلام بضاعة';
  static const String editItem = 'تعديل';
  static const String loadingItems = 'جارٍ تحميل الأصناف…';
  static const String loadItemsFailed = 'تعذّر تحميل الأصناف';
  static const String itemName = 'اسم الصنف';
  static const String itemNameHint = 'مثال: سكر';
  static const String retailPrice = 'سعر القطاعي (جنيه)';
  static const String quantityLabel = 'الكمية';
  static const String quantityHint = 'مثال: 100';
  static const String purchasePrice = 'سعر الشراء (جنيه) — اختياري';
  static const String wholesalePrice = 'سعر الجملة (جنيه) — اختياري';
  static const String unitLabel = 'الوحدة';
  static const String unitHint = 'مثال: شوال، كرتونة، كيلو';
  static const String alertThreshold = 'التنبيه عند (وحدة) — اختياري';
  static const String minWholesaleQty = 'أقل كمية للجملة — اختياري';
  static const String moreOptions = 'خيارات إضافية (اختياري)';
  static String receiveGoodsFor(String name) => 'استلام بضاعة: $name';
  static const String currentStock = 'المخزون الحالي';
  static const String requiredField = 'هذه الخانة مطلوبة';
  static const String invalidPrice = 'أدخل سعرًا صحيحًا أكبر من صفر';
  static const String invalidQuantity = 'أدخل كمية صحيحة أكبر من صفر';
  static const String saveFailed = 'تعذّر الحفظ';

  // البيع (المرحلة 5)
  static const String searchSaleHint = 'ابحث عن صنف للبيع…';
  static const String saleEmptyTitle = 'لسه ما في أصناف للبيع';
  static const String saleEmptyBody =
      'أضف أصنافك أولًا من شاشة الأصناف والمخزون، ثم ارجع هنا للبيع.';
  static const String goToItems = 'الذهاب للأصناف';
  static String saleLineTitle(String name) => 'بيع: $name';
  static const String addToBasket = 'أضف للسلة';
  static String wholesaleMinHint(String quantityWithUnit) =>
      'الجملة من $quantityWithUnit';
  static const String basketTitle = 'السلة';
  static const String basketEmpty =
      'السلة فارغة — اضغط على صنف لإضافته.';
  static const String totalLabel = 'الإجمالي';
  static const String cash = 'كاش';
  static const String transfer = 'تحويل';
  static const String paidLabel = 'المبلغ المدفوع (جنيه)';
  static const String changeLabel = 'الباقي';
  static const String shortfallLabel = 'المبلغ ناقص';
  static const String sellButton = 'بيع';
  static const String saleSuccessTitle = 'تم البيع';
  static const String newSale = 'بيع جديد';
  static const String quantityExceedsStock = 'الكمية أكبر من الموجود';
  static const String outOfStock = 'نفدت الكمية';
  static const String saleFailed = 'تعذّر إتمام البيع';
  static const String paidLessThanTotal = 'المبلغ المدفوع أقل من الإجمالي';
  static const String removeLine = 'حذف من السلة';
  static const String loadingSale = 'جارٍ تحميل الأصناف…';
  static const String saleInProgress = 'جارٍ إتمام البيع…';

  // المصروفات والداش بورد (المرحلة 6)
  static const String expenseAmountLabel = 'المبلغ (جنيه)';
  static const String expenseAmountHint = 'مثال: 500';
  static const String expenseDescriptionLabel = 'وصف المصروف';
  static const String expenseDescriptionHint = 'مثال: إيجار، كهرباء، مواصلات';
  static const String recordExpense = 'تسجيل مصروف';
  static const String expensesTodayListTitle = 'المصروفات المسجلة اليوم';
  static const String expensesTotalLabel = 'الإجمالي اليوم';
  static const String expensesEmptyTitle = 'لسه ما سجلت أي مصروف اليوم';
  static const String expensesEmptyBody =
      'سجّل أي مبلغ خرج من الدكان — إيجار، كهرباء، مواصلات — '
      'وسيظهر هنا.';
  static const String invalidAmount = 'أدخل مبلغًا صحيحًا أكبر من صفر';
  static const String loadingExpenses = 'جارٍ تحميل المصروفات…';
  static const String loadExpensesFailed = 'تعذّر تحميل المصروفات';
  static const String saveExpenseFailed = 'تعذّر تسجيل المصروف';
  static const String itemCountLabel = 'الأصناف';
  static const String remainingLabel = 'المتبقي';
  static const String lowStockAlertsTitle = 'تنبيهات الناقص';
  static const String lastMovementsTitle = 'آخر الحركات';
  static const String noMovementsYet = 'لا حركات بعد';
  static const String loadingDashboard = 'جارٍ تحميل الداش بورد…';
  static const String loadDashboardFailed = 'تعذّر تحميل الداش بورد';
  // تسميات الحركات في «آخر الحركات» (تُستخدم أيضًا في شاشة الجرد — المرحلة 7)
  static const String movementSale = 'بيع';
  static const String movementPurchase = 'استلام';
  static const String movementExpense = 'مصروف';
  static const String movementReturn = 'مرتجع';
  static const String movementCancel = 'إلغاء بيع';
  static const String movementStocktake = 'جرد';
  static const String stocktakeMatch = 'مطابق';
  static String stocktakeShortage(String quantity) => 'عجز: $quantity';
  static String stocktakeSurplus(String quantity) => 'زيادة: $quantity';

  // الجرد (المرحلة 7)
  static const String stocktakeSearchHint = 'ابحث عن صنف للجرد…';
  static const String stocktakeExpectedLabel = 'المتوقع';
  static const String stocktakeCountedLabel = 'العدد الفعلي';
  static const String stocktakeCountedHint = 'اكتب العدد الفعلي…';
  static const String stocktakeConfirm = 'تأكيد الجرد';
  static const String stocktakeSuccessTitle = 'تم الجرد';
  static const String stocktakeEmptyTitle = 'لسه ما في أصناف للجرد';
  static const String stocktakeEmptyBody =
      'أضف أصنافك أولًا من شاشة الأصناف والمخزون، ثم ارجع هنا للجرد.';
  static const String stocktakeLoading = 'جارٍ تحميل الجرد…';
  static const String stocktakeLoadFailed = 'تعذّر تحميل الجرد';
  static const String stocktakeSaveFailed = 'تعذّر حفظ الجرد';
  static const String stocktakeSaving = 'جارٍ حفظ الجرد…';
  static const String stocktakeInvalidCount =
      'أدخل عددًا صحيحًا (صفر أو أكثر)';
  static const String done = 'تم';
  static String stocktakeCountMatch(int count) => 'مطابق: $count';
  static String stocktakeCountShortage(int count) => 'عجز: $count';
  static String stocktakeCountSurplus(int count) => 'زيادة: $count';

  // التقارير — ملخص اليوم فقط (المرحلة 8)
  static const String loadingReport = 'جارٍ تحميل التقرير…';
  static const String loadReportFailed = 'تعذّر تحميل التقرير';
  static String reportDateLine(int day, int month, int year) =>
      'تقرير اليوم: $day/$month/$year';
  static const String reportsScopeNote = 'هذا ملخص اليوم فقط.';

  // النسخ الاحتياطي (المرحلة 8)
  static const String backupExplanation =
      'نسخة واحدة تحفظ كل بيانات دكانك: الأصناف والمبيعات '
      'والمصروفات والجرد والإعدادات. احفظها في مكان آمن، '
      'واستعدها إذا غيّرت تلفونك أو ضاعت بياناتك.';
  static const String backupCreate = 'عمل نسخة احتياطية';
  static const String backupRestore = 'استعادة نسخة';
  static const String backupWorking = 'جارٍ إنشاء النسخة…';
  static const String backupRestoring = 'جارٍ استعادة النسخة…';
  static const String backupSaved = 'تم حفظ النسخة';
  static String backupSavedAt(String path) => 'حُفظت في: $path';
  static const String backupRestored = 'تمت الاستعادة';
  static String backupRestoredCounts(int items, int entries) =>
      'أُعيد $items صنف و$entries سجل';
  static const String backupFailed = 'تعذّر إنشاء النسخة';
  static const String backupRestoreFailed = 'تعذّر استعادة النسخة';
  static const String backupInvalidFile =
      'هذا الملف ليس نسخة احتياطية من دكاني';
  static const String backupUnsupportedVersion =
      'هذه النسخة من ملف قديم غير مدعوم';
  static const String backupCorrupt = 'ملف النسخة تالف ولا يمكن قراءته';

  // عام
  static const String save = 'حفظ';
  static const String saving = 'جارٍ الحفظ…';
  static const String cancel = 'إلغاء';

  // رسائل أخطاء ودية للتاجر (المرحلة 9) — بلا نص إنجليزي تقني
  // على الشاشة أبدًا؛ رسائل الاستثناءات العربية تُعرض كما هي.
  static const String genericError = 'حدث خطأ غير متوقع، حاول مرة أخرى';
  static const String databaseError =
      'حدث خطأ في قاعدة البيانات، حاول مرة أخرى';
  static const String storageError =
      'تعذّر الوصول إلى التخزين، تحقق من المساحة وحاول مرة أخرى';
  static const String backupSaveFailed = 'تعذّر حفظ النسخة';
  static const String backupReadFailed = 'تعذّر قراءة الملف المختار';
  static const String defaultUnit = 'حبة';

  // المرتجع وإلغاء البيع (المرحلة 9)
  static const String returns = 'المرتجع';
  static const String returnsEmptyTitle = 'لا توجد مبيعات بعد';
  static const String returnsEmptyBody =
      'عندما تبيع شيئًا ستظهر مبيعاتك هنا، ويمكنك إرجاع أي سطر '
      'أو إلغاء بيع كامل.';
  static const String loadingReturns = 'جارٍ تحميل المبيعات…';
  static const String loadReturnsFailed = 'تعذّر تحميل المبيعات';
  static const String returnLine = 'إرجاع';
  static const String cancelSale = 'إلغاء البيع';
  static const String returnLineTitle = 'إرجاع سطر';
  static const String returnQuantityLabel = 'الكمية المُرجعة';
  static const String returnConfirm = 'تأكيد الإرجاع';
  static const String returnSuccess = 'تم الإرجاع';
  static const String cancelSaleTitle = 'إلغاء البيع';
  static String cancelSaleBody(String total) =>
      'سيُعاد كل ما تبقى من هذا البيع إلى المخزون، '
      'ويُخصم $total من إيراد اليوم. هل أنت متأكد؟';
  static const String cancelSaleSuccess = 'تم إلغاء البيع';
  static const String soldLabel = 'المباع';
  static const String returnedLabel = 'المرتجع';
  static const String originalTotalLabel = 'الإجمالي الأصلي';
  static const String netTotalLabel = 'الصافي بعد المرتجع';
  static const String fullyReturned = 'مُرتجع بالكامل';
  static const String invalidReturnQuantity =
      'أدخل كمية صحيحة لا تتجاوز المتبقي';
  static const String returnFailed = 'تعذّر الإرجاع';
  static const String cancelSaleFailed = 'تعذّر إلغاء البيع';
}
