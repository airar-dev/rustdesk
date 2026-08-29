String applyAirarBranding(String value, {required bool enabled}) {
  if (!enabled) return value;
  return value
      .replaceAll(RegExp('RustDesk', caseSensitive: false), 'AIRAR')
      .replaceAll(RegExp(r'\bRust\b', caseSensitive: false), 'AIRAR');
}
