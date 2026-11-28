import 'dart:convert';

/// Raised for anything the engine refused, or that stopped us reaching it.
///
/// The UI needs more than a status code: zyn-api separates *retryable* states
/// (a free-model quota cooldown, a flagged egress IP) from *configuration*
/// states (a wrong local API key), and says so through `error.code`. Carrying
/// the parsed details lets the transcript explain what to do instead of showing
/// a raw HTTP error.
class ZynApiException implements Exception {
  const ZynApiException({
    required this.message,
    this.statusCode,
    this.code,
    this.type,
    this.retryAfterSeconds,
    this.endpoint,
    this.isConnectionFailure = false,
    this.isTimeout = false,
  });

  /// Message from the engine, or a locally generated description.
  final String message;

  /// HTTP status; null when no response was received at all.
  final int? statusCode;

  /// zyn-api error code, e.g. `quota_exhausted`, `invalid_api_key`.
  final String? code;

  /// zyn-api error type, e.g. `rate_limit_error`.
  final String? type;

  /// Value of the `Retry-After` header, when the engine sent one.
  final int? retryAfterSeconds;

  /// Base URL the request was aimed at, for connection failures.
  final String? endpoint;

  final bool isConnectionFailure;
  final bool isTimeout;

  /// Wrong or missing local API key — a Settings problem, not a retry.
  ///
  /// Deliberately excludes [isUpstreamAuth]: an upstream 401 is relayed with
  /// `upstream_error`, and telling the user to paste a local key for a failure
  /// that happened on OpenCode's side sends them looking in the wrong place.
  bool get isAuthFailure =>
      (statusCode == 401 || code == 'invalid_api_key') && !isUpstreamAuth;

  /// The OpenCode upstream itself refused the request (401 relayed as
  /// `upstream_error`) — a fingerprint/endpoint problem, not a local key.
  bool get isUpstreamAuth =>
      code == 'upstream_error' && statusCode == 401;

  /// A free-model budget was exhausted.
  bool get isQuota => code == 'quota_exhausted' || code == 'rate_limit_exceeded';

  /// The engine's egress IP was flagged upstream.
  bool get isEgressBlocked => code == 'egress_ip_flagged';

  /// The requested model is disabled or unknown.
  bool get isModelProblem => code == 'model_disabled' || code == 'model_not_found';

  /// Worth retrying (possibly with another model) rather than fixing config.
  bool get isRetryable =>
      isQuota || isEgressBlocked || statusCode == 429 || statusCode == 503;

  /// Parses `{error:{message,type,code}}` from a failed response body.
  factory ZynApiException.fromBody(
    int statusCode,
    String body, {
    Map<String, String>? headers,
    String? endpoint,
  }) {
    Map<String, dynamic>? error;
    try {
      final Object? decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded['error'] is Map<String, dynamic>) {
        error = decoded['error'] as Map<String, dynamic>;
      } else if (decoded is Map<String, dynamic>) {
        error = decoded;
      }
    } on FormatException {
      // A proxy or a crash can answer with HTML; fall back to a status summary.
    }

    return ZynApiException(
      message: error?['message'] is String && (error!['message'] as String).isNotEmpty
          ? error['message'] as String
          : _defaultMessage(statusCode),
      statusCode: statusCode,
      code: error?['code'] is String ? error!['code'] as String : null,
      type: error?['type'] is String ? error!['type'] as String : null,
      retryAfterSeconds: _retryAfter(headers),
      endpoint: endpoint,
    );
  }

  /// Parses an error object delivered as an SSE event on an open stream.
  factory ZynApiException.fromJson(Map<String, dynamic> error, {String? endpoint}) {
    return ZynApiException(
      message: error['message'] is String && (error['message'] as String).isNotEmpty
          ? error['message'] as String
          : 'The engine reported an error.',
      code: error['code'] is String ? error['code'] as String : null,
      type: error['type'] is String ? error['type'] as String : null,
      endpoint: endpoint,
    );
  }

  /// The request never reached the engine (DNS, refused, no route, TLS).
  factory ZynApiException.connection(Object error, {String? endpoint}) =>
      ZynApiException(
        message: error.toString(),
        endpoint: endpoint,
        isConnectionFailure: true,
      );

  factory ZynApiException.timeout(String endpoint, Duration limit) => ZynApiException(
        message: 'No answer within ${limit.inSeconds}s.',
        endpoint: endpoint,
        isConnectionFailure: true,
        isTimeout: true,
      );

  static String _defaultMessage(int statusCode) {
    switch (statusCode) {
      case 400:
        return 'The engine rejected the request.';
      case 401:
        return 'Missing or invalid API key.';
      case 403:
        return 'The engine refused the request.';
      case 404:
        return 'The endpoint was not found.';
      case 413:
        return 'The request body was too large.';
      case 429:
        return 'The engine is rate limiting this client.';
      case 503:
        return 'The engine is temporarily unavailable.';
      default:
        return 'The engine returned HTTP $statusCode.';
    }
  }

  static int? _retryAfter(Map<String, String>? headers) {
    if (headers == null) {
      return null;
    }
    for (final MapEntry<String, String> entry in headers.entries) {
      if (entry.key.toLowerCase() == 'retry-after') {
        return int.tryParse(entry.value.trim());
      }
    }
    return null;
  }

  /// One actionable sentence for the transcript.
  String get friendlyMessage {
    final int? retry = retryAfterSeconds;
    if (isUpstreamAuth) {
      return 'The OpenCode upstream refused the request'
          '${message.isEmpty ? '.' : ': $message'}';
    }
    if (isAuthFailure) {
      return 'The engine rejected the API key. The built-in engine mints its own '
          'key on launch — if this persists, restart it from Settings → Built-in '
          'engine.';
    }
    if (isEgressBlocked) {
      return 'The engine\'s outbound IP was flagged upstream'
          '${retry == null ? '' : ' (retry in ~${_humanDuration(retry)})'}. '
          'Try again, or rotate the egress relay in zyn-api.';
    }
    if (isQuota) {
      return 'Every free model is cooling down'
          '${retry == null ? '' : ' (retry in ~${_humanDuration(retry)})'}. '
          'Switch to another model, or wait for the cooldown to expire.';
    }
    if (isModelProblem) {
      return message;
    }
    if (isTimeout) {
      return 'The engine did not answer in time. Check that zyn-api is running '
          'and that the address in Settings points at it.';
    }
    if (isConnectionFailure) {
      return 'Could not reach the engine at ${endpoint ?? 'the configured address'}.\n'
          'Start zyn-api (Termux: `npm start`) and confirm the address in '
          'Settings → Zyn API engine.\n\n${message}';
    }
    return message;
  }

  static String _humanDuration(int seconds) {
    if (seconds < 60) {
      return '${seconds}s';
    }
    final int minutes = (seconds / 60).round();
    if (minutes < 60) {
      return '${minutes}m';
    }
    return '${(minutes / 60).round()}h';
  }

  @override
  String toString() => 'ZynApiException(${statusCode ?? '-'}'
      '${code == null ? '' : ' $code'}): $message';
}
