import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_highlight/flutter_highlight.dart';
import 'package:flutter_highlight/themes/atom-one-light.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import '../services/socket_service.dart';
import '../theme/claude_theme.dart';

class FileViewerScreen extends StatefulWidget {
  const FileViewerScreen({super.key, required this.filePath});

  final String filePath;

  @override
  State<FileViewerScreen> createState() => _FileViewerScreenState();
}

class _FileViewerScreenState extends State<FileViewerScreen>
    with SingleTickerProviderStateMixin {
  bool _isLoading = true;
  String? _content;
  String? _error;
  bool _hasRequested = false;
  late AnimationController _fadeController;
  String? _mimeType;
  bool _isBase64 = false;
  bool _compressed = false;
  int? _originalSize;

  @override
  void initState() {
    super.initState();
    _fadeController = AnimationController(
      vsync: this,
      duration: ClaudeAnimations.medium,
    );
    _loadFileContent();
  }

  @override
  void dispose() {
    _fadeController.dispose();
    super.dispose();
  }

  void _loadFileContent() {
    if (_hasRequested) return;
    _hasRequested = true;

    context.read<SocketService>().fileContent = null;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      debugPrint('Requesting file content: ${widget.filePath}');
      context.read<SocketService>().getFileContent(widget.filePath);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final socketService = context.watch<SocketService>();

    // 处理文件读取错误
    if (socketService.fileError != null && socketService.fileError != _error) {
      setState(() {
        _error = socketService.fileError;
        _isLoading = false;
        _content = null;
        _isBase64 = false;
        _mimeType = null;
      });
      _fadeController.forward();
      return;
    }

    if (socketService.fileContent != null && socketService.fileContent != _content) {
      debugPrint('File content received: ${socketService.fileContent?.length ?? 0} chars');
      setState(() {
        _content = socketService.fileContent;
        _error = null;
        _isLoading = false;
        _mimeType = socketService.fileMimeType;
        _isBase64 = socketService.fileIsBase64;
        _compressed = socketService.fileCompressed;
        _originalSize = socketService.fileOriginalSize;
      });
      _fadeController.forward();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClaudeTheme.cream,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: _buildBody(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: ClaudeTheme.paperWhite,
        border: const Border(
          bottom: BorderSide(color: ClaudeTheme.sand, width: 1),
        ),
      ),
      child: Row(
        children: [
          InkWell(
            onTap: () => Navigator.pop(context),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: ClaudeTheme.creamLight,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.arrow_back_ios_new_rounded,
                size: 20,
                color: ClaudeTheme.charcoal,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'File Viewer',
                  style: TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 18,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.3,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _getFileName(widget.filePath),
                  style: TextStyle(
                    color: ClaudeTheme.stone,
                    fontSize: 12,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          _buildFileTypeBadge(),
          const SizedBox(width: 12),
          InkWell(
            onTap: () {
              setState(() {
                _isLoading = true;
                _content = null;
                _error = null;
                _mimeType = null;
                _isBase64 = false;
                _compressed = false;
                _originalSize = null;
                _hasRequested = false;
              });
              _fadeController.reset();
              _loadFileContent();
            },
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: ClaudeTheme.creamLight,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.refresh_rounded,
                size: 20,
                color: ClaudeTheme.apricot,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFileTypeBadge() {
    final ext = _getFileExtension(widget.filePath);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: ClaudeTheme.vanilla,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        ext.toUpperCase(),
        style: TextStyle(
          color: ClaudeTheme.apricot,
          fontSize: 11,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildBody() {
    if (_isLoading) {
      return _buildLoadingState();
    }
    if (_error != null) {
      return _buildErrorState();
    }
    if (_content == null || _content!.isEmpty) {
      return _buildEmptyState();
    }
    return _buildContent();
  }

  Widget _buildLoadingState() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          CircularProgressIndicator(
            strokeWidth: 2.5,
            valueColor: AlwaysStoppedAnimation(ClaudeTheme.coral),
          ),
          SizedBox(height: 20),
          Text(
            'Loading file...',
            style: TextStyle(
              color: ClaudeTheme.stone,
              fontSize: 15,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: ClaudeTheme.vanilla,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.insert_drive_file_rounded,
              size: 40,
              color: ClaudeTheme.latte,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Empty file',
            style: TextStyle(
              color: ClaudeTheme.warmGray,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: ClaudeTheme.vanilla,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.error_outline_rounded,
              size: 40,
              color: ClaudeTheme.coral,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Error loading file',
            style: TextStyle(
              color: ClaudeTheme.warmGray,
              fontSize: 16,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              _error ?? 'Unknown error',
              style: TextStyle(
                color: ClaudeTheme.stone,
                fontSize: 13,
              ),
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildContent() {
    // 检查是否为支持的文件类型，不支持则提示
    if (!_isSupportedFileType()) {
      return _buildUnsupportedFileType();
    }

    // PDF 文件
    if (_isPdfFile()) {
      return _buildPdfViewer();
    }

    // 图片文件：显示图片
    if (_isBase64) {
      final bytes = base64Decode(_content!);
      return FadeTransition(
        opacity: _fadeController,
        child: Container(
          width: double.infinity,
          height: double.infinity,
          margin: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: ClaudeTheme.paperWhite,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: ClaudeTheme.sand,
              width: 1,
            ),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: Column(
              children: [
                if (_compressed)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        Icon(Icons.compress_rounded, size: 16, color: ClaudeTheme.apricot),
                        SizedBox(width: 6),
                        Text(
                          'Compressed from ${(_originalSize! / 1024 / 1024).toStringAsFixed(1)}MB',
                          style: TextStyle(
                            color: ClaudeTheme.stone,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(
                  child: InteractiveViewer(
                    minScale: 0.5,
                    maxScale: 4.0,
                    child: Image.memory(
                      bytes,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) {
                        return Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.broken_image_rounded, size: 48, color: ClaudeTheme.latte),
                              SizedBox(height: 12),
                              Text(
                                'Failed to load image',
                                style: TextStyle(color: ClaudeTheme.stone, fontSize: 14),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    // 文本/代码文件：显示带高亮的文本
    final language = _detectLanguage(widget.filePath);

    return FadeTransition(
      opacity: _fadeController,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        margin: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: ClaudeTheme.paperWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: ClaudeTheme.sand,
            width: 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: HighlightView(
              _content!,
              language: language,
              theme: atomOneLightTheme,
              padding: EdgeInsets.zero,
              textStyle: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                height: 1.6,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildPdfViewer() {
    // Check platform - flutter_pdfview doesn't support Windows
    if (Platform.isWindows) {
      return _buildPlatformNotSupported('PDF viewing is not supported on Windows. Please use an Android/iOS device.');
    }

    // Convert content to bytes
    late Uint8List bytes;
    if (_isBase64) {
      bytes = base64Decode(_content!);
    } else {
      // Content is raw string, convert to bytes
      bytes = const Utf8Encoder().convert(_content!);
    }

    return FadeTransition(
      opacity: _fadeController,
      child: Container(
        width: double.infinity,
        height: double.infinity,
        margin: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: ClaudeTheme.paperWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: ClaudeTheme.sand,
            width: 1,
          ),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: PDFView(
            pdfData: bytes,
            enableSwipe: true,
            swipeHorizontal: false,
            autoSpacing: true,
            pageFling: true,
            pageSnap: true,
            defaultPage: 1,
            fitPolicy: FitPolicy.BOTH,
            preventLinkNavigation: false,
            onRender: (_pages) {
              debugPrint('PDF rendered: $_pages pages');
            },
            onError: (error) {
              debugPrint('PDF error: $error');
            },
            onPageError: (page, error) {
              debugPrint('PDF page error: $page, $error');
            },
            onViewCreated: (PDFViewController pdfViewController) {
              debugPrint('PDF view created');
            },
            onLinkHandler: (uri) {
              debugPrint('PDF link: $uri');
            },
          ),
        ),
      ),
    );
  }

  Widget _buildUnsupportedFileType() {
    final ext = _getFileExtension(widget.filePath);
    final fileName = _getFileName(widget.filePath);

    return FadeTransition(
      opacity: _fadeController,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: ClaudeTheme.vanilla,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.computer_rounded,
                size: 48,
                color: ClaudeTheme.latte,
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Please View on Computer',
              style: TextStyle(
                color: ClaudeTheme.charcoal,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              fileName,
              style: const TextStyle(
                color: ClaudeTheme.stone,
                fontSize: 14,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              decoration: BoxDecoration(
                color: ClaudeTheme.creamLight,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                ext.toUpperCase(),
                style: const TextStyle(
                  color: ClaudeTheme.apricot,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'This file type is not supported on mobile.',
              style: TextStyle(
                color: ClaudeTheme.warmGray,
                fontSize: 14,
              ),
            ),
          ],
        ),
      ),
    );
  }

  bool _isPdfFile() {
    final ext = _getFileExtension(widget.filePath);
    return ext == 'pdf';
  }

  bool _isSupportedFileType() {
    final ext = _getFileExtension(widget.filePath);

    // 支持的文件类型：文本、代码、Markdown、图片、PDF
    const supportedExtensions = {
      // 文本文件（包括无扩展名的文件）
      'txt', 'md', 'markdown',
      // 代码文件
      'js', 'jsx', 'ts', 'tsx', 'py', 'java', 'kt', 'swift', 'go', 'rs',
      'c', 'cpp', 'h', 'hpp', 'cs', 'php', 'rb', 'sh', 'bash', 'zsh', 'fish',
      'json', 'yaml', 'yml', 'xml', 'html', 'htm', 'css', 'scss', 'sass', 'less',
      'sql', 'dart', 'tsv',
      // 图片
      'png', 'jpg', 'jpeg', 'gif', 'bmp', 'webp', 'svg', 'ico',
      // PDF
      'pdf',
    };
    return supportedExtensions.contains(ext);
  }

  Widget _buildPlatformNotSupported(String message) {
    return FadeTransition(
      opacity: _fadeController,
      child: Center(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Container(
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: ClaudeTheme.vanilla,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.desktop_windows_rounded,
                size: 48,
                color: ClaudeTheme.latte,
              ),
            ),
            const SizedBox(height: 24),
            const Text(
              'Platform Not Supported',
              style: TextStyle(
                color: ClaudeTheme.charcoal,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 40),
              child: Text(
                message,
                style: const TextStyle(
                  color: ClaudeTheme.warmGray,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _detectLanguage(String filePath) {
    final ext = filePath.split('.').last.toLowerCase();
    const languageMap = {
      'js': 'javascript',
      'jsx': 'javascript',
      'ts': 'typescript',
      'tsx': 'typescript',
      'py': 'python',
      'java': 'java',
      'kt': 'kotlin',
      'swift': 'swift',
      'go': 'go',
      'rs': 'rust',
      'c': 'c',
      'cpp': 'cpp',
      'h': 'c',
      'hpp': 'cpp',
      'cs': 'csharp',
      'php': 'php',
      'rb': 'ruby',
      'sh': 'bash',
      'bash': 'bash',
      'zsh': 'bash',
      'fish': 'bash',
      'json': 'json',
      'yaml': 'yaml',
      'yml': 'yaml',
      'xml': 'xml',
      'html': 'html',
      'htm': 'html',
      'css': 'css',
      'scss': 'scss',
      'sass': 'sass',
      'less': 'less',
      'md': 'markdown',
      'sql': 'sql',
      'dart': 'dart',
      'tsv': 'tsv',
      'csv': 'csv',
      'txt': 'plaintext',
    };
    return languageMap[ext] ?? 'plaintext';
  }

  String _getFileExtension(String filePath) {
    if (filePath.contains('.')) {
      return filePath.split('.').last.toLowerCase();
    }
    return 'txt';
  }

  String _getFileName(String path) {
    if (path.contains('/')) {
      return path.split('/').last;
    }
    return path;
  }
}
