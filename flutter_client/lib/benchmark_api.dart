import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

const maxImageBytes = 10 * 1024 * 1024;

const _pngSignature = [
  137, 80, 78, 71, 13, 10, 26, 10
];

bool _startsWith(List<int> bytes, List<int> signature) =>
    bytes.length >= signature.length &&
    Iterable<int>.generate(signature.length)
        .every((index) => bytes[index] == signature[index]);

double? _toMbps(int? bytes, Duration? duration) {
  if (bytes == null ||
      duration == null ||
      duration.inMicroseconds <= 0) {
    return null;
  }

  return (bytes * 8) /
      (duration.inMicroseconds / 1000000) /
      1000000;
}

// ======================================================
// IMAGE MODEL
// ======================================================

class BenchmarkImage {
  BenchmarkImage(this.name, this.bytes)
      : mimeType = _mimeType(bytes);

  final String name;
  final Uint8List bytes;
  final String mimeType;

  static String _mimeType(Uint8List bytes) {
    if (bytes.length > maxImageBytes) {
      throw const FormatException(
        'Choose an image up to 10 MiB.',
      );
    }

    if (_startsWith(bytes, _pngSignature)) {
      return 'image/png';
    }

    if (_startsWith(bytes, [255, 216, 255])) {
      return 'image/jpeg';
    }

    throw const FormatException(
      'Choose a JPEG or PNG image.',
    );
  }
}

// ======================================================
// URL VALIDATION
// ======================================================

Uri? parseBaseUrl(String value) {
  final uri = Uri.tryParse(value.trim());

  if (uri == null ||
      !['http', 'https'].contains(uri.scheme) ||
      uri.host.isEmpty ||
      uri.userInfo.isNotEmpty ||
      uri.hasQuery ||
      uri.hasFragment) {
    return null;
  }

  return uri;
}

// ======================================================
// TRIAL RESULT MODEL
// ======================================================

class ImageTrial {
  const ImageTrial({
    required this.responseTime,
    this.uploadBytes,
    this.downloadBytes,
    this.processingMs,
    this.uploadMbps,
    this.downloadMbps,
    this.error,
  });

  final Duration responseTime;

  final int? uploadBytes;
  final int? downloadBytes;

  final double? processingMs;

  final double? uploadMbps;
  final double? downloadMbps;

  final String? error;

  bool get succeeded => error == null;

  int? get totalBytes => switch (
        (uploadBytes, downloadBytes)
      ) {
        (final int upload, final int download) =>
          upload + download,
        _ => null,
      };
}

// ======================================================
// BENCHMARK API
// ======================================================

class BenchmarkApi {
  BenchmarkApi()
      : _dio = Dio(
          BaseOptions(
            connectTimeout: const Duration(seconds: 15),
            sendTimeout: const Duration(seconds: 30),
            receiveTimeout: const Duration(seconds: 90),
          ),
        );

  final Dio _dio;

  void close() {
    _dio.close(force: true);
  }

  // ----------------------------------------------------
  // Build API Endpoint
  // ----------------------------------------------------

  Uri _endpoint(Uri base, String path) {
    return base.replace(
      path:
          '${base.path.replaceFirst(RegExp(r'/+$'), '')}/$path',
    );
  }

  // ----------------------------------------------------
  // HEALTH CHECK
  // GET /health
  // ----------------------------------------------------

  Future<String> checkHealth(Uri base) async {
    try {
      final response = await _dio.getUri<Object?>(
        _endpoint(base, 'health'),
      );

      final body = response.data;

      return body is Map && body['status'] == 'ok'
          ? 'Online'
          : 'Unexpected health response';
    } on DioException catch (error) {
      return _requestError(error);
    }
  }

  // ----------------------------------------------------
  // PROCESS IMAGE
  // POST /process-image
  // ----------------------------------------------------

