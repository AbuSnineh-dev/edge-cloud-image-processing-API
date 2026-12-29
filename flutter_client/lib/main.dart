import 'package:flutter/foundation.dart'
    show kIsWeb, defaultTargetPlatform;
import 'package:flutter/services.dart';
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
        theme: ThemeData(
          colorSchemeSeed: const Color(0xff155d62),
          useMaterial3: true,
        ),
        home: const BenchmarkScreen(),
      );
}

enum TestScenario {
  basic,
  numberOfClients,
  imageSize,
  failure,
}

extension ScenarioInfo on TestScenario {
  String get title {
    switch (this) {
      case TestScenario.basic:
        return 'B - Basic Comparison';
      case TestScenario.numberOfClients:
        return 'N - Number of Clients';
      case TestScenario.imageSize:
        return 'S - Image Size';
      case TestScenario.failure:
        return 'F - Failure Test';
    }
  }

  String get description {
    switch (this) {
      case TestScenario.basic:
        return 'Compare Edge and Cloud using one image.';
      case TestScenario.numberOfClients:
        return 'Simulate multiple concurrent clients.';
      case TestScenario.imageSize:
        return 'Compare processing with different image sizes.';
      case TestScenario.failure:
        return 'Test Edge and Cloud during WAN interruption.';
    }
  }
}

class _Target {
  _Target(this.label, String initialUrl)
      : url = TextEditingController(text: initialUrl);

  final String label;
  final TextEditingController url;

  final List<ImageTrial> trials = [];
  final List<String> trialLabels = [];

  Uint8List? preview;
  String? health;
  String? resultUrl;

