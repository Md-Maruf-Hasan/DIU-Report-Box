DateTime? supabaseDateTime(Object? value) {
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  return null;
}

List<String> supabaseStringList(Object? value) {
  if (value is! List) return const [];
  return value.whereType<String>().toList();
}
