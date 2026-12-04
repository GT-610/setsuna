/// Availability of the built-in aria2 engine, separate from the RPC connection
/// status of any local or remote instance.
enum BuiltinEngineAvailability {
  /// The engine is not currently available (stopped or missing prerequisites).
  unavailable,
  starting,
  running,
  failed,
}
