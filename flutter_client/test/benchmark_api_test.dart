import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:edge_cloud_benchmark/benchmark_api.dart';
import 'package:flutter_test/flutter_test.dart';

final _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQV'
  'R42mP8/x8AAwMCAO+jBN0AAAAASUVORK5CYII=',
);

void main() {
  test('uploads the same typed image in each fresh multipart body', () async {
    final receivedBodies = <List<int>>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      final response = request.response;
      if (request.method == 'GET' && request.uri.path == '/api/health') {
        response.headers.contentType = ContentType.json;
        response.write('{"status":"ok"}');
      } else if (request.method == 'POST' &&
          request.uri.path == '/api/process-image' &&
          request.headers.contentType?.mimeType == 'multipart/form-data') {
        final body = await request.fold(<int>[], (bytes, chunk) {
          bytes.addAll(chunk);
          return bytes;
        });
        receivedBodies.add(body);
        response.headers.contentType = ContentType('image', 'png');
        response.headers.set('X-Processing-Time-Ms', '2.75');
        response.add(_png);
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });

    final api = BenchmarkApi();
    addTearDown(api.close);
    final base = parseBaseUrl('http://127.0.0.1:${server.port}/api/')!;
    final image = BenchmarkImage('sample.png', _png);

    expect(await api.checkHealth(base), 'Online');
    final edge = await api.process(base, image);
    final cloud = await api.process(base, image);

    expect(receivedBodies, hasLength(2));
    for (final (index, result) in [edge, cloud].indexed) {
      final rawBody = latin1.decode(receivedBodies[index]);
      expect(rawBody, contains('name="image"; filename="sample.png"'));
      expect(rawBody.toLowerCase(), contains('content-type: image/png'));
      expect(rawBody, contains(latin1.decode(_png)));
      expect(result.png, _png);
      expect(result.trial.succeeded, isTrue);
      expect(result.trial.uploadBytes, receivedBodies[index].length);
      expect(result.trial.downloadBytes, _png.length);
      expect(
        result.trial.totalBytes,
        receivedBodies[index].length + _png.length,
      );
      expect(result.trial.processingMs, 2.75);
      expect(result.trial.responseTime, greaterThan(Duration.zero));
    }
  });

  test(
    'reports backend errors and preserves a missing timing header',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var requests = 0;
      server.listen((request) async {
        await request.drain<void>();
        final response = request.response;
        if (requests++ == 0) {
          response.statusCode = 400;
          response.headers.contentType = ContentType.json;
          response.write('{"message":"Invalid or corrupted image."}');
        } else {
          response.headers.contentType = ContentType('image', 'png');
          response.add(_png);
        }
        await response.close();
      });

      final api = BenchmarkApi();
      addTearDown(api.close);
      final base = Uri.parse('http://127.0.0.1:${server.port}');
      final image = BenchmarkImage(
        'sample.jpg',
        Uint8List.fromList([255, 216, 255]),
      );
      expect(image.mimeType, 'image/jpeg');

      final failure = await api.process(base, image);
      expect(failure.png, isNull);
      expect(failure.trial.succeeded, isFalse);
      expect(failure.trial.error, 'HTTP 400 · Invalid or corrupted image.');
      expect(failure.trial.downloadBytes, greaterThan(0));

      final success = await api.process(base, image);
      expect(success.trial.succeeded, isTrue);
      expect(success.trial.processingMs, isNull);
    },
  );
}
