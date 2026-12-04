import '../generated/l10n/l10n.dart';
import '../models/builtin_engine_availability.dart';

extension BuiltinEngineLabels on BuiltinEngineAvailability {
  String label(AppLocalizations l10n) => switch (this) {
    BuiltinEngineAvailability.unavailable => l10n.builtinEngineUnavailable,
    BuiltinEngineAvailability.starting => l10n.builtinEngineStarting,
    BuiltinEngineAvailability.running => l10n.builtinEngineRunning,
    BuiltinEngineAvailability.failed => l10n.builtinEngineFailed,
  };
}