  void reset(Uri base) {
    trials.clear();
    trialLabels.clear();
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

  final _edge = _Target(
    'Edge',
    const String.fromEnvironment('EDGE_BASE_URL'),
  );

  final _cloud = _Target(
    'Cloud',
    const String.fromEnvironment(
      'CLOUD_BASE_URL',
      defaultValue:
          'https://edge-cloud-image-processing-api.onrender.com',
    ),
  );

  BenchmarkImage? _image;

  List<BenchmarkImage> _sizeImages = [];

  String? _imageError;
  String? _resultImageName;

  bool _picking = false;
  bool _running = false;

  _Target? _checking;

  int _rounds = 3;
  int _virtualClients = 5;

  TestScenario _scenario = TestScenario.basic;

  bool get _busy => _picking || _running || _checking != null;

  @override
  void initState() {
    super.initState();
    _restoreAndroidSelection();
  }

  @override
  void dispose() {
    _api.close();
    _edge.url.dispose();
    _cloud.url.dispose();
    super.dispose();
  }

  Future<void> _restoreAndroidSelection() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    setState(() => _picking = true);

    try {
      final response = await _picker.retrieveLostData();

      if (response.files != null && response.files!.isNotEmpty) {
        await _loadImage(response.files!.first);
      } else if (response.exception != null && mounted) {
        setState(() {
          _imageError = 'Could not recover the selected image.';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _imageError = 'Could not recover the selected image.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  Future<BenchmarkImage> _createImage(XFile file) async {
    if (await file.length() > maxImageBytes) {
      throw const FormatException(
        'Choose an image up to 10 MiB.',
      );
    }

    return BenchmarkImage(
      file.name,
      await file.readAsBytes(),
    );
  }

  Future<void> _loadImage(XFile file) async {
    try {
      final image = await _createImage(file);

      if (!mounted) return;

      setState(() {
        _image = image;
        _imageError = null;
      });
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _imageError = error.message);
      }
    }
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

      if (file != null) {
        await _loadImage(file);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _imageError = 'Could not open the image.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
  }

  Future<void> _pickSizeImages() async {
    setState(() {
      _picking = true;
      _imageError = null;
    });

    try {
      final files = await _picker.pickMultiImage(
        requestFullMetadata: false,
      );

      if (files.isEmpty) return;

      if (files.length != 3) {
        _showMessage('Please select exactly 3 images.');
        return;
      }

      final images = <BenchmarkImage>[];

      for (final file in files) {
        images.add(await _createImage(file));
      }

      images.sort(
        (a, b) => a.bytes.length.compareTo(b.bytes.length),
      );

      if (!mounted) return;

      setState(() {
        _sizeImages = images;
        _imageError = null;
      });
    } on FormatException catch (error) {
      if (mounted) {
        setState(() => _imageError = error.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _imageError = 'Could not load selected images.';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _picking = false);
      }
    }
  }

  Future<void> _checkHealth(_Target target) async {
    final uri = parseBaseUrl(target.url.text);

    if (uri == null) {
      setState(() {
        target.health = 'Enter a valid HTTP or HTTPS URL.';
      });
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

  Future<void> _tryTarget(
    _Target target,
    Uri url,
    BenchmarkImage image,
    String label,
  ) async {
    final result = await _api.process(url, image);

    if (!mounted) return;

    setState(() {
      target.trials.add(result.trial);
      target.trialLabels.add(label);

      if (result.png != null) {
        target.preview = result.png;
      }
    });
  }

  Future<void> _runBasic(
    Uri edgeUrl,
    Uri cloudUrl,
    BenchmarkImage image,
  ) async {
    for (var i = 0; i < _rounds && mounted; i++) {
      if (i.isEven) {
        await _tryTarget(
          _edge,
          edgeUrl,
          image,
          'Trial ${i + 1}',
        );

        await _tryTarget(
          _cloud,
          cloudUrl,
          image,
          'Trial ${i + 1}',
        );
      } else {
        await _tryTarget(
          _cloud,
          cloudUrl,
          image,
          'Trial ${i + 1}',
        );

        await _tryTarget(
          _edge,
          edgeUrl,
          image,
          'Trial ${i + 1}',
        );
      }
    }
  }

  Future<void> _runVirtualClients(
    Uri edgeUrl,
    Uri cloudUrl,
    BenchmarkImage image,
  ) async {
    final clients = _virtualClients;

    final edgeRequests = List.generate(
      clients,
      (index) => _tryTarget(
        _edge,
        edgeUrl,
        image,
        'Client ${index + 1}',
      ),
    );

    await Future.wait(edgeRequests);

    if (!mounted) return;

    final cloudRequests = List.generate(
      clients,
      (index) => _tryTarget(
        _cloud,
        cloudUrl,
        image,
        'Client ${index + 1}',
      ),
    );

    await Future.wait(cloudRequests);
  }

  Future<void> _runImageSize(
    Uri edgeUrl,
    Uri cloudUrl,
  ) async {
    for (var imageIndex = 0;
        imageIndex < _sizeImages.length && mounted;
        imageIndex++) {
      final image = _sizeImages[imageIndex];

      for (var round = 0; round < _rounds && mounted; round++) {
        final label =
            'Image ${imageIndex + 1} · ${image.bytes.length} B · Trial ${round + 1}';

        if (round.isEven) {
          await _tryTarget(
            _edge,
            edgeUrl,
            image,
            label,
          );

          await _tryTarget(
            _cloud,
            cloudUrl,
            image,
            label,
          );
        } else {
          await _tryTarget(
            _cloud,
            cloudUrl,
            image,
            label,
          );

          await _tryTarget(
            _edge,
            edgeUrl,
            image,
            label,
          );
        }
      }
    }
  }

  Future<void> _runFailure(
    Uri edgeUrl,
    Uri cloudUrl,
    BenchmarkImage image,
  ) async {
    await _runBasic(
      edgeUrl,
      cloudUrl,
      image,
    );
  }

  Future<void> _run() async {
    if (!_form.currentState!.validate()) return;

    if (_scenario == TestScenario.imageSize) {
      if (_sizeImages.length != 3) {
        _showMessage(
          'Select 3 images before running Image Size test.',
        );
        return;
      }
    } else {
      if (_image == null) {
        _showMessage('Please select an image first.');
        return;
      }
    }

    final edgeUrl = parseBaseUrl(_edge.url.text)!;
    final cloudUrl = parseBaseUrl(_cloud.url.text)!;

    setState(() {
      _running = true;

      _resultImageName = _scenario.title;

      _edge.reset(edgeUrl);
      _cloud.reset(cloudUrl);
    });

    try {
      switch (_scenario) {
        case TestScenario.basic:
          await _runBasic(
            edgeUrl,
            cloudUrl,
            _image!,
          );

        case TestScenario.numberOfClients:
          await _runVirtualClients(
            edgeUrl,
            cloudUrl,
            _image!,
          );

        case TestScenario.imageSize:
          await _runImageSize(
            edgeUrl,
            cloudUrl,
          );

        case TestScenario.failure:
          await _runFailure(
            edgeUrl,
            cloudUrl,
            _image!,
          );
      }
    } catch (error) {
      _showMessage('Test failed: $error');
    } finally {
      if (mounted) {
        setState(() => _running = false);
      }
    }
  }

  Widget _targetInput(
    _Target target,
    String hint,
  ) {
    return Column(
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
          validator: (value) =>
              parseBaseUrl(value ?? '') == null
                  ? 'Enter a valid HTTP or HTTPS URL.'
                  : null,
          onChanged: (_) {
            if (target.health != null) {
              setState(() => target.health = null);
            }
          },
        ),
        Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          children: [
            TextButton(
              onPressed:
                  _busy ? null : () => _checkHealth(target),
              child: Text('Check ${target.label} health'),
            ),
            if (_checking == target)
              const Text('Checking...')
            else if (target.health != null)
              Text(target.health!),
          ],
        ),
      ],
    );
  }

  Widget _scenarioSelector() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Test Scenario',
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<TestScenario>(
              initialValue: _scenario,
              decoration: const InputDecoration(
                labelText: 'Select scenario',
                border: OutlineInputBorder(),
              ),
              items: TestScenario.values.map((scenario) {
                return DropdownMenuItem(
                  value: scenario,
                  child: Text(scenario.title),
                );
              }).toList(),
              onChanged: _busy
                  ? null
                  : (value) {
                      if (value == null) return;

                      setState(() {
                        _scenario = value;
                      });
                    },
            ),
            const SizedBox(height: 12),
            Text(_scenario.description),
          ],
        ),
      ),
    );
  }

  Widget _scenarioSettings() {
    switch (_scenario) {
      case TestScenario.basic:
        return _roundsSelector();

      case TestScenario.numberOfClients:
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Virtual Clients',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  initialValue: _virtualClients,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    labelText: 'Number of clients',
                  ),
                  items: [1, 5, 10].map((count) {
                    return DropdownMenuItem(
                      value: count,
                      child: Text('$count clients'),
                    );
                  }).toList(),
                  onChanged: _busy
                      ? null
                      : (value) {
                          if (value != null) {
                            setState(() {
                              _virtualClients = value;
                            });
                          }
                        },
                ),
                const SizedBox(height: 8),
                const Text(
                  'Requests are sent concurrently from this application. '
                  'They do not represent separate physical devices.',
                ),
              ],
            ),
          ),
        );

      case TestScenario.imageSize:
        return _imageSizeSelector();

      case TestScenario.failure:
        return Card(
          color: Theme.of(context).colorScheme.errorContainer,
          child: const Padding(
            padding: EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Failure Test Instructions',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                SizedBox(height: 8),
                Text(
                  '1. Keep the phone and Edge server connected to the same Wi-Fi.\n'
                  '2. Disconnect the external WAN/Internet connection.\n'
                  '3. Run the test.\n'
                  '4. Edge should remain reachable locally, while Cloud may fail.\n'
                  '5. Restore Internet and repeat the test.',
                ),
              ],
            ),
          ),
        );
    }
  }

  Widget _roundsSelector() {
    return SizedBox(
      width: 220,
      child: DropdownButtonFormField<int>(
        initialValue: _rounds,
        decoration: const InputDecoration(
          labelText: 'Trials per server',
          border: OutlineInputBorder(),
        ),
        items: [1, 3, 5, 10].map((count) {
          return DropdownMenuItem(
            value: count,
            child: Text('$count'),
          );
        }).toList(),
        onChanged: _busy
            ? null
            : (value) {
                if (value != null) {
                  setState(() => _rounds = value);
                }
              },
      ),
    );
  }

  Widget _imageSizeSelector() {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Image Size Test',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            const Text(
              'Select 3 images close to these target sizes:\n'
              '• 100 KiB\n'
              '• 1 MiB\n'
              '• 5 MiB',
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickSizeImages,
              icon: const Icon(Icons.photo_library_outlined),
              label: const Text('Choose 3 test images'),
            ),
            for (var i = 0; i < _sizeImages.length; i++)
              ListTile(
                leading: const Icon(Icons.image),
                title: Text('Image ${i + 1}'),
                subtitle: Text(
                  '${_sizeImages[i].name} · '
                  '${_sizeImages[i].bytes.length} bytes',
                ),
              ),
            _roundsSelector(),
          ],
        ),
      ),
    );
  }

  Widget _imagePickerSection() {
    if (_scenario == TestScenario.imageSize) {
      return const SizedBox.shrink();
    }

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickImage,
              icon: const Icon(Icons.image_outlined),
              label: const Text('Choose JPEG or PNG'),
            ),
            if (_image != null) ...[
              const SizedBox(height: 12),
              Text(
                '${_image!.name} · ${_image!.bytes.length} bytes',
              ),
            ],
            if (_imageError != null) ...[
              const SizedBox(height: 8),
              Text(
                _imageError!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _comparisonTable() {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: DataTable(
        horizontalMargin: 12,
        columnSpacing: 24,
        columns: const [
          DataColumn(label: Text('Metric')),
          DataColumn(label: Text('Edge')),
          DataColumn(label: Text('Cloud')),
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
  }

  Widget _targetResults(_Target target) {
    return Card(
      child: ExpansionTile(
        title: Text('${target.label} Results'),
        subtitle: Text(target.resultUrl ?? ''),
        children: [
          if (target.preview != null)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Image.memory(
                target.preview!,
                cacheWidth: 640,
                height: 160,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) =>
                    const Text('Preview unavailable'),
              ),
            ),
          for (var i = 0; i < target.trials.length; i++)
            ListTile(
              title: Text(
                '${target.trialLabels[i]} · '
                '${target.trials[i].error ?? 'Success'}',
              ),
              subtitle: Text(
                _metrics.map((metric) {
                  final value = metric.read(target.trials[i]);
                  return '${metric.label}: '
                      '${_format(value, metric.unit)}';
                }).join('\n'),
              ),
            ),
        ],
      ),
    );
  }

  String _createCsv() {
    final buffer = StringBuffer();

    buffer.writeln(
      'Scenario,Target,Trial,Status,'
      'Upload Bytes,Upload Mbps,Download Bytes,'
      'Download Mbps,Total Bytes,Response Time ms,'
      'Server Processing ms,Error',
    );

    void addTarget(_Target target) {
      for (var i = 0; i < target.trials.length; i++) {
        final trial = target.trials[i];

        final values = [
          _scenario.name,
          target.label,
          target.trialLabels[i],
          trial.succeeded ? 'Success' : 'Failed',
          trial.uploadBytes ?? '',
          trial.uploadMbps ?? '',
          trial.downloadBytes ?? '',
          trial.downloadMbps ?? '',
          trial.totalBytes ?? '',
          trial.responseTime.inMicroseconds / 1000,
          trial.processingMs ?? '',
          trial.error ?? '',
        ];

        buffer.writeln(
          values.map(_csvEscape).join(','),
        );
      }
    }

    addTarget(_edge);
    addTarget(_cloud);

    return buffer.toString();
  }

  String _csvEscape(Object value) {
    final text = value.toString();
    return '"${text.replaceAll('"', '""')}"';
  }

  Future<void> _copyCsv() async {
    if (_edge.trials.isEmpty && _cloud.trials.isEmpty) {
      _showMessage('No results to export.');
      return;
    }

    await Clipboard.setData(
      ClipboardData(text: _createCsv()),
    );

    _showMessage('CSV results copied to clipboard.');
  }

  Widget _resultsSection() {
    if (_resultImageName == null) {
      return const SizedBox.shrink();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Text(
          'Results',
          style: Theme.of(context).textTheme.headlineSmall,
        ),
        Text(_resultImageName!),
        const SizedBox(height: 12),
        _comparisonTable(),
        const SizedBox(height: 12),
        FilledButton.icon(
          onPressed: _copyCsv,
          icon: const Icon(Icons.copy),
          label: const Text('Copy CSV Results'),
        ),
        const SizedBox(height: 12),
        _targetResults(_edge),
        _targetResults(_cloud),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasImage = _scenario == TestScenario.imageSize
        ? _sizeImages.length == 3
        : _image != null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Edge vs Cloud Benchmark'),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Form(
  key: _form,
  child: ListView(
    padding: const EdgeInsets.all(20),
    children: [
                _scenarioSelector(),

                const SizedBox(height: 12),

                _targetInput(
                  _edge,
                  'http://192.168.1.10:3000',
                ),

                const SizedBox(height: 12),

                _targetInput(
                  _cloud,
                  'https://your-cloud-api.example',
                ),

                const SizedBox(height: 16),

                _scenarioSettings(),

                const SizedBox(height: 12),

                _imagePickerSection(),

                const SizedBox(height: 12),

                FilledButton.icon(
                  onPressed: _busy || !hasImage ? null : _run,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Run Benchmark'),
                ),

                if (_running) ...[
                  const SizedBox(height: 16),
                  const LinearProgressIndicator(),
                  const SizedBox(height: 8),
                  const Text(
                    'Running benchmark tests...',
                    textAlign: TextAlign.center,
                  ),
                ],

                _resultsSection(),
              ],
            )),
          ),
        ),
      ),
    );
  }
}

typedef _Metric = ({
  String label,
  String unit,
  num? Function(ImageTrial) read,
});

final List<_Metric> _metrics = [
  (
    label: 'Upload size',
    unit: 'B',
    read: (trial) => trial.uploadBytes,
  ),
  (
    label: 'Upload throughput',
    unit: 'Mbps',
    read: (trial) => trial.uploadMbps,
  ),
  (
    label: 'Download size',
    unit: 'B',
    read: (trial) => trial.downloadBytes,
  ),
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
    read: (trial) =>
        trial.responseTime.inMicroseconds / 1000,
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

  return _format(
    total / samples.length,
    metric.unit,
  );
}

String _successRate(_Target target) {
  if (target.trials.isEmpty) return '—';

  final passed =
      target.trials.where((trial) => trial.succeeded).length;

  final rate = 100 * passed / target.trials.length;

  return '${rate.toStringAsFixed(1)}% '
      '($passed/${target.trials.length})';
}