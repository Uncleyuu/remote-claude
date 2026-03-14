import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/storage.dart';
import '../services/socket_service.dart';
import '../theme/claude_theme.dart';

class WorkspaceSelectorScreen extends StatefulWidget {
  const WorkspaceSelectorScreen({super.key, required this.onWorkspaceSelected});

  final void Function(Workspace) onWorkspaceSelected;

  @override
  State<WorkspaceSelectorScreen> createState() => _WorkspaceSelectorScreenState();
}

class _WorkspaceSelectorScreenState extends State<WorkspaceSelectorScreen>
    with SingleTickerProviderStateMixin {
  final List<String> _pathStack = [];
  String _currentPath = '';
  bool _isLoading = false;
  final Map<String, dynamic> _fileTree = {};
  String? _errorMessage;

  // Store socket service reference to avoid context access in listener
  SocketService? _socketService;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Store socket service reference
    _socketService = context.read<SocketService>();

    // Listen for root path changes
    _socketService?.addListener(_onRootPathChanged);
  }

  @override
  void dispose() {
    _socketService?.removeListener(_onSocketUpdate);
    _socketService?.removeListener(_onRootPathChanged);
    _socketService = null;
    super.dispose();
  }

  void _onRootPathChanged() {
    if (!mounted) return;

    final changedData = _socketService?.rootPathChangedData;
    if (changedData != null) {
      _socketService?.clearRootPathChangedData();

      // Show warning and go back
      if (mounted) {
        showDialog(
          context: context,
          builder: (context) => AlertDialog(
            backgroundColor: ClaudeTheme.paperWhite,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
            ),
            title: Row(
              children: [
                Icon(Icons.warning_rounded, color: ClaudeTheme.coral),
                const SizedBox(width: 12),
                const Text(
                  'Root Path Changed',
                  style: TextStyle(color: ClaudeTheme.charcoal),
                ),
              ],
            ),
            content: Text(
              'The device root path has changed. Please go back and start browsing again.',
              style: TextStyle(color: ClaudeTheme.warmGray),
            ),
            actions: [
              TextButton(
                onPressed: () {
                  Navigator.of(context).pop(); // Close dialog
                  Navigator.of(context).pop(); // Go back to workspace list
                },
                child: const Text(
                  'OK',
                  style: TextStyle(color: ClaudeTheme.coral),
                ),
              ),
            ],
          ),
        );
      }
    }
  }

  @override
  void initState() {
    super.initState();
    // Listen to socket service for file tree updates
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _socketService?.addListener(_onSocketUpdate);
      _loadDirectories('');
    });
  }

  void _onSocketUpdate() {
    if (!mounted || _socketService == null) return;

    final newTree = _socketService!.fileTree;

    if (newTree.isNotEmpty) {
      // Check for error
      if (newTree.containsKey('error')) {
        final error = newTree['error'] as String?;
        setState(() {
          _isLoading = false;
          _errorMessage = error ?? 'Failed to load directory';
          _fileTree.clear();
        });
        debugPrint('📂 WorkspaceSelector: ERROR - $error');
        return;
      }

      final treePath = newTree['path'] as String? ?? '';

      debugPrint('📂 WorkspaceSelector: received tree path=$treePath, current=$_currentPath');

      // Check if this tree matches what we're expecting
      bool matches = false;
      if (_currentPath.isEmpty) {
        // At root level - accept the tree
        matches = true;
      } else {
        // Build the expected absolute path by joining root with current relative path
        // The agent returns paths like E:\code, and our current path might be 'code'
        final normalizedTreePath = treePath.replaceAll('\\', '/').toLowerCase();
        final normalizedCurrent = _currentPath.replaceAll('\\', '/').toLowerCase();

        // The tree path should end with our current path
        if (normalizedTreePath.endsWith('/$normalizedCurrent') ||
            normalizedTreePath == normalizedCurrent ||
            normalizedTreePath.endsWith('\\$normalizedCurrent')) {
          matches = true;
        }
      }

      if (matches) {
        setState(() {
          _fileTree.clear();
          _fileTree.addAll(newTree);
          _isLoading = false;
          _errorMessage = null;
        });
        debugPrint('📂 WorkspaceSelector: UPDATED tree for $treePath with ${_fileTree['children']?.length ?? 0} items');
      } else {
        debugPrint('📂 WorkspaceSelector: IGNORED tree for $treePath (expecting $_currentPath)');
      }
    }
  }

  Future<void> _loadDirectories(String path) async {
    // Clear old data when loading new directory
    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _fileTree.clear();
    });

    debugPrint('📂 Loading directory: $path');
    debugPrint('📂 Socket connected: ${_socketService?.isConnected}');
    debugPrint('📂 Current device ID: ${_socketService?.currentDeviceId}');

    // Request from server via socket - use browse_root_workspace event
    _socketService?.browseRootWorkspace(path.isEmpty ? '' : path);
  }

  void _navigateInto(String dirName, String fullPath) {
    setState(() {
      _pathStack.add(_currentPath);
      _currentPath = fullPath;
    });
    _loadDirectories(_currentPath);
  }

  void _navigateUp() {
    if (_pathStack.isNotEmpty) {
      final prevPath = _pathStack.removeLast();
      setState(() {
        _currentPath = prevPath;
      });
      _loadDirectories(_currentPath);
    }
  }

  void _selectAsWorkspace() {
    if (_fileTree.isEmpty || _currentPath.isEmpty) return;

    final treePath = _fileTree['path'] as String? ?? _currentPath;
    final name = _fileTree['name'] as String? ?? _currentPath.split('\\').last.split('/').last;

    final workspace = Workspace(
      id: 'temp_${DateTime.now().millisecondsSinceEpoch}',
      path: treePath,
      name: name.isEmpty ? 'Workspace' : name,
      createdAt: DateTime.now(),
      lastAccessedAt: DateTime.now(),
    );
    widget.onWorkspaceSelected(workspace);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClaudeTheme.cream,
      body: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            _buildBreadcrumb(),
            Expanded(
              child: _isLoading
                  ? _buildLoadingState()
                  : _errorMessage != null
                      ? _buildErrorState()
                      : _buildDirectoryList(),
            ),
            _buildFooter(),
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
                Icons.close_rounded,
                size: 20,
                color: ClaudeTheme.charcoal,
              ),
            ),
          ),
          const SizedBox(width: 16),
          const Expanded(
            child: Text(
              'Select Directory',
              style: TextStyle(
                color: ClaudeTheme.charcoal,
                fontSize: 20,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBreadcrumb() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
      decoration: BoxDecoration(
        color: ClaudeTheme.vanilla,
      ),
      child: Row(
        children: [
          Icon(
            Icons.folder_open_rounded,
            size: 18,
            color: ClaudeTheme.apricot,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              _formatPath(_currentPath),
              style: const TextStyle(
                color: ClaudeTheme.charcoal,
                fontSize: 14,
                fontFamily: 'monospace',
              ),
            ),
          ),
          if (_currentPath.isNotEmpty)
            InkWell(
              onTap: _navigateUp,
              child: Container(
                padding: const EdgeInsets.all(6),
                child: Icon(
                  Icons.arrow_upward_rounded,
                  size: 18,
                  color: ClaudeTheme.apricot,
                ),
              ),
            ),
        ],
      ),
    );
  }

  String _formatPath(String path) {
    if (path.isEmpty || path == '/') {
      // Use the root path from the current file tree
      final rootPath = _fileTree['path'] as String? ?? '';
      return rootPath.isEmpty ? 'Root' : rootPath;
    }
    // Convert forward slashes to backslashes for display
    return path.replaceAll('/', '\\');
  }

  Widget _buildLoadingState() {
    return const Center(
      child: CircularProgressIndicator(
        strokeWidth: 2.5,
        valueColor: AlwaysStoppedAnimation(ClaudeTheme.coral),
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
            onPressed: () => _loadDirectories(_currentPath),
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

  Widget _buildDirectoryList() {
    // Use real data from socket service
    final children = _fileTree['children'] as List<dynamic>? ?? [];
    final treePath = _fileTree['path'] as String? ?? '';

    if (children.isEmpty) {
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
                Icons.folder_off_rounded,
                size: 40,
                color: ClaudeTheme.latte,
              ),
            ),
            const SizedBox(height: 20),
            const Text(
              'Empty directory',
              style: TextStyle(
                color: ClaudeTheme.warmGray,
                fontSize: 16,
              ),
            ),
          ],
        ),
      );
    }

    return ListView.builder(
      padding: const EdgeInsets.all(16),
      itemCount: children.length,
      itemBuilder: (context, index) {
        final item = children[index] as Map<String, dynamic>;
        final name = item['name'] as String;
        final itemType = item['type'] as String;
        final itemPath = item['path'] as String;

        // Calculate relative path for navigation
        String relativePath;
        if (treePath.endsWith('\\') || treePath.endsWith('/')) {
          // Root level
          relativePath = name;
        } else {
          // Get the part after the root
          final rootPath = _currentPath.isEmpty ? '' : _currentPath;
          relativePath = rootPath.isEmpty ? name : '$rootPath/$name';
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
          child: itemType == 'directory'
              ? _buildDirectoryItem(name, relativePath)
              : _buildFileItem(name, itemPath),
        );
      },
    );
  }

  Widget _buildDirectoryItem(String name, String relativePath) {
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
          onTap: () => _navigateInto(name, relativePath),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Container(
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
                ),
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
                Icon(
                  Icons.chevron_right_rounded,
                  color: ClaudeTheme.stone,
                  size: 22,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFileItem(String name, String fullPath) {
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
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: ClaudeTheme.creamLight,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.insert_drive_file_rounded,
                  color: ClaudeTheme.stone,
                  size: 20,
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  name,
                  style: const TextStyle(
                    color: ClaudeTheme.stone,
                    fontSize: 15,
                    fontWeight: FontWeight.w400,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFooter() {
    final canSelect = _fileTree.isNotEmpty && _fileTree['type'] == 'directory';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: ClaudeTheme.paperWhite,
        border: const Border(
          top: BorderSide(color: ClaudeTheme.sand, width: 1),
        ),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: canSelect ? _selectAsWorkspace : null,
            style: ElevatedButton.styleFrom(
              backgroundColor: canSelect ? ClaudeTheme.coral : ClaudeTheme.latte,
              foregroundColor: ClaudeTheme.paperWhite,
              elevation: 0,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            child: Text(
              canSelect ? 'Add as Workspace' : 'Select a directory',
              style: const TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
