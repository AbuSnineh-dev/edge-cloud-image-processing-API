# Edge vs Cloud Flutter benchmark

Run the image-processing API in both environments using the [backend setup](../README.md#running-the-backend-locally). The Flutter app uses the same JPEG or PNG bytes in both requests and compares the results.

## Run the client

From this directory, with Flutter 3.50 or newer installed:

```sh
flutter pub get
flutter run -d chrome
```

For Android, connect a device or start an emulator, then run `flutter run -d <device-id>`. Find the device ID with `flutter devices`.

1. Enter both base URLs without the endpoint suffix. For Edge, use `http://localhost:3000` in a browser on the API computer, `http://10.0.2.2:3000` on the Android emulator, or the server's LAN IP and port on a phone connected to the same Wi-Fi network. For Cloud, use the deployed API's HTTPS URL.
2. Use **Check Edge health** and **Check Cloud health** to call `GET /health` before the benchmark.
3. Select a JPEG or PNG up to 10 MiB, choose the trials per server, and select **Compare Edge and Cloud**.
4. Expand **Edge trials** or **Cloud trials** for individual results, error details, and the latest successful grayscale preview.

You can prefill the editable addresses with `--dart-define=EDGE_BASE_URL=http://localhost:3000` and `--dart-define=CLOUD_BASE_URL=https://your-api.example`. The backend exposes `X-Processing-Time-Ms` through CORS so Chrome can read it. Use HTTPS endpoints if the web client is hosted over HTTPS. Android debug builds allow HTTP for local Edge testing.

## How measurements work

The client sends a fresh multipart body with the file field `image` for every `POST /process-image` and reads each response with Dio's `ResponseType.bytes`. It runs one request at a time and alternates which server goes first. Each run starts a new comparison using the selected image and both URLs.

| Metric | Measurement |
| --- | --- |
| Upload size | Multipart request-body bytes, including boundaries and form headers. |
| Download size | Response-body bytes received for the trial. |
| Total data transferred | Upload and download body bytes added together. HTTP headers and transport overhead are excluded. |
| Total response time | Client stopwatch from sending the request until Dio returns the complete response or reports a failure. |
| Server processing time | Milliseconds from `X-Processing-Time-Ms`, when available. |
| Success rate | HTTP 200 responses with a PNG content type and signature, divided by all completed processing attempts per server. |

Comparison averages use successful trials with an available measurement. A dash marks an unavailable value. Failed trials show any observed byte counts and count toward success rate. Health checks are outside the benchmark. Keep the same image and network conditions when comparing runs.

Run `flutter analyze` and `flutter test` to check the client.
