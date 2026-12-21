import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform;
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import 'benchmark_api.dart';

void main() => runApp(const BenchmarkApp());

class BenchmarkApp extends StatelessWidget {
  const BenchmarkApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Edge vs Cloud',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xff155d62)),
    home: const BenchmarkScreen(),
  );
}

class _Target {
  _Target(this.label, String initialUrl)
    : url = TextEditingController(text: initialUrl);

  final String label;
  final TextEditingController url;
  final List<ImageTrial> trials = [];
  Uint8List? preview;
  String? health;
  String? resultUrl;

  void reset(Uri base) {
    trials.clear();
    preview = null;
    resultUrl = base.toString();
  }
}

class BenchmarkScreen extends StatefulWidget {
  const BenchmarkScreen({super.key});

  @override
  State<BenchmarkScreen> createState() => _BenchmarkScreenState();
}

class _BenchmarkScreenState extends State<BenchmarkScreen> {
  final _api = BenchmarkApi();
  final _picker = ImagePicker();
  final _form = GlobalKey<FormState>();
  final _edge = _Target('Edge', const String.fromEnvironment('EDGE_BASE_URL'));
  final _cloud = _Target(
    'Cloud',
    const String.fromEnvironment(
      'CLOUD_BASE_URL',
      defaultValue: 'https://edge-cloud-image-processing-api.onrender.com',
    ),
  );
  BenchmarkImage? _image;
  String? _imageError;
  String? _resultImageName;
  bool _picking = false;
  bool _running = false;
  _Target? _checking;
  int _rounds = 3;

  bool get _busy => _picking || _running || _checking != null;

  @override
  void initState() {
    super.initState();
    // Android can recreate the activity while the system picker is open.
    _restoreAndroidSelection();
  }

