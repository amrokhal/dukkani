import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sqflite/sqflite.dart';

import '../../core/money.dart';
import '../../domain/entities/day_summary.dart';
import '../../domain/repositories/repositories.dart';
import '../../l10n/strings_ar.dart';
import '../errors/friendly_errors.dart';
import '../providers/providers.dart';

/// التقارير — ملخص اليوم فقط (المرحلة 8).
///
/// بسيطة عمدًا: نفس أرقام الداش بورد محسوبة من السجل، بلا
/// أسبوعي ولا شهري ولا قيمة مخزون ولا أكثر مبيعًا (مؤجلة
/// بقرار المستخدم) — فالتقرير هنا صفحة واحدة يقرأها التاجر
/// في نظرة واحدة. نصوص التحميل والخطأ مميّزة عن الداش بورد
/// (قاعدة المراحل السابقة: لا نصَّين متطابقين في شاشتين
/// يمكن أن تتكدسا في مسار واحد).
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key});

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  /// قاعدة البيانات والمستودع — تُلتقطان في `initState` لأن `ref`
  /// لا يعمل داخل `dispose()`.
  late final Database _db;
  late final LedgerRepository _ledgerRepo;

  DaySummary? _summary;
  var _loading = true;
  String? _error;

  /// صحيح بعد أول تحميل — إعادة التحميل تحتفظ بالمحتوى القديم
  /// ولا تعرض مؤشرًا كاملًا من جديد (نمط الداش بورد).
  var _hasLoaded = false;

  @override
  void initState() {
    super.initState();
    _db = ref.read(databaseProvider);
    _ledgerRepo = ref.read(ledgerRepositoryProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final firstLoad = !_hasLoaded;
    if (firstLoad) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final summary = await _ledgerRepo.daySummary(_db, DateTime.now());
      if (!mounted) return;
      setState(() {
        _summary = summary;
        _loading = false;
        _hasLoaded = true;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = friendlyErrorMessage(e);
        _loading = false;
        _hasLoaded = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text(StringsAr.reports)),
      body: _buildBody(),
    );
  }

  Widget _buildBody() {
    if (_loading) {
      return const Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text(StringsAr.loadingReport),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                StringsAr.loadReportFailed,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 18),
              ),
              const SizedBox(height: 8),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _load,
                child: const Text(StringsAr.retry),
              ),
            ],
          ),
        ),
      );
    }
    final summary = _summary!;
    final now = DateTime.now();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            StringsAr.reportDateLine(now.day, now.month, now.year),
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _ReportCard(
                  label: StringsAr.todaySales,
                  value: Money.formatPiasters(summary.revenuePiasters),
                  sub:
                      '${StringsAr.retailPriceLabel} '
                      '${Money.formatPiasters(summary.retailRevenuePiasters)}'
                      ' • ${StringsAr.wholesalePriceLabel} '
                      '${Money.formatPiasters(summary.wholesaleRevenuePiasters)}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ReportCard(
                  label: StringsAr.todayExpenses,
                  value: Money.formatPiasters(summary.expensesPiasters),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ReportCard(
                  label: StringsAr.todayNetProfit,
                  value: summary.netProfitPiasters == null
                      ? StringsAr.noDataYet
                      : Money.formatPiasters(summary.netProfitPiasters!),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${StringsAr.itemCountLabel}: ${summary.itemCount}',
                      style: const TextStyle(fontSize: 18),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${StringsAr.lowStock}: ${summary.lowStockCount}',
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        fontSize: 18,
                        color: summary.lowStockCount > 0
                            ? Theme.of(context).colorScheme.error
                            : null,
                        fontWeight: summary.lowStockCount > 0
                            ? FontWeight.bold
                            : null,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            StringsAr.reportsScopeNote,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14),
          ),
        ],
      ),
    );
  }
}

class _ReportCard extends StatelessWidget {
  const _ReportCard({
    required this.label,
    required this.value,
    this.sub,
  });

  final String label;
  final String value;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        child: Column(
          children: [
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 16),
            ),
            const SizedBox(height: 4),
            Text(
              value,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            if (sub != null) ...[
              const SizedBox(height: 4),
              Text(
                sub!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 14),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
