import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/storage.dart';
import '../services/socket_service.dart';
import 'file_viewer_screen.dart';
import '../theme/claude_theme.dart';

class FileBrowserScreen extends StatefulWidget {
  const FileBrowserScreen({super.key, required this.workspace});

  final Workspace workspace;

  @override
  State<FileBrowserScreen> createState() => _FileBrowserScreenState();
}

class _FileBrowserScreenState extends State<FileBrowserScreen>
    with SingleTickerProviderStateMixin {
  final List<String> _pathStack = [];
  String _currentPath = '';
  late AnimationController _listController;
  late Animation<double> _listAnimation;
  bool _isLoading = true;
  final Map<String, dynamic> _fileTree = {};
  String? _errorMessage;

  // Store socket service reference to avoid context access in listener
  SocketService? _socketService;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Store socket service reference
    _socketService = context.read<SocketService>();
  }

  @override
  void initState() {
    super.initState();
    // Start from workspace root
    _currentPath = widget.workspace.path;

    _listController = AnimationController(
      vsync: this,
      duration: ClaudeAnimations.medium,
    );
    _listAnimation = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _listController,
        curve: ClaudeAnimations.easeOut,
      ),
    );
    _listController.forward();

    // Listen to socket service for file tree updates
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _socketService?.addListener(_onSocketUpdate);
      _loadFiles(_currentPath);
    });
  }

  @override
  void dispose() {
    _listController.dispose();
    _socketService?.removeListener(_onSocketUpdate);
    _socketService = null;
    super.dispose();
  }

  void _onSocketUpdate() {
    if (!mounted || _socketService == null) return;

    final newTree = _socketService!.fileTree;

    if (newTree.isNotEmpty) {
      final treePath = newTree['path'] as String? ?? '';
      final normalizedTreePath = _normalizePath(treePath);
      final normalizedCurrentPath = _normalizePath(_currentPath);

      debugPrint('📂 FileBrowser: received tree for $normalizedTreePath, expecting $normalizedCurrentPath');

      // Only update if this tree matches our current path
      if (normalizedTreePath == normalizedCurrentPath || _isParentPath(normalizedTreePath, normalizedCurrentPath)) {
        setState(() {
          _fileTree.clear();
          _fileTree.addAll(newTree);
          _isLoading = false;
          _errorMessage = null;
        });
        debugPrint('📂 FileBrowser: updated tree with ${_fileTree['children']?.length ?? 0} items');
      } else {
        debugPrint('📂 FileBrowser: ignoring tree for different path');
      }
    }
  }

  String _normalizePath(String path) {
    return path.replaceAll('\\', '/').toLowerCase();
  }

  bool _isParentPath(String potentialParent, String child) {
    return child.startsWith(potentialParent + '/') || child == potentialParent;
  }

  Future<void> _loadFiles(String path) async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    debugPrint('📂 FileBrowser: loading $path');

    // Request from server via socket
    _socketService?.getFileTree(path);
  }

  void _navigateInto(String fileName, String fullPath) {
    setState(() {
      _pathStack.add(_currentPath);
      _currentPath = fullPath;
    });
    _loadFiles(_currentPath);
    _listController.forward(from: 0);
  }

  void _navigateUp() {
    if (_pathStack.isNotEmpty) {
      setState(() {
        _currentPath = _pathStack.removeLast();
      });
      _loadFiles(_currentPath);
      _listController.forward(from: 0);
    }
  }

  // Check if path is still within workspace
  bool _isPathInWorkspace(String path) {
    final normalizedPath = _normalizePath(path);
    final normalizedWorkspace = _normalizePath(widget.workspace.path);

    debugPrint('📂 FileBrowser: checking if $normalizedPath is in $normalizedWorkspace');

    return normalizedPath == normalizedWorkspace || normalizedPath.startsWith(normalizedWorkspace + '/');
  }

  void _openFile(Map<String, dynamic> file) {
    final filePath = file['path'] as String;
    if (!_isPathInWorkspace(filePath)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot access files outside workspace'),
          backgroundColor: ClaudeTheme.coral,
        ),
      );
      return;
    }
    Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            FileViewerScreen(filePath: filePath),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1.0, 0.0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          );
        },
        transitionDuration: ClaudeAnimations.medium,
      ),
    );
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
              child: _isLoading
                  ? _buildLoadingState()
                  : _errorMessage != null
                      ? _buildErrorState()
                      : _fileTree.isEmpty
                          ? _buildLoadingState()
                          : _buildFileList(_fileTree),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final canNavigateUp = _pathStack.isNotEmpty || _currentPath != widget.workspace.path;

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
                Text(
                  widget.workspace.name,
                  style: const TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  _formatPath(_currentPath),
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
          if (canNavigateUp)
            InkWell(
              onTap: _navigateUp,
              borderRadius: BorderRadius.circular(12),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ClaudeTheme.creamLight,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.arrow_upward_rounded,
                  size: 20,
                  color: ClaudeTheme.apricot,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatPath(String path) {
    if (path == widget.workspace.path) {
      return widget.workspace.name;
    }
    final relativePath = path.replaceFirst('${widget.workspace.path}', '');
    if (relativePath.startsWith('\\') || relativePath.startsWith('/')) {
      return relativePath.substring(1);
    }
    return relativePath;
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
            'Loading files...',
            style: TextStyle(
              color: ClaudeTheme.stone,
              fontSize: 15,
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
          Icon(
            Icons.error_outline_rounded,
            size: 48,
            color: ClaudeTheme.coral,
          ),
          const SizedBox(height: 16),
          Text(
            _errorMessage ?? 'Failed to load directory',
            style: const TextStyle(
              color: ClaudeTheme.warmGray,
              fontSize: 16,
            ),
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 16),
          ElevatedButton(
            onPressed: () => _loadFiles(_currentPath),
            style: ElevatedButton.styleFrom(
              backgroundColor: ClaudeTheme.coral,
              foregroundColor: ClaudeTheme.paperWhite,
            ),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildFileList(Map<String, dynamic> tree) {
    final children = tree['children'] as List<dynamic>? ?? [];
    final treePath = tree['path'] as String? ?? '';

    debugPrint('📂 FileBrowser: building list for $treePath with ${children.length} items');

    if (children.isEmpty) {
      return _buildEmptyFolder();
    }

    return FadeTransition(
      opacity: _listAnimation,
      child: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
        itemCount: children.length,
        itemBuilder: (context, index) {
          final item = children[index] as Map<String, dynamic>;
          final isDirectory = item['type'] == 'directory';
          final name = item['name'] as String;
          final fullPath = item['path'] as String;

          debugPrint('📂 FileBrowser: item $name, type: ${item['type']}, path: $fullPath');

          // Skip if outside workspace
          if (!_isPathInWorkspace(fullPath)) {
            debugPrint('📂 FileBrowser: skipping $name (outside workspace)');
            return const SizedBox.shrink();
          }

          return TweenAnimationBuilder<double>(
            tween: Tween(begin: 0.0, end: 1.0),
            duration: ClaudeAnimations.fast,
            curve: ClaudeAnimations.easeOut,
            builder: (context, value, child) {
              return Transform.translate(
                offset: Offset(0.2 * (1 - value), 0),
                child: Opacity(
                  opacity: value,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: child,
                  ),
                ),
              );
            },
            child: _buildFileItem(item, isDirectory, name, fullPath),
          );
        },
      ),
    );
  }

  Widget _buildFileItem(Map<String, dynamic> item, bool isDirectory, String name, String fullPath) {
    return AnimatedContainer(
      duration: ClaudeAnimations.fast,
      decoration: BoxDecoration(
        color: ClaudeTheme.paperWhite,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 12,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            if (isDirectory) {
              _navigateInto(name, fullPath);
            } else {
              _openFile(item);
            }
          },
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                _buildFileIcon(isDirectory, name),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(
                      color: ClaudeTheme.charcoal,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (isDirectory)
                  Icon(
                    Icons.chevron_right_rounded,
                    color: ClaudeTheme.stone,
                    size: 22,
                  )
                else
                  _buildFileSizeBadge(),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFileIcon(bool isDirectory, String name) {
    if (isDirectory) {
      return Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: ClaudeTheme.vanilla,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(
          Icons.folder_rounded,
          color: ClaudeTheme.apricot,
          size: 24,
        ),
      );
    }

    final iconColor = _getFileColor(name);
    final iconData = _getFileIcon(name);

    return Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        color: ClaudeTheme.vanilla,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(
        iconData,
        color: iconColor,
        size: 22,
      ),
    );
  }

  Widget _buildFileSizeBadge() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: ClaudeTheme.creamLight,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        'FILE',
        style: TextStyle(
          color: ClaudeTheme.stone,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.5,
        ),
      ),
    );
  }

  Widget _buildEmptyFolder() {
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
              Icons.folder_open_rounded,
              size: 40,
              color: ClaudeTheme.latte,
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'Empty folder',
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

  IconData _getFileIcon(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    switch (ext) {
      case 'js':
        return Icons.javascript;
      case 'ts':
      case 'tsx':
        return Icons.code;
      case 'py':
        return Icons.code;
      case 'json':
        return Icons.data_object;
      case 'md':
        return Icons.description;
      case 'dart':
        return Icons.flutter_dash;
      case 'html':
        return Icons.web;
      case 'css':
        return Icons.web_asset;
      default:
        return Icons.insert_drive_file_rounded;
    }
  }

  Color _getFileColor(String fileName) {
    final ext = fileName.split('.').last.toLowerCase();
    switch (ext) {
      case 'js':
        return const Color(0xFFF7DF1E);
      case 'ts':
      case 'tsx':
        return const Color(0xFF3178C6);
      case 'py':
        return const Color(0xFF3776AB);
      case 'json':
        return ClaudeTheme.coral;
      case 'md':
        return ClaudeTheme.apricot;
      case 'dart':
        return const Color(0xFF0175C2);
      case 'html':
        return const Color(0xFFE34C26);
      case 'css':
        return const Color(0xFF1572B6);
      default:
        return ClaudeTheme.stone;
    }
  }
}
