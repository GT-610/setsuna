import 'settings.dart';

/// The aria2 engine options shared by the built-in and remote instances.
///
/// One field set, one parser and one validator: the local Settings form and
/// the remote `getGlobalOption` form both build this model, so an option can
/// never mean two different things depending on where it is edited.
class EngineOptions {
  const EngineOptions({
    this.downloadDir = '',
    this.maxConcurrentDownloads = 5,
    this.maxConnectionPerServer = 16,
    this.split = 16,
    this.continueDownloads = true,
    this.maxOverallDownloadLimitKbps = 0,
    this.maxOverallUploadLimitKbps = 0,
    this.btSaveMetadata = true,
    this.btLoadSavedMetadata = true,
    this.btRequireCrypto = false,
    this.keepSeeding = false,
    this.seedRatio = '1.0',
    this.seedTime = 60,
    this.btListenPort = '6881-6999',
    this.dhtListenPort = '26701',
    this.enableDht6 = true,
    this.btTracker = '',
    this.btExcludeTracker = '',
    this.proxyEnabled = false,
    this.allProxy = '',
    this.noProxy = '',
    this.autoFileRenaming = true,
    this.allowOverwrite = false,
    this.userAgent = Settings.defaultUserAgent,
  });

  static const int minConcurrentDownloadsLimit = 1;
  static const int maxConcurrentDownloadsLimit = engineMaxConcurrentDownloads;
  static const int minConnectionsPerServerLimit = 1;
  static const int maxConnectionsPerServerLimit = 128;
  static const int minSplitLimit = 1;
  static const int maxSplitLimit = 128;
  static const int maxSpeedLimitKbps = engineMaxSpeedLimitKbps;
  static const int maxSeedTimeMinutes = engineMaxSeedTimeMinutes;
  static const int indefiniteSeedTimeMinutes = engineMaxSeedTimeMinutes;
  static const int minPort = 1;
  static const int maxPort = 65535;

  /// aria2 documents DHT listening ports as 1024-65535; the settings loader
  /// rejects anything lower, so validation has to reject it too.
  static const int minDhtPort = 1024;

  final String downloadDir;
  final int maxConcurrentDownloads;
  final int maxConnectionPerServer;
  final int split;
  final bool continueDownloads;
  final int maxOverallDownloadLimitKbps;
  final int maxOverallUploadLimitKbps;
  final bool btSaveMetadata;
  final bool btLoadSavedMetadata;
  final bool btRequireCrypto;
  final bool keepSeeding;
  final String seedRatio;
  final int seedTime;
  final String btListenPort;
  final String dhtListenPort;
  final bool enableDht6;
  final String btTracker;
  final String btExcludeTracker;
  final bool proxyEnabled;
  final String allProxy;
  final String noProxy;
  final bool autoFileRenaming;
  final bool allowOverwrite;
  final String userAgent;

  EngineOptions copyWith({
    String? downloadDir,
    int? maxConcurrentDownloads,
    int? maxConnectionPerServer,
    int? split,
    bool? continueDownloads,
    int? maxOverallDownloadLimitKbps,
    int? maxOverallUploadLimitKbps,
    bool? btSaveMetadata,
    bool? btLoadSavedMetadata,
    bool? btRequireCrypto,
    bool? keepSeeding,
    String? seedRatio,
    int? seedTime,
    String? btListenPort,
    String? dhtListenPort,
    bool? enableDht6,
    String? btTracker,
    String? btExcludeTracker,
    bool? proxyEnabled,
    String? allProxy,
    String? noProxy,
    bool? autoFileRenaming,
    bool? allowOverwrite,
    String? userAgent,
  }) {
    return EngineOptions(
      downloadDir: downloadDir ?? this.downloadDir,
      maxConcurrentDownloads:
          maxConcurrentDownloads ?? this.maxConcurrentDownloads,
      maxConnectionPerServer:
          maxConnectionPerServer ?? this.maxConnectionPerServer,
      split: split ?? this.split,
      continueDownloads: continueDownloads ?? this.continueDownloads,
      maxOverallDownloadLimitKbps:
          maxOverallDownloadLimitKbps ?? this.maxOverallDownloadLimitKbps,
      maxOverallUploadLimitKbps:
          maxOverallUploadLimitKbps ?? this.maxOverallUploadLimitKbps,
      btSaveMetadata: btSaveMetadata ?? this.btSaveMetadata,
      btLoadSavedMetadata: btLoadSavedMetadata ?? this.btLoadSavedMetadata,
      btRequireCrypto: btRequireCrypto ?? this.btRequireCrypto,
      keepSeeding: keepSeeding ?? this.keepSeeding,
      seedRatio: seedRatio ?? this.seedRatio,
      seedTime: seedTime ?? this.seedTime,
      btListenPort: btListenPort ?? this.btListenPort,
      dhtListenPort: dhtListenPort ?? this.dhtListenPort,
      enableDht6: enableDht6 ?? this.enableDht6,
      btTracker: btTracker ?? this.btTracker,
      btExcludeTracker: btExcludeTracker ?? this.btExcludeTracker,
      proxyEnabled: proxyEnabled ?? this.proxyEnabled,
      allProxy: allProxy ?? this.allProxy,
      noProxy: noProxy ?? this.noProxy,
      autoFileRenaming: autoFileRenaming ?? this.autoFileRenaming,
      allowOverwrite: allowOverwrite ?? this.allowOverwrite,
      userAgent: userAgent ?? this.userAgent,
    );
  }

