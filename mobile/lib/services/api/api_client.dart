import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../../core/config/api_config.dart';
import 'api_exception.dart';
import 'token_storage.dart';

/// Centralized HTTP client handling base URL resolution, Bearer auth injection,
/// timeouts, JSON serialization, 401 session invalidation, and [ApiException] mapping.
class ApiClient {
  ApiClient({
    required this.config,
    required this.tokenStorage,
    http.Client? httpClient,
    this.onUnauthorized,
  }) : _httpClient = httpClient ?? http.Client();

  final ApiConfig config;
  final TokenStorage tokenStorage;
  final http.Client _httpClient;
  final VoidCallback? onUnauthorized;

  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
  }) {
    return _send(
      method: 'GET',
      path: path,
      queryParameters: queryParameters,
      authenticated: authenticated,
    );
  }

  Future<Map<String, dynamic>> post(
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
  }) {
    return _send(
      method: 'POST',
      path: path,
      body: body,
      queryParameters: queryParameters,
      authenticated: authenticated,
    );
  }

  Future<Map<String, dynamic>> patch(
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
  }) {
    return _send(
      method: 'PATCH',
      path: path,
      body: body,
      queryParameters: queryParameters,
      authenticated: authenticated,
    );
  }

  Future<Map<String, dynamic>> put(
    String path, {
    Object? body,
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
  }) {
    return _send(
      method: 'PUT',
      path: path,
      body: body,
      queryParameters: queryParameters,
      authenticated: authenticated,
    );
  }

  Future<Map<String, dynamic>> delete(
    String path, {
    Map<String, dynamic>? queryParameters,
    bool authenticated = true,
  }) {
    return _send(
      method: 'DELETE',
      path: path,
      queryParameters: queryParameters,
      authenticated: authenticated,
    );
  }

  void close() {
    _httpClient.close();
  }

  Future<Map<String, dynamic>> _send({
    required String method,
    required String path,
    required bool authenticated,
    Object? body,
    Map<String, dynamic>? queryParameters,
  }) async {
    final uri = config.buildUri(
      path,
      queryParameters: _normalizeQueryParams(queryParameters),
    );

    final headers = <String, String>{
      'Accept': 'application/json',
    };

    if (body != null) {
      headers['Content-Type'] = 'application/json';
    }

    if (authenticated) {
      final token = await tokenStorage.getToken();
      if (token != null && token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }

    final encodedBody = body != null ? jsonEncode(body) : null;

    final http.Response response;
    try {
      response = await _executeRequest(
        method: method,
        uri: uri,
        headers: headers,
        encodedBody: encodedBody,
      ).timeout(config.requestTimeout);
    } on TimeoutException {
      throw const ApiException(
        kind: ApiErrorKind.timeout,
        message: 'Request timed out while contacting the monitoring server.',
      );
    } on SocketException {
      throw const ApiException(
        kind: ApiErrorKind.network,
        message: 'Unable to reach the monitoring server. Check network connection.',
      );
    } on http.ClientException {
      throw const ApiException(
        kind: ApiErrorKind.network,
        message: 'Network error occurred while contacting the monitoring server.',
      );
    }

    final decoded = _decodeJsonMap(response.body, response.statusCode);

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (decoded['ok'] == false) {
        throw _buildHttpException(response.statusCode, decoded);
      }
      return decoded;
    }

    if (response.statusCode == 401 && authenticated) {
      await tokenStorage.clearToken();
      onUnauthorized?.call();
    }

    throw _buildHttpException(response.statusCode, decoded);
  }

  Future<http.Response> _executeRequest({
    required String method,
    required Uri uri,
    required Map<String, String> headers,
    String? encodedBody,
  }) {
    switch (method) {
      case 'GET':
        return _httpClient.get(uri, headers: headers);
      case 'POST':
        return _httpClient.post(uri, headers: headers, body: encodedBody);
      case 'PATCH':
        return _httpClient.patch(uri, headers: headers, body: encodedBody);
      case 'PUT':
        return _httpClient.put(uri, headers: headers, body: encodedBody);
      case 'DELETE':
        return _httpClient.delete(uri, headers: headers);
      default:
        throw ApiException(
          kind: ApiErrorKind.unexpected,
          message: 'Unsupported HTTP method: $method',
        );
    }
  }

  Map<String, String>? _normalizeQueryParams(Map<String, dynamic>? raw) {
    if (raw == null || raw.isEmpty) return null;
    final clean = <String, String>{};
    for (final entry in raw.entries) {
      if (entry.value == null) continue;
      final stringVal = entry.value.toString().trim();
      if (stringVal.isEmpty) continue;
      clean[entry.key] = stringVal;
    }
    return clean.isEmpty ? null : clean;
  }

  Map<String, dynamic> _decodeJsonMap(String rawBody, int statusCode) {
    if (rawBody.trim().isEmpty) {
      if (statusCode >= 200 && statusCode < 300) {
        return <String, dynamic>{};
      }
      throw ApiException.fromHttpStatus(statusCode: statusCode);
    }

    final dynamic decoded;
    try {
      decoded = jsonDecode(rawBody);
    } on FormatException {
      throw ApiException(
        kind: ApiErrorKind.malformedResponse,
        statusCode: statusCode,
        message: 'Received malformed JSON response from server.',
      );
    }

    if (decoded is! Map<String, dynamic>) {
      throw ApiException(
        kind: ApiErrorKind.malformedResponse,
        statusCode: statusCode,
        message: 'Unexpected response format from server.',
      );
    }

    return decoded;
  }

  ApiException _buildHttpException(
    int statusCode,
    Map<String, dynamic> payload,
  ) {
    final dynamic errorNode = payload['error'];
    if (errorNode is Map<String, dynamic>) {
      final rawDetails = errorNode['details'];
      final List<ApiFieldError> details = rawDetails is List
          ? rawDetails
              .whereType<Map<String, dynamic>>()
              .map(ApiFieldError.fromJson)
              .toList()
          : const [];

      return ApiException.fromHttpStatus(
        statusCode: statusCode,
        backendCode: errorNode['code']?.toString(),
        backendMessage: errorNode['message']?.toString(),
        details: details,
      );
    }

    return ApiException.fromHttpStatus(
      statusCode: statusCode,
      backendMessage: payload['message']?.toString(),
    );
  }
}
