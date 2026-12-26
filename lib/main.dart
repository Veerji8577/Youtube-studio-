import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

const _apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://api.example.invalid',
);
const _storageChannel = MethodChannel('video_wallpaper/storage');

void main() {
  runApp(const ShortsDownloaderApp());
}

class ShortsDownloaderApp extends StatelessWidget {
  const ShortsDownloaderApp({super.key});

  @override
  Widget build(BuildContext context) {
    const ink = Color(0xFF182A24);
    return MaterialApp(
      title: 'Shorts Saver',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF167A59),
          surface: const Color(0xFFF6F8F5),
        ),
        scaffoldBackgroundColor: const Color(0xFFF6F8F5),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFFF6F8F5),
          foregroundColor: ink,
          elevation: 0,
          centerTitle: false,
        ),
        useMaterial3: true,
      ),
      home: const DownloaderPage(),
    );
  }
}

class DownloaderPage extends StatefulWidget {
  const DownloaderPage({super.key});

  @override
  State<DownloaderPage> createState() => _DownloaderPageState();
}

class _DownloaderPageState extends State<DownloaderPage> {
  final _urlController = TextEditingController();
  final _dio = Dio(
    BaseOptions(
      baseUrl: _apiBaseUrl,
      connectTimeout: const Duration(seconds: 20),
      receiveTimeout: const Duration(minutes: 5),
      sendTimeout: const Duration(seconds: 20),
    ),
  );

  bool _isDownloading = false;
  bool _isPreparing = false;
  double _progress = 0;
  String _speed = '0 B/s';
  String? _message;
  bool _messageIsError = false;

  @override
  void dispose() {
    _urlController.dispose();
    _dio.close();
    super.dispose();
  }

  Future<void> _download() async {
    final url = _urlController.text.trim();
    if (!_isShortsUrl(url)) {
      _showMessage(
        'Enter a valid YouTube Shorts link, such as youtube.com/shorts/VIDEO_ID.',
        isError: true,
      );
      return;
    }

    setState(() {
      _isDownloading = true;
      _isPreparing = true;
      _progress = 0;
      _speed = '0 B/s';
      _message = null;
    });

    Directory? tempDirectory;
    try {
      tempDirectory = await Directory.systemTemp.createTemp('shorts_');
      final file = File('${tempDirectory.path}/shorts.mp4');
      final stopwatch = Stopwatch()..start();
      var previousBytes = 0;
      var previousTimeMs = 0;
      await _dio.download(
        '/download',
        file.path,
        data: {'url': url},
        options: Options(method: 'POST'),
        onReceiveProgress: (received, total) {
          final nowMs = stopwatch.elapsedMilliseconds;
          final elapsedMs = math.max(1, nowMs - previousTimeMs);
          final bytesPerSecond =
              (received - previousBytes) * 1000 / elapsedMs;
          previousBytes = received;
          previousTimeMs = nowMs;
          if (!mounted) return;
          setState(() {
            _isPreparing = false;
            _progress = total > 0 ? received / total : 0;
            _speed = _formatSpeed(bytesPerSecond);
          });
        },
      );
      if (!await file.exists() || await file.length() == 0) {
        throw const FormatException('The server returned an empty video.');
      }
      final savedPath = await _storageChannel.invokeMethod<String>(
        'saveVideo',
        {
          'sourcePath': file.path,
          'fileName': 'shorts_${DateTime.now().millisecondsSinceEpoch}.mp4',
        },
      );
      _showMessage('Saved to ${savedPath ?? 'Downloads/VideoWallpaper'}');
    } on DioException catch (error) {
      _showMessage(_messageForDioError(error), isError: true);
    } on PlatformException catch (error) {
      _showMessage(error.message ?? 'Could not save the video to this device.', isError: true);
    } on FormatException catch (error) {
      _showMessage(error.message, isError: true);
    } catch (error) {
      _showMessage('Download failed: $error', isError: true);
    } finally {
      if (tempDirectory != null && await tempDirectory.exists()) {
        await tempDirectory.delete(recursive: true);
      }
      if (mounted) {
        setState(() {
          _isDownloading = false;
          _isPreparing = false;
        });
      }
    }
  }

