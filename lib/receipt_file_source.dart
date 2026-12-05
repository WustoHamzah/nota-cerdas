/// Resolves a local filesystem path only on platforms that can read it.
///
/// Flutter Web exposes picked file bytes but does not expose a usable
/// filesystem path. The scan flow must therefore upload [bytes] to the API
/// when running in a browser.
class ReceiptFileSource {
  ReceiptFileSource._();

  static String? usablePath({
    required String? path,
    required bool isWeb,
  }) {
    if (isWeb || path == null || path.trim().isEmpty) return null;
    return path;
  }
}
