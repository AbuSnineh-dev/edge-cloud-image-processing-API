import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

const maxImageBytes = 10 * 1024 * 1024;
const _pngSignature = [137, 80, 78, 71, 13, 10, 26, 10];

bool _startsWith(List<int> bytes, List<int> signature) =>
    bytes.length >= signature.length &&
    Iterable<int>.generate(signature.length)
        .every((index) => bytes[index] == signature[index]);

class BenchmarkImage {
  BenchmarkImage(this.name, this.bytes) : mimeType = _mimeType(bytes);

  final String name;
  final Uint8List bytes;
  final String mimeType;

  static String _mimeType(Uint8List bytes) {
    if (bytes.length > maxImageBytes) {
      throw const FormatException('Choose an image up to 10 MiB.');
    }
    if (_startsWith(bytes, _pngSignature)) return 'image/png';
    if (_startsWith(bytes, [255, 216, 255])) return 'image/jpeg';
    throw const FormatException('Choose a JPEG or PNG image.');
  }
}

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

class ImageTrial {
  const ImageTrial({
    required this.responseTime,
    this.uploadBytes,
    this.downloadBytes,
    this.processingMs,
    this.error,
  });

  final Duration responseTime;
  final int? uploadBytes;
  final int? downloadBytes;
  final double? processingMs;
  final String? error;

  bool get succeeded => error == null;

  int? get totalBytes => switch ((uploadBytes, downloadBytes)) {
    (final int upload, final int download) => upload + download,
    _ => null,
  };
}

class BenchmarkApi {
  BenchmarkApi()
    : _dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 15),
          sendTimeout: const Duration(seconds: 30),
          receiveTimeout: const Duration(seconds: 30),
        ),
      );

  final Dio _dio;

  void close() => _dio.close(force: true);

  Uri _endpoint(Uri base, String path) =>
      base.replace(path: '${base.path.replaceFirst(RegExp(r'/+$'), '')}/$path');

  Future<String> checkHealth(Uri base) async {
    try {
      final response = await _dio.getUri<Object?>(_endpoint(base, 'health'));
      final body = response.data;
      return body is Map && body['status'] == 'ok'
          ? 'Online'
          : 'Unexpected health response';
    } on DioException catch (error) {
      return _requestError(error);
    }
  }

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
    final stopwatch = Stopwatch()..start();
    try {
      final response = await _dio.postUri<List<int>>(
        _endpoint(base, 'process-image'),
        data: form,
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (status) => status != null,
        ),
        onSendProgress: (count, _) => sent = count,
        onReceiveProgress: (count, _) => received = count,
      );
      stopwatch.stop();

      final bytes = response.data ?? const <int>[];
      final status = response.statusCode;
      final contentType = response.headers.value('content-type');
      final isPng =
          contentType?.split(';').first.trim().toLowerCase() == 'image/png' &&
          _startsWith(bytes, _pngSignature);
      final succeeded = status == 200 && isPng;
      final rawTiming = response.headers.value('x-processing-time-ms');
      final timing = rawTiming == null ? null : double.tryParse(rawTiming);
      final serverMs = timing != null && timing.isFinite && timing >= 0
          ? timing
          : null;
      return (
        png: succeeded ? Uint8List.fromList(bytes) : null,
        trial: ImageTrial(
          uploadBytes: succeeded ? bodySize : sent,
          downloadBytes: bytes.length,
          responseTime: stopwatch.elapsed,
          processingMs: serverMs,
          error: succeeded
              ? null
              : status == 200
              ? 'The server returned an invalid PNG response.'
              : _httpError(status, bytes),
        ),
      );
    } on DioException catch (error) {
      stopwatch.stop();
      return (
        png: null,
        trial: ImageTrial(
          uploadBytes: sent,
          downloadBytes: received,
          responseTime: stopwatch.elapsed,
          error: _requestError(error),
        ),
      );
    }
  }

  String _httpError(int? status, List<int> bytes) {
    try {
      final body = jsonDecode(utf8.decode(bytes));
      if (body is Map && body['message'] is String) {
        return 'HTTP $status · ${body['message']}';
      }
    } on FormatException {
      // Proxies can return text or HTML instead of the API's JSON error.
    }
    return 'HTTP $status';
  }

  String _requestError(DioException error) => switch (error.type) {
    DioExceptionType.connectionTimeout ||
    DioExceptionType.sendTimeout ||
    DioExceptionType.receiveTimeout => 'Request timed out.',
    DioExceptionType.badResponse => 'HTTP ${error.response?.statusCode}',
    DioExceptionType.badCertificate => 'The server certificate is invalid.',
    _ => 'Could not reach the server. Check the URL and your connection.',
  };
}
