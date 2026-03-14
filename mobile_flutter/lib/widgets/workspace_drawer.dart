import 'package:flutter/material.dart';
import '../services/storage.dart';
import '../theme/claude_theme.dart';
import '../screens/workspace_selector_screen.dart';

class WorkspaceDrawer extends StatefulWidget {
  const WorkspaceDrawer({
    super.key,
    required this.deviceId,
    required this.currentWorkspace,
    required this.onWorkspaceSelected,
    required this.onAddWorkspace,
  });

  final String deviceId;
  final Workspace? currentWorkspace;
  final void Function(Workspace) onWorkspaceSelected;
  final void Function() onAddWorkspace;

  @override
  State<WorkspaceDrawer> createState() => _WorkspaceDrawerState();
}

class _WorkspaceDrawerState extends State<WorkspaceDrawer> {
  List<Workspace> _workspaces = [];
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _loadWorkspaces();
  }

  Future<void> _loadWorkspaces() async {
    final workspaces = await Storage.getWorkspaces(widget.deviceId);
    setState(() {
      _workspaces = workspaces;
      _isLoading = false;
    });
  }

  void _handleWorkspaceSelected(Workspace workspace) {
    widget.onWorkspaceSelected(workspace);
    Navigator.pop(context);
  }

  void _handleAddWorkspace() {
    Navigator.pop(context);
    widget.onAddWorkspace();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: MediaQuery.of(context).size.width * 0.8,
      height: double.infinity,
      color: ClaudeTheme.cream,
      child: SafeArea(
        child: Column(
          children: [
            _buildHeader(),
            const SizedBox(height: 8),
            Expanded(
              child: _isLoading
                  ? _buildLoadingState()
                  : _workspaces.isEmpty
                      ? _buildEmptyState()
                      : _buildWorkspaceList(),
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
          Icon(
            Icons.workspaces_rounded,
            color: ClaudeTheme.coral,
            size: 24,
          ),
          const SizedBox(width: 12),
          const Expanded(
            child: Text(
              'Workspaces',
              style: TextStyle(
                color: ClaudeTheme.charcoal,
                fontSize: 20,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.3,
              ),
            ),
          ),
          InkWell(
            onTap: () => Navigator.pop(context),
            borderRadius: BorderRadius.circular(12),
            child: Container(
              padding: const EdgeInsets.all(8),
              child: Icon(
                Icons.close_rounded,
                size: 22,
                color: ClaudeTheme.stone,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLoadingState() {
    return const Center(
      child: CircularProgressIndicator(
        strokeWidth: 2.5,
        valueColor: AlwaysStoppedAnimation(ClaudeTheme.coral),
      ),
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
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
              'No workspaces yet',
              style: TextStyle(
                color: ClaudeTheme.charcoal,
                fontSize: 18,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Create a workspace to start chatting',
              style: TextStyle(
                color: ClaudeTheme.stone,
                fontSize: 14,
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
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      itemCount: _workspaces.length,
      itemBuilder: (context, index) {
        final workspace = _workspaces[index];
        final isSelected = widget.currentWorkspace?.id == workspace.id;

        return TweenAnimationBuilder<double>(
          tween: Tween(begin: 0.0, end: 1.0),
          duration: ClaudeAnimations.fast,
          curve: ClaudeAnimations.easeOut,
          builder: (context, value, child) {
            return Transform.translate(
              offset: Offset(-0.2 * (1 - value), 0),
              child: Opacity(
                opacity: value,
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: child,
                ),
              ),
            );
          },
          child: _buildWorkspaceItem(workspace, isSelected),
        );
      },
    );
  }

  Widget _buildWorkspaceItem(Workspace workspace, bool isSelected) {
    return AnimatedContainer(
      duration: ClaudeAnimations.fast,
      decoration: BoxDecoration(
        color: isSelected ? ClaudeTheme.vanilla : ClaudeTheme.paperWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected ? ClaudeTheme.coral : Colors.transparent,
          width: 2,
        ),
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
          onTap: () => _handleWorkspaceSelected(workspace),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: isSelected
                        ? ClaudeTheme.coral.withOpacity(0.1)
                        : ClaudeTheme.creamLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    Icons.folder_rounded,
                    color: isSelected ? ClaudeTheme.coral : ClaudeTheme.apricot,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        workspace.name,
                        style: TextStyle(
                          color: isSelected ? ClaudeTheme.coral : ClaudeTheme.charcoal,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        workspace.path,
                        style: TextStyle(
                          color: ClaudeTheme.stone,
                          fontSize: 12,
                          fontFamily: 'monospace',
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (isSelected)
                  Icon(
                    Icons.check_circle_rounded,
                    color: ClaudeTheme.coral,
                    size: 20,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter() {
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
        child: InkWell(
          onTap: _handleAddWorkspace,
          borderRadius: BorderRadius.circular(16),
          child: Container(
            height: 52,
            decoration: BoxDecoration(
              color: ClaudeTheme.coral,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.add_rounded,
                  color: ClaudeTheme.paperWhite,
                  size: 22,
                ),
                const SizedBox(width: 8),
                const Text(
                  'New Workspace',
                  style: TextStyle(
                    color: ClaudeTheme.paperWhite,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
