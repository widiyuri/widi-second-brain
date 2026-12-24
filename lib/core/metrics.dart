/// Deterministic marketing and project calculations.
/// The AI only interprets these numbers; it never computes them.
library;

class CampaignMetrics {
  CampaignMetrics({
    required this.spend,
    required this.taxPercent,
    required this.impressions,
    required this.clicks,
    required this.leads,
    required this.conversions,
    required this.revenue,
    this.targetRoas = 0,
  });

  final double spend, taxPercent, impressions, clicks, leads, conversions, revenue, targetRoas;

  static double? _div(double a, double b) => b == 0 ? null : a / b;

  /// Ad tax (PPN) paid on top of the spend.
  double get tax => spend * taxPercent / 100;
  double get totalCost => spend + tax;
  double get profit => revenue - totalCost;
  double? get ctr => _div(clicks, impressions) == null ? null : clicks / impressions * 100;
  double? get cpc => _div(totalCost, clicks);
  double? get cpm => impressions == 0 ? null : totalCost / impressions * 1000;
  double? get cpl => _div(totalCost, leads);
  double? get conversionRate => clicks == 0 ? null : conversions / clicks * 100;
  double? get leadToSale => leads == 0 ? null : conversions / leads * 100;
  double? get cac => _div(totalCost, conversions);
  double? get roas => _div(revenue, totalCost);
  double? get roi => totalCost == 0 ? null : profit / totalCost * 100;
  double? get aov => _div(revenue, conversions);

  /// Revenue needed to break even, ROAS 1.0 including tax.
  double get breakEvenRevenue => totalCost;

  bool? get meetsTarget => targetRoas <= 0 || roas == null ? null : roas! >= targetRoas;

  Map<String, num?> toMap() => {
    'biaya_iklan': spend,
    'pajak_persen': taxPercent,
    'pajak': tax,
    'total_biaya': totalCost,
    'impression': impressions,
    'klik': clicks,
    'lead': leads,
    'konversi': conversions,
    'omzet': revenue,
    'laba_rugi': profit,
    'ctr_persen': ctr,
    'cpc': cpc,
    'cpm': cpm,
    'cpl': cpl,
    'conversion_rate_persen': conversionRate,
    'cac': cac,
    'roas': roas,
    'roi_persen': roi,
    'target_roas': targetRoas,
  };
}

class TaskProgressInput {
  const TaskProgressInput({required this.done, this.weight = 1});
  final bool done;
  final double weight;
}

/// Project progress in 0..100.
/// - auto: share of finished tasks and milestones (each counts once)
/// - weighted: tasks weighted by their weight; milestones weigh 1
/// - manual: the stored manual value
double projectProgress({required String mode, required List<TaskProgressInput> tasks, required List<bool> milestonesDone, double manual = 0}) {
  if (mode == 'manual') return manual.clamp(0, 100).toDouble();
  double total = 0, done = 0;
  for (final t in tasks) {
    final w = mode == 'weighted' ? (t.weight <= 0 ? 0.0 : t.weight) : 1.0;
    total += w;
    if (t.done) done += w;
  }
  for (final m in milestonesDone) {
    total += 1;
    if (m) done += 1;
  }
  if (total == 0) return 0;
  return done / total * 100;
}

/// Weighted score for an idea, 0..10, from criteria scored 1..10.
/// Risk and capital need are inverted (high risk lowers the score).
double ideaTotalScore(Map<String, num> scores) {
  const inverted = {'kebutuhan_modal', 'tingkat_persaingan', 'risiko'};
  if (scores.isEmpty) return 0;
  double sum = 0;
  for (final e in scores.entries) {
    final v = e.value.toDouble().clamp(1, 10);
    sum += inverted.contains(e.key) ? 11 - v : v;
  }
  return sum / scores.length;
}

const ideaCriteria = {
  'potensi_pasar': 'Potensi pasar',
  'kebutuhan_modal': 'Kebutuhan modal',
  'potensi_profit': 'Potensi profit',
  'tingkat_persaingan': 'Tingkat persaingan',
  'kemudahan_eksekusi': 'Kemudahan eksekusi',
  'skalabilitas': 'Skalabilitas',
  'risiko': 'Risiko',
  'kesesuaian_sumber_daya': 'Kesesuaian dengan sumber daya',
};

/// Estimated DeepSeek cost in USD.
double estimateCostUsd({
  required int cacheHit,
  required int cacheMiss,
  required int output,
  required double pricePerMHit,
  required double pricePerMMiss,
  required double pricePerMOut,
}) => cacheHit / 1e6 * pricePerMHit + cacheMiss / 1e6 * pricePerMMiss + output / 1e6 * pricePerMOut;

/// Monthly income target progress, computed locally.
class IncomeProgress {
  IncomeProgress({required this.target, required this.realized, required this.month, DateTime? today}) : today = today ?? DateTime.now();
  final double target, realized;
  final String month; // YYYY-MM
  final DateTime today;

  DateTime get start => DateTime(int.parse(month.substring(0, 4)), int.parse(month.substring(5, 7)));
  DateTime get end => DateTime(start.year, start.month + 1, 0);
  int get daysInMonth => end.day;
  double get percent => target <= 0 ? 0 : realized / target * 100;
  double get remaining => (target - realized) < 0 ? 0 : target - realized;
  bool get achieved => target > 0 && realized >= target;

  /// Days left including today; 0 when the month is over.
  int get daysLeft {
    final t = DateTime(today.year, today.month, today.day);
    if (t.isAfter(end)) return 0;
    if (t.isBefore(start)) return daysInMonth;
    return end.day - t.day + 1;
  }

  /// Income needed per remaining day to still reach the target.
  double get neededPerDay => daysLeft == 0 ? remaining : remaining / daysLeft;

  /// Where a straight-line pace says the month should be by today.
  double get expectedByToday {
    final t = DateTime(today.year, today.month, today.day);
    if (t.isBefore(start)) return 0;
    if (t.isAfter(end)) return target;
    return target * t.day / daysInMonth;
  }

  bool get onTrack => realized >= expectedByToday;
}