  /// Builds the model from the persisted built-in settings.
  factory EngineOptions.fromSettings(Settings settings) {
    return EngineOptions(
      downloadDir: settings.downloadDir,
      maxConcurrentDownloads: settings.maxConcurrentDownloads,
      maxConnectionPerServer: settings.maxConnectionPerServer,
      split: settings.split,
      continueDownloads: settings.continueDownloads,
      maxOverallDownloadLimitKbps: settings.maxOverallDownloadLimit,
      maxOverallUploadLimitKbps: settings.maxOverallUploadLimit,
      btSaveMetadata: settings.btSaveMetadata,
      btLoadSavedMetadata: settings.btLoadSavedMetadata,
      btRequireCrypto: settings.btForceEncryption,
      keepSeeding: settings.keepSeeding,
      seedRatio: formatSeedRatio(settings.seedRatio),
      seedTime: settings.seedTime,
      btListenPort: settings.btListenPort,
      dhtListenPort: settings.dhtListenPort.toString(),
      enableDht6: settings.enableDht6,
      btTracker: settings.btTracker,
      btExcludeTracker: settings.btExcludeTracker,
      proxyEnabled: settings.proxyEnabled,
      allProxy: settings.allProxy,
      noProxy: settings.noProxy,
      autoFileRenaming: settings.autoFileRenaming,
      allowOverwrite: settings.allowOverwrite,
      userAgent: settings.userAgent,
    );
  }

  /// Builds the model from aria2 `getGlobalOption` output.
  factory EngineOptions.fromGlobalOptions(Map<String, String> options) {
    final seedTime = _parseInt(
      options['seed-time'],
      fallback: 0,
      min: 0,
      max: maxSeedTimeMinutes,
    );
    return EngineOptions(
      downloadDir: options['dir']?.trim() ?? '',
      maxConcurrentDownloads: _parseInt(
        options['max-concurrent-downloads'],
        fallback: 5,
        min: 1,
        max: maxConcurrentDownloadsLimit,
      ),
      maxConnectionPerServer: _parseInt(
        options['max-connection-per-server'],
        fallback: 16,
        min: 1,
        max: maxConnectionsPerServerLimit,
      ),
      split: _parseInt(
        options['split'],
        fallback: 5,
        min: 1,
        max: maxSplitLimit,
      ),
      continueDownloads: _parseBool(options['continue'], fallback: true),
      maxOverallDownloadLimitKbps: parseSpeedLimitToKbps(
        options['max-overall-download-limit'],
      ),
      maxOverallUploadLimitKbps: parseSpeedLimitToKbps(
        options['max-overall-upload-limit'],
      ),
      btSaveMetadata: _parseBool(options['bt-save-metadata'], fallback: true),
      btLoadSavedMetadata: _parseBool(
        options['bt-load-saved-metadata'],
        fallback: true,
      ),
      btRequireCrypto: _parseBool(
        options['bt-require-crypto'],
        fallback: false,
      ),
      keepSeeding: seedTime >= indefiniteSeedTimeMinutes,
      seedRatio: _normalizeSeedRatio(options['seed-ratio'], fallback: '1.0'),
      seedTime: seedTime,
      btListenPort: options['listen-port']?.trim() ?? '',
      dhtListenPort: options['dht-listen-port']?.trim() ?? '',
      enableDht6: _parseBool(options['enable-dht6'], fallback: true),
      btTracker: options['bt-tracker']?.trim() ?? '',
      btExcludeTracker: options['bt-exclude-tracker']?.trim() ?? '',
      proxyEnabled: (options['all-proxy'] ?? '').trim().isNotEmpty,
      allProxy: options['all-proxy']?.trim() ?? '',
      noProxy: options['no-proxy']?.trim() ?? '',
      autoFileRenaming: _parseBool(
        options['auto-file-renaming'],
        fallback: true,
      ),
      allowOverwrite: _parseBool(options['allow-overwrite'], fallback: false),
      userAgent: options['user-agent']?.trim() ?? '',
    );
  }

