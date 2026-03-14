import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/storage.dart';
import '../services/socket_service.dart';
import '../theme/claude_theme.dart';
import 'workspace_selector_screen.dart';
import 'chat_screen.dart';

class WorkspaceListScreen extends StatefulWidget {
  const WorkspaceListScreen({super.key, required this.device});

  final Device device;

  @override
  State<WorkspaceListScreen> createState() => _WorkspaceListScreenState();
}

class _WorkspaceListScreenState extends State<WorkspaceListScreen>
    with SingleTickerProviderStateMixin {
  final List<Workspace> _workspaces = [];
  bool _isLoading = true;
  late AnimationController _fabController;
  late Animation<double> _fabScale;
  String? _openWorkspaceId;  // 追踪当前打开的工作区
  // 存储当前的设备名，支持动态更新
  String _deviceName = '';

  @override
  void initState() {
    super.initState();
    _deviceName = widget.device.name;  // 初始化设备名
    _loadWorkspaces();

    _fabController = AnimationController(
      vsync: this,
      duration: ClaudeAnimations.medium,
    );
    _fabScale = Tween<double>(begin: 0.0, end: 1.0).animate(
      CurvedAnimation(
        parent: _fabController,
        curve: ClaudeAnimations.bounce,
      ),
    );
    _fabController.forward();

    // Connect to device room when entering workspace list
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _connectToDevice();
      _listenToDeviceInfoUpdates();
    });
  }

  void _listenToDeviceInfoUpdates() {
    final socketService = context.read<SocketService>();
    socketService.onDeviceInfoUpdate((data) {
      final deviceId = data['deviceId'] as String?;
      final name = data['name'] as String?;

      // 只处理当前设备的更新
      if (deviceId != null && name != null && deviceId == widget.device.deviceId) {
        // 更新本地存储
        Storage.updateDeviceName(deviceId, name);
        // 更新UI
        if (mounted) {
          setState(() {
            _deviceName = name;
          });
        }
      }
    });
  }

  Future<void> _connectToDevice() async {
    final socketService = context.read<SocketService>();

    // Check device status first
    final deviceStatus = socketService.getDeviceStatus(widget.device.deviceId);
    if (deviceStatus != 'online') {
      debugPrint('📱 Device ${widget.device.deviceId} is offline, skipping connection');
      return;
    }

    // Connect to device room
    debugPrint('📱 Connecting to device ${widget.device.deviceId}...');
    await socketService.connect(widget.device.deviceToken);
    if (socketService.isConnected) {
      debugPrint('📂 Connected to device room, deviceId: ${socketService.currentDeviceId}');
    } else {
      debugPrint('📱 Failed to connect to device');
    }
  }

  @override
  void dispose() {
    _fabController.dispose();
    super.dispose();
  }

  Future<void> _loadWorkspaces() async {
    final workspaces = await Storage.getWorkspaces(widget.device.deviceId);
    setState(() {
      _workspaces.clear();
      _workspaces.addAll(workspaces);
      _isLoading = false;
    });
  }

  void _showDeleteDialog(Workspace workspace) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ClaudeTheme.paperWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        title: const Text(
          'Remove Workspace',
          style: TextStyle(color: ClaudeTheme.charcoal),
        ),
        content: Text(
          'Remove ${workspace.name} from your workspaces?',
          style: TextStyle(color: ClaudeTheme.warmGray),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'Cancel',
              style: TextStyle(color: ClaudeTheme.stone),
            ),
          ),
          TextButton(
            onPressed: () async {
              await Storage.removeWorkspace(widget.device.deviceId, workspace.id);
              Navigator.pop(context);
              _loadWorkspaces();
            },
            child: const Text(
              'Remove',
              style: TextStyle(color: ClaudeTheme.coral),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _addWorkspace() async {
    final socketService = context.read<SocketService>();

    // Check if connected
    if (!socketService.isConnected || socketService.currentDeviceId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device is offline. Please wait for it to come online.'),
            backgroundColor: ClaudeTheme.coral,
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    final result = await Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            WorkspaceSelectorScreen(
              onWorkspaceSelected: (workspace) {
                Navigator.pop(context, workspace);
              },
            ),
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

    if (result is Workspace) {
      // Save the workspace
      final savedWorkspace = await Storage.addWorkspace(
        widget.device.deviceId,
        result.path,
        result.name,
      );
      setState(() {
        _workspaces.add(savedWorkspace);
      });

      // Open chat directly (already connected)
      if (socketService.isConnected && mounted) {
        Navigator.push(
          context,
          PageRouteBuilder(
            pageBuilder: (context, animation, secondaryAnimation) =>
                ChatScreen(device: widget.device, workspace: savedWorkspace),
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
        _loadWorkspaces();
      }
    }
  }

  void _openWorkspace(Workspace workspace) async {
    final socketService = context.read<SocketService>();

    // 如果已经打开了这个工作区，不重复打开
    if (_openWorkspaceId == workspace.id) {
      return;
    }

    // Check if connected
    if (!socketService.isConnected || socketService.currentDeviceId == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Device is offline. Please wait for it to come online.'),
            backgroundColor: ClaudeTheme.coral,
            duration: Duration(seconds: 2),
          ),
        );
      }
      return;
    }

    // 标记当前打开的工作区
    _openWorkspaceId = workspace.id;

    await Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) =>
            ChatScreen(device: widget.device, workspace: workspace),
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

    // 返回后清除标记
    _openWorkspaceId = null;
    _loadWorkspaces();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClaudeTheme.cream,
      body: Column(
        children: [
          _buildHeader(),
          Expanded(
            child: _isLoading
                ? _buildLoadingState()
                : _workspaces.isEmpty
                    ? _buildEmptyState()
                    : _buildWorkspaceList(),
          ),
        ],
      ),
      floatingActionButton: ScaleTransition(
        scale: _fabScale,
        child: FloatingActionButton(
          onPressed: _addWorkspace,
          backgroundColor: ClaudeTheme.coral,
          foregroundColor: ClaudeTheme.paperWhite,
          elevation: 8,
          child: const Icon(Icons.add_rounded, size: 28),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      color: ClaudeTheme.cream,
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            IconButton(
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: ClaudeTheme.charcoal,
              ),
              onPressed: () => Navigator.pop(context),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                _deviceName,
                style: const TextStyle(
                  color: ClaudeTheme.charcoal,
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  letterSpacing: -0.5,
                ),
              ),
            ),
            ClaudeIconButton(
              icon: Icons.refresh_rounded,
              onPressed: _loadWorkspaces,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return const Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 32,
            height: 32,
            child: CircularProgressIndicator(
              strokeWidth: 2.5,
              valueColor: const AlwaysStoppedAnimation(ClaudeTheme.coral),
            ),
          ),
          SizedBox(height: 20),
          Text(
            'Loading workspaces...',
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
      child: Padding(
        padding: const EdgeInsets.all(40),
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
            const SizedBox(height: 24),
            const Text(
              'No workspaces yet',
              style: TextStyle(
                color: ClaudeTheme.charcoal,
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Tap + to add a workspace from your device',
              style: TextStyle(
                color: ClaudeTheme.stone,
                fontSize: 15,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWorkspaceList() {
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      itemCount: _workspaces.length,
      itemBuilder: (context, index) {
        return _buildWorkspaceCard(_workspaces[index], index);
      },
    );
  }

  Widget _buildWorkspaceCard(Workspace workspace, int index) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.0, end: 1.0),
      duration: ClaudeAnimations.medium,
      curve: ClaudeAnimations.easeOut,
      builder: (context, value, child) {
        return Transform.translate(
          offset: Offset(0.3 * (1 - value), 0),
          child: Opacity(
            opacity: value,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: child,
            ),
          ),
        );
      },
      child: GestureDetector(
        onLongPress: () => _showDeleteDialog(workspace),
        child: AnimatedContainer(
          duration: ClaudeAnimations.fast,
          decoration: BoxDecoration(
            color: ClaudeTheme.paperWhite,
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.04),
                blurRadius: 20,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: () => _openWorkspace(workspace),
              borderRadius: BorderRadius.circular(24),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Row(
                  children: [
                    // Workspace icon
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: ClaudeTheme.creamLight,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        Icons.folder_rounded,
                        size: 26,
                        color: ClaudeTheme.apricot,
                      ),
                    ),
                    const SizedBox(width: 20),

                    // Workspace info
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            workspace.name,
                            style: const TextStyle(
                              color: ClaudeTheme.charcoal,
                              fontSize: 18,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.3,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            workspace.path,
                            style: TextStyle(
                              color: ClaudeTheme.stone,
                              fontSize: 13,
                              fontFamily: 'monospace',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),

                    // Arrow icon
                    Icon(
                      Icons.chat_bubble_outline_rounded,
                      color: ClaudeTheme.stone,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