  Future<({ImageTrial trial, Uint8List? png})> process(
    Uri base,
    BenchmarkImage image,
  ) async {
    final form = FormData.fromMap({
      'image': MultipartFile.fromBytes(
        image.bytes,
        filename: image.name,
        contentType: DioMediaType.parse(image.mimeType),
      ),
    });

    final bodySize = form.length;

    int? sent;
    int? received;

    final totalWatch = Stopwatch()..start();
    final uploadWatch = Stopwatch()..start();

    Stopwatch? downloadWatch;

    Duration? uploadDuration;
    Duration? downloadDuration;

    try {
      final response = await _dio.postUri<List<int>>(
        _endpoint(base, 'process-image'),
        data: form,
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (status) => status != null,
        ),

        // Upload Progress
        onSendProgress: (count, _) {
          sent = count;

          if (uploadDuration == null &&
              count >= bodySize) {
            uploadWatch.stop();
            uploadDuration = uploadWatch.elapsed;
          }
        },

        // Download Progress
        onReceiveProgress: (count, _) {
          received = count;

          downloadWatch ??= Stopwatch()..start();
        },
      );

      totalWatch.stop();

      if (uploadDuration == null) {
        uploadWatch.stop();
        uploadDuration = uploadWatch.elapsed;
      }

      if (downloadWatch != null) {
        downloadWatch!.stop();
        downloadDuration = downloadWatch!.elapsed;
      }

      final bytes = response.data ?? const <int>[];

      final status = response.statusCode;

      final contentType =
          response.headers.value('content-type');

      // Validate PNG Response
      final isPng =
          contentType
                  ?.split(';')
                  .first
                  .trim()
                  .toLowerCase() ==
              'image/png' &&
          _startsWith(bytes, _pngSignature);

      final succeeded = status == 200 && isPng;

      // Read Server Processing Time
      final rawTiming = response.headers.value(
        'x-processing-time-ms',
      );

      final timing = rawTiming == null
          ? null
          : double.tryParse(rawTiming);

      final serverMs =
          timing != null &&
                  timing.isFinite &&
                  timing >= 0
              ? timing
              : null;

      return (
        png: succeeded
            ? Uint8List.fromList(bytes)
            : null,

        trial: ImageTrial(
          uploadBytes: succeeded ? bodySize : sent,

          downloadBytes: bytes.length,

          responseTime: totalWatch.elapsed,

          processingMs: serverMs,

          uploadMbps: _toMbps(
            succeeded ? bodySize : sent,
            uploadDuration,
          ),

          downloadMbps: _toMbps(
            bytes.length,
            downloadDuration,
          ),

          error: succeeded
              ? null
              : status == 200
                  ? 'The server returned an invalid PNG response.'
                  : _httpError(status, bytes),
        ),
      );
    } on DioException catch (error) {
      totalWatch.stop();

      if (uploadDuration == null) {
        uploadWatch.stop();
        uploadDuration = uploadWatch.elapsed;
      }

      if (downloadWatch != null) {
        downloadWatch!.stop();
        downloadDuration = downloadWatch!.elapsed;
      }

      return (
        png: null,

        trial: ImageTrial(
          uploadBytes: sent,

          downloadBytes: received,

          responseTime: totalWatch.elapsed,

          uploadMbps: _toMbps(
            sent,
            uploadDuration,
          ),

          downloadMbps: _toMbps(
            received,
            downloadDuration,
          ),

          error: _requestError(error),
        ),
      );
    }
  }

  // ----------------------------------------------------
  // HTTP ERROR HANDLING
  // ----------------------------------------------------

  String _httpError(int? status, List<int> bytes) {
    try {
      final body = jsonDecode(utf8.decode(bytes));

      if (body is Map && body['message'] is String) {
        return 'HTTP $status · ${body['message']}';
      }
    } on FormatException {
      // Proxy may return HTML or plain text.
    }

    return 'HTTP $status';
  }

  // ----------------------------------------------------
  // NETWORK ERROR HANDLING
  // ----------------------------------------------------

  String _requestError(DioException error) {
    return switch (error.type) {
      DioExceptionType.connectionTimeout ||
      DioExceptionType.sendTimeout ||
      DioExceptionType.receiveTimeout =>
        'Request timed out.',

      DioExceptionType.badResponse =>
        'HTTP ${error.response?.statusCode}',

      DioExceptionType.badCertificate =>
        'The server certificate is invalid.',

      _ =>
        'Could not reach the server. Check the URL and your connection.',
    };
  }
}