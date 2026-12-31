/// 纯函数格式化与日期工具，供模型、控制器、UI 共用。
library;

String two(int v) => v.toString().padLeft(2, '0');

String ymd(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

String hm(DateTime d) => '${two(d.hour)}:${two(d.minute)}';

String monthKeyOf(DateTime d) => '${d.year}-${two(d.month)}';

String currentMonthKey([DateTime? now]) => monthKeyOf(now ?? DateTime.now());

String monthLabel(String ym) {
  final parts = ym.split('-');
  if (parts.length != 2) return ym;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (y == null || m == null) return ym;
  return '$y年$m月';
}

String monthShortLabel(String ym) {
  final parts = ym.split('-');
  if (parts.length != 2) return ym;
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (y == null || m == null) return ym;
  return '${two(y % 100)}/${two(m)}';
}

/// 在 YYYY-MM 上加减月份，返回新的 YYYY-MM。
String shiftMonth(String ym, int delta) {
  final parts = ym.split('-');
  final y = int.tryParse(parts.isNotEmpty ? parts[0] : '') ?? DateTime.now().year;
  final m = int.tryParse(parts.length > 1 ? parts[1] : '') ?? DateTime.now().month;
  final total = y * 12 + (m - 1) + delta;
  final ny = total ~/ 12;
  final nm = total % 12 + 1;
  return '$ny-${two(nm)}';
}

int daysInMonth(int year, int month) => DateTime(year, month + 1, 0).day;

/// 从 [from] 向前列出 [count] 个月（含当月），最新在前。
List<String> recentMonths({int count = 12, DateTime? now}) {
  final base = currentMonthKey(now);
  return List<String>.generate(count, (i) => shiftMonth(base, -i));
}

DateTime? parseDateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is int) {
    final ms = value > 100000000000 ? value : value * 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms);
  }
  if (value is String) {
    final s = value.trim();
    if (s.isEmpty) return null;
    final n = num.tryParse(s);
    if (n != null) return parseDateTime(n);
    return DateTime.tryParse(s);
  }
  return null;
}

String formatDateTime(DateTime? d, {bool withSeconds = false}) {
  if (d == null) return '—';
  final local = d.toLocal();
  final date = ymd(local);
  final time = withSeconds
      ? '${two(local.hour)}:${two(local.minute)}:${two(local.second)}'
      : hm(local);
  return '$date $time';
}

String formatShortDateTime(DateTime? d) {
  if (d == null) return '—';
  final local = d.toLocal();
  return '${two(local.month)}-${two(local.day)} ${hm(local)}';
}

/// 千分位 + 固定小数位。null 返回 fallback（默认「—」）。
String formatNumber(num? value, {int decimals = 0, String fallback = '—'}) {
  if (value == null || value.isNaN || value.isInfinite) return fallback;
  final negative = value < 0;
  final fixed = value.abs().toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final intPart = parts[0];
  final buffer = StringBuffer();
  for (var i = 0; i < intPart.length; i++) {
    if (i > 0 && (intPart.length - i) % 3 == 0) buffer.write(',');
    buffer.write(intPart[i]);
  }
  final decimalPart = parts.length > 1 ? '.${parts[1]}' : '';
  return '${negative ? '-' : ''}$buffer$decimalPart';
}

String formatDistance(num? km, {int decimals = 0}) =>
    km == null ? '—' : '${formatNumber(km, decimals: decimals)} km';

String formatKwh(num? kwh, {int decimals = 1}) =>
    kwh == null ? '—' : '${formatNumber(kwh, decimals: decimals)} kWh';

String formatPercent(num? percent, {int decimals = 0}) =>
    percent == null ? '—' : '${formatNumber(percent, decimals: decimals)}%';

String formatDurationMinutes(num? minutes) {
  if (minutes == null) return '—';
  final m = minutes.round();
  if (m < 60) return '$m 分钟';
  final h = m ~/ 60;
  final rest = m % 60;
  return rest == 0 ? '$h 小时' : '$h 小时 $rest 分钟';
}

String formatDurationHours(num? hours) {
  if (hours == null) return '—';
  return '${formatNumber(hours, decimals: 1)} 小时';
}

String relativeSince(DateTime? time, {DateTime? now}) {
  if (time == null) return '尚未同步';
  final diff = (now ?? DateTime.now()).difference(time);
  if (diff.isNegative) return '刚刚';
  if (diff.inSeconds < 60) return '刚刚';
  if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
  if (diff.inHours < 24) return '${diff.inHours} 小时前';
  if (diff.inDays < 7) return '${diff.inDays} 天前';
  return formatDateTime(time);
}