  Future<void> _restoreAndroidSelection() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    setState(() => _picking = true);
    try {
      final response = await _picker.retrieveLostData();
      final files = response.files;
      if (files != null && files.isNotEmpty) {
        await _loadImage(files.first);
      } else if (response.exception != null && mounted) {
        setState(() => _imageError = 'Could not recover the selected image.');
      }
    } on Exception {
      if (mounted) {
        setState(() => _imageError = 'Could not recover the selected image.');
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  @override
  void dispose() {
    _api.close();
    _edge.url.dispose();
    _cloud.url.dispose();
    super.dispose();
  }

  Future<void> _loadImage(XFile file) async {
    if (await file.length() > maxImageBytes) {
      throw const FormatException('Choose an image up to 10 MiB.');
    }
    final image = BenchmarkImage(file.name, await file.readAsBytes());
    if (!mounted) return;
    setState(() => _image = image);
  }

  Future<void> _pickImage() async {
    setState(() {
      _picking = true;
      _imageError = null;
    });
    try {
      final file = await _picker.pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (file != null) await _loadImage(file);
    } on FormatException catch (error) {
      if (mounted) setState(() => _imageError = error.message);
    } on Exception {
      if (mounted) setState(() => _imageError = 'Could not open the image.');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _checkHealth(_Target target) async {
    final uri = parseBaseUrl(target.url.text);
    if (uri == null) {
      setState(() => target.health = 'Enter a valid HTTP or HTTPS URL.');
      return;
    }
    setState(() => _checking = target);
    final health = await _api.checkHealth(uri);
    if (!mounted) return;
    setState(() {
      _checking = null;
      target.health = health;
    });
  }

  Future<void> _run() async {
    if (!_form.currentState!.validate()) return;
    final image = _image;
    if (image == null) return;
    final edgeUrl = parseBaseUrl(_edge.url.text)!;
    final cloudUrl = parseBaseUrl(_cloud.url.text)!;
    final rounds = _rounds;
    setState(() {
      _running = true;
      _resultImageName = image.name;
      _edge.reset(edgeUrl);
      _cloud.reset(cloudUrl);
    });

    try {
      for (var round = 0; round < rounds && mounted; round++) {
        // Alternate which target goes first, with one request in flight.
        if (round.isEven) {
          await _tryTarget(_edge, edgeUrl, image);
          if (mounted) await _tryTarget(_cloud, cloudUrl, image);
        } else {
          await _tryTarget(_cloud, cloudUrl, image);
          if (mounted) await _tryTarget(_edge, edgeUrl, image);
        }
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _tryTarget(_Target target, Uri url, BenchmarkImage image) async {
    final result = await _api.process(url, image);
    if (!mounted) return;
    setState(() {
      target.trials.add(result.trial);
      final png = result.png;
      if (png != null) target.preview = png;
    });
  }

  Widget _targetInput(_Target target, String hint) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextFormField(
        controller: target.url,
        enabled: !_busy,
        decoration: InputDecoration(
          labelText: '${target.label} base URL',
          hintText: hint,
          border: const OutlineInputBorder(),
        ),
        keyboardType: TextInputType.url,
        autocorrect: false,
        validator: (value) => parseBaseUrl(value ?? '') == null
            ? 'Enter a valid HTTP or HTTPS URL.'
            : null,
        onChanged: (_) {
          if (target.health != null) setState(() => target.health = null);
        },
      ),
      Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        children: [
          TextButton(
            onPressed: _busy ? null : () => _checkHealth(target),
            child: Text('Check ${target.label} health'),
          ),
          if (_checking == target)
            const Text('Checking…')
          else if (target.health != null)
            Text(target.health!),
        ],
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final image = _image;
    return Scaffold(
      appBar: AppBar(title: const Text('Edge vs Cloud')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 860),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
              children: [
                Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _targetInput(_edge, 'http://192.168.1.10:3000'),
                      const SizedBox(height: 12),
                      _targetInput(_cloud, 'https://your-cloud-api.example'),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          OutlinedButton.icon(
                            onPressed: _busy ? null : _pickImage,
                            icon: const Icon(Icons.image_outlined),
                            label: const Text('Choose JPEG or PNG'),
                          ),
                          SizedBox(
                            width: 184,
                            child: DropdownButtonFormField<int>(
                              initialValue: _rounds,
                              decoration: const InputDecoration(
                                labelText: 'Trials per server',
                                border: OutlineInputBorder(),
                              ),
                              items: [
                                for (final count in [1, 3, 5, 10])
                                  DropdownMenuItem(
                                    value: count,
                                    child: Text('$count'),
                                  ),
                              ],
                              onChanged: _busy
                                  ? null
                                  : (value) => setState(() => _rounds = value!),
                            ),
                          ),
                        ],
                      ),
                      if (image != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Text(
                            '${image.name} · ${image.bytes.length} B',
                          ),
                        ),
                      if (_imageError != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            _imageError!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _busy || image == null ? null : _run,
                        icon: const Icon(Icons.play_arrow),
                        label: const Text('Compare Edge and Cloud'),
                      ),
                    ],
                  ),
                ),
                if (_running)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 16),
                    child: LinearProgressIndicator(
                      value:
                          (_edge.trials.length + _cloud.trials.length) /
                          (_rounds * 2),
                      semanticsLabel: 'Trials completed',
                    ),
                  ),
                if (_resultImageName != null) ...[
                  const SizedBox(height: 18),
                  Text(
                    'Results',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  Text(
                    '$_resultImageName · Averages are for successful trials.',
                  ),
                  _comparisonTable(),
                  _targetResults(_edge),
                  _targetResults(_cloud),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _comparisonTable() => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: DataTable(
      horizontalMargin: 12,
      columnSpacing: 24,
      columns: const [
        DataColumn(label: Text('Metric')),
        DataColumn(label: Text('Edge'), numeric: true),
        DataColumn(label: Text('Cloud'), numeric: true),
      ],
      rows: [
        for (final metric in _metrics)
          DataRow(
            cells: [
              DataCell(Text(metric.label)),
              DataCell(Text(_average(_edge, metric))),
              DataCell(Text(_average(_cloud, metric))),
            ],
          ),
        DataRow(
          cells: [
            const DataCell(Text('Success rate')),
            DataCell(Text(_successRate(_edge))),
            DataCell(Text(_successRate(_cloud))),
          ],
        ),
      ],
    ),
  );

  Widget _targetResults(_Target target) {
    final preview = target.preview;
    return Card(
      child: ExpansionTile(
        title: Text('${target.label} trials'),
        subtitle: Text(target.resultUrl!),
        children: [
          if (preview != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Image.memory(
                preview,
                cacheWidth: 640,
                height: 160,
                fit: BoxFit.contain,
                semanticLabel: 'Latest grayscale PNG from ${target.label}',
                errorBuilder: (_, _, _) => const Text('Preview unavailable'),
              ),
            ),
          for (final (index, trial) in target.trials.indexed)
            ListTile(
              title: Text('Trial ${index + 1} · ${trial.error ?? 'Success'}'),
              subtitle: Text(
                _metrics
                    .map((metric) {
                      final value = metric.read(trial);
                      return '${metric.label}  ${_format(value, metric.unit)}';
                    })
                    .join('\n'),
              ),
            ),
        ],
      ),
    );
  }
}

typedef _Metric = ({String label, String unit, num? Function(ImageTrial) read});

final List<_Metric> _metrics = [
  (label: 'Upload size', unit: 'B', read: (trial) => trial.uploadBytes),
  (label: 'Upload throughput', unit: 'Mbps', read: (trial) => trial.uploadMbps),
  (label: 'Download size', unit: 'B', read: (trial) => trial.downloadBytes),
  (
    label: 'Download throughput',
    unit: 'Mbps',
    read: (trial) => trial.downloadMbps,
  ),
  (
    label: 'Total data transferred',
    unit: 'B',
    read: (trial) => trial.totalBytes,
  ),
  (
    label: 'Total response time',
    unit: 'ms',
    read: (trial) => trial.responseTime.inMicroseconds / 1000,
  ),
  (
    label: 'Server processing time',
    unit: 'ms',
    read: (trial) => trial.processingMs,
  ),
];

String _format(num? value, String unit) {
  if (value == null) return '—';
  final digits = value is int ? 0 : 2;
  return '${value.toStringAsFixed(digits)} $unit';
}

String _average(_Target target, _Metric metric) {
  final samples = target.trials
      .where((trial) => trial.succeeded)
      .map(metric.read)
      .nonNulls;
  if (samples.isEmpty) return '—';
  final total = samples.reduce((a, b) => a + b);
  return _format(total / samples.length, metric.unit);
}

String _successRate(_Target target) {
  if (target.trials.isEmpty) return '—';
  final passed = target.trials.where((trial) => trial.succeeded).length;
  final rate = 100 * passed / target.trials.length;
  return '${rate.toStringAsFixed(1)}% ($passed/${target.trials.length})';
}