  /// Canonical aria2 option map used for `changeOption` and runtime apply.
  ///
  /// Every key is always present so clearing a field actually clears the
  /// running engine value instead of leaving the previous one behind.
  Map<String, String> toGlobalOptions() {
    final effectiveSeedTime = keepSeeding
        ? indefiniteSeedTimeMinutes
        : seedTime;
    final effectiveSeedRatio = keepSeeding
        ? '0'
        : normalizeSeedRatio(seedRatio);
    return {
      'dir': downloadDir.trim(),
      'max-concurrent-downloads': maxConcurrentDownloads.toString(),
      'max-connection-per-server': maxConnectionPerServer.toString(),
      'split': split.toString(),
      'continue': continueDownloads.toString(),
      'max-overall-download-limit': formatSpeedLimitOption(
        maxOverallDownloadLimitKbps,
      ),
      'max-overall-upload-limit': formatSpeedLimitOption(
        maxOverallUploadLimitKbps,
      ),
      'bt-save-metadata': btSaveMetadata.toString(),
      'bt-load-saved-metadata': btLoadSavedMetadata.toString(),
      'bt-require-crypto': btRequireCrypto.toString(),
      'seed-time': effectiveSeedTime.toString(),
      'seed-ratio': effectiveSeedRatio,
      'listen-port': btListenPort.trim(),
      'dht-listen-port': dhtListenPort.trim(),
      'enable-dht6': enableDht6.toString(),
      'bt-tracker': btTracker.trim(),
      'bt-exclude-tracker': btExcludeTracker.trim(),
      'all-proxy': proxyEnabled ? allProxy.trim() : '',
      'no-proxy': proxyEnabled ? noProxy.trim() : '',
      'auto-file-renaming': autoFileRenaming.toString(),
      'allow-overwrite': allowOverwrite.toString(),
      'user-agent': userAgent.trim(),
    };
  }

  /// Options whose value differs from [baseline].
  Map<String, String> diffFrom(EngineOptions baseline) {
    final current = toGlobalOptions();
    final previous = baseline.toGlobalOptions();
    return {
      for (final entry in current.entries)
        if (previous[entry.key] != entry.value) entry.key: entry.value,
    };
  }

  /// Returns the first invalid field, or null when the draft is saveable.
  ///
  /// aria2 accepts a DHT port range or a comma-separated list, and its
  /// documented default is `6881-6999`. Remote engines keep whatever they
  /// report, so ranges are accepted there; the built-in engine passes
  /// [allowDhtPortRange] false because its settings store a single integer.
  EngineOptionsValidationError? validate({bool allowDhtPortRange = true}) {
    if (downloadDir.trim().isEmpty) {
      return EngineOptionsValidationError.downloadDirRequired;
    }
    if (parseSeedRatio(seedRatio) == null) {
      return EngineOptionsValidationError.seedRatioInvalid;
    }
    if (btListenPort.trim().isEmpty) {
      return EngineOptionsValidationError.btListenPortRequired;
    }
    if (!isValidPortSpec(btListenPort)) {
      return EngineOptionsValidationError.btListenPortInvalid;
    }
    if (dhtListenPort.trim().isEmpty) {
      return EngineOptionsValidationError.dhtListenPortRequired;
    }
    if (!isValidPortSpec(dhtListenPort, min: minDhtPort)) {
      return EngineOptionsValidationError.dhtListenPortInvalid;
    }
    if (!allowDhtPortRange && !isSinglePort(dhtListenPort)) {
      return EngineOptionsValidationError.dhtListenPortRangeNotSupported;
    }
    return null;
  }

