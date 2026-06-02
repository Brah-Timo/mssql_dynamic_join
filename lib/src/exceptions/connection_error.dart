/// Thrown by [MssqlConnector] or [ConnectionPool] when the engine cannot
/// establish or maintain a connection to Microsoft SQL Server.
///
/// Common causes:
/// - Incorrect IP address, port, username, or password in the connection string.
/// - SQL Server is not running or not reachable from the host device.
/// - Firewall rules blocking TCP port 1433 (or the configured port).
/// - The [EngineConfig.connectionTimeout] elapsed before a connection could
///   be established.
base class ConnectionError implements Exception {
  /// Human-readable description of the failure.
  final String message;

  /// The underlying exception from the MSSQL driver, if available.
  final Object? cause;

  /// Stack trace from the original error, if captured.
  final StackTrace? stackTrace;

  /// Creates a [ConnectionError].
  const ConnectionError(
    this.message, {
    this.cause,
    this.stackTrace,
  });

  @override
  String toString() {
    final sb = StringBuffer('ConnectionError: $message');
    if (cause != null) sb.write('\n  Caused by: $cause');
    return sb.toString();
  }
}
