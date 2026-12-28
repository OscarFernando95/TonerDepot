/// "2 días, 3 horas y 30 minutos". Null si no hay al menos un minuto (fin antes o igual que el inicio).
String? formatDuration(DateTime start, DateTime end) {
  final total = end.difference(start).inMinutes;
  if (total <= 0) return null;
  String plural(int n, String unit) => '$n $unit${n == 1 ? '' : 's'}';
  final days = total ~/ 1440;
  final hours = total % 1440 ~/ 60;
  final minutes = total % 60;
  final parts = [
    if (days > 0) plural(days, 'día'),
    if (hours > 0) plural(hours, 'hora'),
    if (minutes > 0) plural(minutes, 'minuto'),
  ];
  if (parts.length == 1) return parts.first;
  return '${parts.sublist(0, parts.length - 1).join(', ')} y ${parts.last}';
}