  /// Normalizes a seed ratio for display and comparison.
  static String normalizeSeedRatio(String raw) {
    final parsed = parseSeedRatio(raw);
    if (parsed == null) {
      return raw.trim();
    }
    return formatSeedRatio(parsed);
  }

  static String formatSeedRatio(double value) {
    if (value == value.roundToDouble()) {
      return value.toStringAsFixed(1);
    }
    return value.toString();
  }

  static double? parseSeedRatio(String raw) {
    final value = raw.trim();
    if (value.isEmpty) {
      return null;
    }
    final parsed = double.tryParse(value);
    // NaN and Infinity are not valid aria2 ratios, and a NaN would also make
    // every later settings save fail because it cannot be JSON-encoded.
    if (parsed == null || !parsed.isFinite || parsed < 0) {
      return null;
    }
    return parsed;
  }

  /// Accepts aria2 port specifications: `6881`, `6881-6999`, or a
  /// comma-separated list such as `6881,6882`.
  static bool isValidPortSpec(String raw, {int min = minPort}) {
    final value = raw.trim();
    if (value.isEmpty) {
      return false;
    }
    for (final entry in value.split(',')) {
      final parts = entry.trim().split('-');
      if (parts.length > 2) {
        return false;
      }
      final numbers = <int>[];
      for (final part in parts) {
        final port = int.tryParse(part.trim());
        if (port == null || port < min || port > maxPort) {
          return false;
        }
        numbers.add(port);
      }
      if (numbers.length == 2 && numbers.first > numbers.last) {
        return false;
      }
    }
    return true;
  }

  static bool isSinglePort(String raw) =>
      !raw.contains('-') && !raw.contains(',');

  /// Parses an aria2 speed limit (`0`, `1024K`, `2M`, or raw bytes) to KiB/s.
  static int parseSpeedLimitToKbps(String? raw) {
    final value = (raw ?? '').trim().toLowerCase();
    if (value.isEmpty || value == '0') {
      return 0;
    }
    if (value.endsWith('k')) {
      return _clamp(int.tryParse(value.substring(0, value.length - 1)) ?? 0);
    }
    if (value.endsWith('m')) {
      final parsed = double.tryParse(value.substring(0, value.length - 1));
      return _clamp(parsed == null ? 0 : (parsed * 1024).round());
    }
    final bytes = int.tryParse(value);
    if (bytes == null || bytes <= 0) {
      return 0;
    }
    return _clamp((bytes / 1024).ceil());
  }

  static String formatSpeedLimitOption(int kbps) {
    return kbps > 0 ? '${kbps}K' : '0';
  }

  static int _clamp(int value) {
    if (value < 0) {
      return 0;
    }
    return value > maxSpeedLimitKbps ? maxSpeedLimitKbps : value;
  }

  static int _parseInt(
    String? raw, {
    required int fallback,
    required int min,
    required int max,
  }) {
    final parsed = int.tryParse((raw ?? '').trim());
    if (parsed == null || parsed < min) {
      return fallback;
    }
    return parsed > max ? max : parsed;
  }

  static bool _parseBool(String? raw, {required bool fallback}) {
    final value = (raw ?? '').trim().toLowerCase();
    if (value == 'true') {
      return true;
    }
    if (value == 'false') {
      return false;
    }
    return fallback;
  }

  static String _normalizeSeedRatio(String? raw, {required String fallback}) {
    final value = (raw ?? '').trim();
    if (value.isEmpty) {
      return fallback;
    }
    return normalizeSeedRatio(value);
  }
}

enum EngineOptionsValidationError {
  downloadDirRequired,
  seedRatioInvalid,
  btListenPortRequired,
  btListenPortInvalid,
  dhtListenPortRequired,
  dhtListenPortInvalid,
  dhtListenPortRangeNotSupported,
}
