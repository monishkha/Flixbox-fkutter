class ApiConfig {
  ApiConfig._();

  static const String baseUrl = 'http://80.96.108.239:3000/api';
  static const String tmdbImageBase = 'https://image.tmdb.org/t/p';
  static const Duration freshCacheTtl = Duration(minutes: 5);
  static const Duration staleCacheTtl = Duration(minutes: 30);
  static const Duration playbackCacheTtl = Duration(minutes: 10);
  static const Duration requestTimeout = Duration(seconds: 25);

  static const Set<String> globalBrands = {'apple', 'discovery', 'aha'};

  static const List<String> allOttBrands = [
    'netflix',
    'prime',
    'jiohotstar',
    'zee5',
    'apple',
    'sonyliv',
    'discovery',
    'aha',
  ];
}
