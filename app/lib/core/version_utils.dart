class VersionUtils {
  /// Returns true if [currentVersion] is less than [minimumVersion].
  /// Assumes semantic versioning (e.g., '1.0.0').
  static bool isVersionLessThan(String currentVersion, String minimumVersion) {
    try {
      final List<int> currentParts = currentVersion.split('.').map(int.parse).toList();
      final List<int> minimumParts = minimumVersion.split('.').map(int.parse).toList();

      for (int i = 0; i < 3; i++) {
        final int currentPart = i < currentParts.length ? currentParts[i] : 0;
        final int minimumPart = i < minimumParts.length ? minimumParts[i] : 0;

        if (currentPart < minimumPart) return true;
        if (currentPart > minimumPart) return false;
      }
      return false;
    } catch (e) {
      return false;
    }
  }
}
