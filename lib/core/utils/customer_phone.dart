/// Canonical Indonesian mobile number used by customer validation and Laravel.
abstract final class CustomerPhone {
  static String? normalize(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final compact = value.trim().replaceAll(RegExp(r'[\s().-]+'), '');
    if (!RegExp(r'^(?:\+62|62|0)8[1-9][0-9]{6,10}$').hasMatch(compact)) {
      return null;
    }
    if (compact.startsWith('+')) return compact.substring(1);
    return compact.startsWith('0') ? '62${compact.substring(1)}' : compact;
  }
}
