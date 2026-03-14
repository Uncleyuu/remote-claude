import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../services/storage.dart';
import '../services/api.dart';
import '../services/socket_service.dart';
import '../theme/claude_theme.dart';
import 'bind_screen.dart';
import 'workspace_list_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen>
    with SingleTickerProviderStateMixin {
  final List<Device> _devices = [];
  bool _isLoading = true;
  bool _isRefreshing = false;
  late AnimationController _fabController;
  late Animation<double> _fabScale;

  @override
  void initState() {
    super.initState();
    _loadData();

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

    // Connect to server for real-time status updates
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final socketService = context.read<SocketService>();
      socketService.connectForStatusUpdates();

      // Listen for device info updates (e.g., name change)
      socketService.onDeviceInfoUpdate((data) async {
        final deviceId = data['deviceId'] as String?;
        final name = data['name'] as String?;
        debugPrint('📱 HomeScreen: Device info updated: $deviceId -> $name');

        if (deviceId != null && name != null) {
          // Update storage first
          await Storage.updateDeviceName(deviceId, name);
          // Then reload devices
          if (mounted) {
            await _loadDevices();
          }
        }
      });
    });
  }

  @override
  void dispose() {
    _fabController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    await _loadDevices();
    await _refreshDeviceStatus();
    setState(() => _isLoading = false);
  }

  Future<void> _refreshDeviceStatus() async {
    try {
      final statusList = await ApiService.getDevicesStatus();
      debugPrint('📱 HomeScreen: Got ${statusList.length} devices from API');
      for (final item in statusList) {
        debugPrint('📱   ${item['id']}: ${item['status']}');
      }
      context.read<SocketService>().updateAllDeviceStatus(statusList);
    } catch (e) {
      debugPrint('📱 Error refreshing device status: $e');
    }
  }

  Future<void> _loadDevices() async {
    final devices = await Storage.getDevices();
    setState(() {
      _devices.clear();
      _devices.addAll(devices);
    });
  }

  Future<void> _refresh() async {
    setState(() => _isRefreshing = true);
    await _loadDevices();
    await _refreshDeviceStatus();
    setState(() => _isRefreshing = false);
  }

  void _showDeleteDialog(Device device) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ClaudeTheme.paperWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        title: const Text(
          'Remove Device',
          style: TextStyle(color: ClaudeTheme.charcoal),
        ),
        content: Text(
          'Remove ${device.name} from your devices?',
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
              await Storage.removeDevice(device.deviceId);
              Navigator.pop(context);
              _loadDevices();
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

  bool _isDeviceOnline(String deviceId) {
    final socketService = context.read<SocketService>();
    final status = socketService.getDeviceStatus(deviceId);
    debugPrint('📱 Checking device $deviceId online status: $status');
    return status == 'online';
  }

  void _handleDeviceTap(Device device) {
    if (!_isDeviceOnline(device.deviceId)) {
      _showOfflineDialog(device);
      return;
    }
    _navigateToWorkspaceList(context, device);
  }

  void _showOfflineDialog(Device device) {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ClaudeTheme.paperWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        title: Row(
          children: [
            Icon(
              Icons.cloud_off_rounded,
              color: ClaudeTheme.stone,
              size: 24,
            ),
            const SizedBox(width: 12),
            const Text(
              'Device Offline',
              style: TextStyle(color: ClaudeTheme.charcoal),
            ),
          ],
        ),
        content: Text(
          '${device.name} is not currently connected to the server. Please make sure the agent is running on your device.',
          style: TextStyle(color: ClaudeTheme.warmGray),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text(
              'OK',
              style: TextStyle(color: ClaudeTheme.coral),
            ),
          ),
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              _refresh();
            },
            child: const Text(
              'Retry',
              style: TextStyle(color: ClaudeTheme.apricot),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: ClaudeTheme.cream,
      body: SafeArea(
        child: CustomScrollView(
          slivers: [
            _buildHeader(),
            if (_isLoading)
              _buildLoadingState()
            else if (_devices.isEmpty)
              _buildEmptyState()
            else
              _buildDeviceList(),
          ],
        ),
      ),
      floatingActionButton: ScaleTransition(
        scale: _fabScale,
        child: FloatingActionButton(
          onPressed: () => _navigateToBind(context),
          backgroundColor: ClaudeTheme.coral,
          foregroundColor: ClaudeTheme.paperWhite,
          elevation: 8,
          child: const Icon(Icons.add_rounded, size: 28),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return SliverAppBar(
      expandedHeight: 120,
      floating: false,
      pinned: true,
      backgroundColor: ClaudeTheme.cream,
      surfaceTintColor: ClaudeTheme.cream,
      leading: const SizedBox(),
      actions: [
        if (_devices.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(right: 16),
            child: ClaudeIconButton(
              icon: _isRefreshing ? Icons.refresh_rounded : Icons.refresh_rounded,
              backgroundColor: ClaudeTheme.creamLight,
              onPressed: _isRefreshing ? null : _refresh,
            ),
          ),
      ],
      flexibleSpace: FlexibleSpaceBar(
        titlePadding: const EdgeInsets.only(left: 20, bottom: 16),
        title: const Text(
          'Remote Claude',
          style: TextStyle(
            color: ClaudeTheme.charcoal,
            fontSize: 28,
            fontWeight: FontWeight.bold,
            letterSpacing: -0.5,
          ),
        ),
      ),
    );
  }

  Widget _buildLoadingState() {
    return SliverFillRemaining(
      child: Center(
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
            const SizedBox(height: 20),
            Text(
              'Loading devices...',
              style: TextStyle(
                color: ClaudeTheme.stone,
                fontSize: 15,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEmptyState() {
    return SliverFillRemaining(
      child: Center(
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
                  Icons.devices_other_rounded,
                  size: 40,
                  color: ClaudeTheme.latte,
                ),
              ),
              const SizedBox(height: 24),
              const Text(
                'No devices yet',
                style: TextStyle(
                  color: ClaudeTheme.charcoal,
                  fontSize: 22,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Add a device to get started',
                style: TextStyle(
                  color: ClaudeTheme.stone,
                  fontSize: 15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDeviceList() {
    return SliverPadding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 100),
      sliver: SliverList(
        delegate: SliverChildBuilderDelegate(
          (context, index) {
            final device = _devices[index];
            return _buildDeviceCard(device, index);
          },
          childCount: _devices.length,
        ),
      ),
    );
  }

  Widget _buildDeviceCard(Device device, int index) {
    return Consumer<SocketService>(
      builder: (context, socketService, child) {
        final isOnline = _isDeviceOnline(device.deviceId);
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
            onLongPress: () => _showDeleteDialog(device),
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
                  onTap: () => _handleDeviceTap(device),
                  borderRadius: BorderRadius.circular(24),
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Row(
                      children: [
                        // Device icon with online indicator
                        Stack(
                          clipBehavior: Clip.none,
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              decoration: BoxDecoration(
                                color: isOnline
                                    ? ClaudeTheme.creamLight
                                    : ClaudeTheme.sand.withOpacity(0.3),
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Icon(
                                Icons.computer_rounded,
                                size: 26,
                                color: isOnline ? ClaudeTheme.coral : ClaudeTheme.stone,
                              ),
                            ),
                            // Online status dot
                            Positioned(
                              right: -2,
                              top: -2,
                              child: Container(
                                width: 14,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: isOnline ? ClaudeTheme.coral : ClaudeTheme.stone,
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: ClaudeTheme.paperWhite,
                                    width: 2,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(width: 20),

                        // Device info
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                device.name,
                                style: const TextStyle(
                                  color: ClaudeTheme.charcoal,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.3,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Row(
                                children: [
                                  Icon(
                                    isOnline
                                        ? Icons.cloud_rounded
                                        : Icons.cloud_off_rounded,
                                    size: 14,
                                    color: isOnline ? ClaudeTheme.coral : ClaudeTheme.stone,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    isOnline ? 'Online' : 'Offline',
                                    style: TextStyle(
                                      color: isOnline ? ClaudeTheme.coral : ClaudeTheme.stone,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),

                        // Delete button
                        GestureDetector(
                          onTap: () => _showDeleteDialog(device),
                          child: Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: ClaudeTheme.creamLight,
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Icon(
                              Icons.delete_outline_rounded,
                              color: ClaudeTheme.coral,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _navigateToBind(BuildContext context) async {
    final result = await Navigator.push(
      context,
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => const BindScreen(),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          return FadeTransition(
            opacity: animation,
            child: child,
          );
        },
        transitionDuration: ClaudeAnimations.medium,
      ),
    );
    if (result == true) {
      _loadData();
    }
  }

  void _navigateToWorkspaceList(BuildContext context, Device device) async {
    await Storage.setCurrentDevice(device);
    if (context.mounted) {
      Navigator.push(
        context,
        PageRouteBuilder(
          pageBuilder: (context, animation, secondaryAnimation) =>
              WorkspaceListScreen(device: device),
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
  }
}