  bool _isShortsUrl(String value) {
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !{'http', 'https'}.contains(uri.scheme.toLowerCase()) ||
        !{'youtube.com', 'www.youtube.com', 'm.youtube.com'}
            .contains(uri.host.toLowerCase())) {
      return false;
    }
    return RegExp(r'^/shorts/[A-Za-z0-9_-]{6,20}/?$')
        .hasMatch(uri.path);
  }

  String _messageForDioError(DioException error) {
    dynamic responseData = error.response?.data;
    if (responseData is List<int>) {
      try {
        responseData = utf8.decode(responseData, allowMalformed: true);
      } on FormatException {
        responseData = null;
      }
    }
    if (responseData is String) {
      try {
        responseData = jsonDecode(responseData);
      } on FormatException {
        responseData = null;
      }
    }
    if (responseData is Map && responseData['detail'] is String) {
      return responseData['detail'] as String;
    }
    if (error.type == DioExceptionType.connectionTimeout ||
        error.type == DioExceptionType.receiveTimeout ||
        error.type == DioExceptionType.connectionError) {
      return 'Could not reach the download server. Check your connection and try again.';
    }
    final status = error.response?.statusCode;
    if (status == 404) return 'This Short is unavailable or private.';
    if (status == 422) return 'The server rejected this link. Check that it is a Shorts URL.';
    if (status != null && status >= 500) {
      return 'The server could not download this video. It may be unavailable or the network failed.';
    }
    return 'Download failed. Please try again.';
  }

  String _formatSpeed(double bytesPerSecond) {
    if (!bytesPerSecond.isFinite || bytesPerSecond <= 0) return '0 B/s';
    const units = ['B/s', 'KB/s', 'MB/s'];
    var value = bytesPerSecond;
    var unitIndex = 0;
    while (value >= 1024 && unitIndex < units.length - 1) {
      value /= 1024;
      unitIndex++;
    }
    return '${value.toStringAsFixed(1)} ${units[unitIndex]}';
  }

  void _showMessage(String message, {bool isError = false}) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _messageIsError = isError;
    });
  }

  @override
  Widget build(BuildContext context) {
    final percent = (_progress * 100).clamp(0, 100).round();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Shorts Saver', style: TextStyle(fontWeight: FontWeight.w700)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFFE1F0E7),
                borderRadius: BorderRadius.circular(28),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.smartphone_rounded, size: 34, color: Color(0xFF167A59)),
                  SizedBox(height: 18),
                  Text(
                    'Save a Short\\nfor later.',
                    style: TextStyle(
                      fontSize: 32,
                      height: 1.08,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFF182A24),
                    ),
                  ),
                  SizedBox(height: 10),
                  Text(
                    'Paste a public YouTube Shorts link. Videos are saved as MP4, up to 1080p.',
                    style: TextStyle(fontSize: 15, height: 1.45, color: Color(0xFF3D594D)),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 24),
            TextField(
              controller: _urlController,
              enabled: !_isDownloading,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _isDownloading ? null : _download(),
              decoration: InputDecoration(
                labelText: 'YouTube Shorts link',
                hintText: 'youtube.com/shorts/…',
                prefixIcon: const Icon(Icons.link_rounded),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _isDownloading ? null : _download,
              icon: _isDownloading
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded),
              label: Text(_isDownloading ? 'Downloading…' : 'Download MP4'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
            if (_isDownloading) ...[
              const SizedBox(height: 22),
              LinearProgressIndicator(
                value: _isPreparing ? null : _progress.clamp(0, 1).toDouble(),
                minHeight: 8,
                borderRadius: BorderRadius.circular(8),
              ),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(_isPreparing ? 'Preparing video on server…' : '$percent%'),
                  Text(_isPreparing ? ' ' : _speed),
                ],
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: 18),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: _messageIsError
                      ? const Color(0xFFFFE9E5)
                      : const Color(0xFFE1F0E7),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Text(
                  _message!,
                  style: TextStyle(
                    color: _messageIsError
                        ? const Color(0xFF8F3022)
                        : const Color(0xFF20523D),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 28),
            const Row(
              children: [
                Icon(Icons.folder_open_rounded, size: 20, color: Color(0xFF557267)),
                SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Saved in Downloads/VideoWallpaper',
                    style: TextStyle(color: Color(0xFF557267)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
