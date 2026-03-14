import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../services/storage.dart';
import '../services/socket_service.dart';
import 'file_browser_screen.dart';
import '../theme/claude_theme.dart';
import '../widgets/typewriter_text.dart';

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.device, required this.workspace, this.onBack});

  final Device device;
  final Workspace workspace;
  final VoidCallback? onBack;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _focusNode = FocusNode();
  bool _isLoading = true;
  int _previousMessageCount = 0;
  ClaudeStatus? _previousStatus;  // 追踪上一次的 Claude 状态
  bool _isRefreshing = false;  // 是否正在刷新
  bool _wasProcessing = false;  // 追踪上一次的处理状态

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _setWorkspace();
      // Auto start Claude when entering chat (after workspace is set)
      context.read<SocketService>().startClaude();
      // 初始聚焦输入框
      _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _inputController.dispose();
    _scrollController.dispose();
    _focusNode.dispose();
    // Don't disconnect - keep connection for WorkspaceList
    super.dispose();
  }

  Future<void> _setWorkspace() async {
    // Set the workspace passed in
    await context.read<SocketService>().setWorkspace(widget.workspace);
    await Storage.setCurrentWorkspace(widget.device.deviceId, widget.workspace);
    setState(() => _isLoading = false);
    // 滚动到底部
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToBottom();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final socketService = context.watch<SocketService>();

    // 检测消息数量变化用于滚动
    if (socketService.messages.length > _previousMessageCount) {
      _scrollToBottom();
    }
    _previousMessageCount = socketService.messages.length;

    // 检测 Claude 处理状态变化
    final isProcessing = socketService.isClaudeProcessing;
    if (_wasProcessing && !isProcessing) {
      // 从处理中变为空闲，自动聚焦输入框
      Future.delayed(const Duration(milliseconds: 100), () {
        if (mounted) {
          _focusNode.requestFocus();
        }
      });
    }
    _wasProcessing = isProcessing;

    // 检测 Claude 状态变化用于刷新反馈
    if (_isRefreshing && _previousStatus != null) {
      final currentStatus = socketService.status;
      if (currentStatus != _previousStatus) {
        if (currentStatus == ClaudeStatus.ready || currentStatus == ClaudeStatus.running) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Claude connected'),
              backgroundColor: ClaudeTheme.apricot,
              duration: Duration(seconds: 2),
            ),
          );
          _isRefreshing = false;
        } else if (currentStatus == ClaudeStatus.offline) {
          ScaffoldMessenger.of(context).hideCurrentSnackBar();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Failed to connect to Claude'),
              backgroundColor: ClaudeTheme.coral,
              duration: Duration(seconds: 2),
            ),
          );
          _isRefreshing = false;
        }
      }
    }
    _previousStatus = socketService.status;
  }

  void _scrollToBottom() {
    if (_scrollController.hasClients) {
      Future.delayed(ClaudeAnimations.medium, () {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: ClaudeAnimations.medium,
          curve: ClaudeAnimations.easeOut,
        );
      });
    }
  }

  void _sendMessage() {
    final text = _inputController.text.trim();
    if (text.isEmpty) return;

    final socketService = context.read<SocketService>();

    // Check connection status before sending
    if (!socketService.isConnected) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Not connected to device. Please check your connection.'),
          backgroundColor: ClaudeTheme.coral,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    // Check if device is online
    final deviceStatus = socketService.getDeviceStatus(widget.device.deviceId);
    if (deviceStatus != 'online') {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Device is offline. Cannot send message.'),
          backgroundColor: ClaudeTheme.coral,
          duration: Duration(seconds: 2),
        ),
      );
      return;
    }

    _inputController.clear();
    _scrollToBottom();
    socketService.sendMessage(text);
  }

  void _showClearDialog() {
    showDialog(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: ClaudeTheme.paperWhite,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
        ),
        title: const Text(
          'Clear Messages',
          style: TextStyle(color: ClaudeTheme.charcoal),
        ),
        content: Text(
          'Clear all messages in "${widget.workspace.name}"?',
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
            onPressed: () {
              context.read<SocketService>().clearMessages();
              Navigator.pop(context);
            },
            child: const Text(
              'Clear',
              style: TextStyle(color: ClaudeTheme.coral),
            ),
          ),
        ],
      ),
    );
  }

  void _showDeleteWorkspaceDialog() {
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
              Icons.warning_rounded,
              color: ClaudeTheme.coral,
              size: 24,
            ),
            const SizedBox(width: 12),
            const Text(
              'Delete Workspace',
              style: TextStyle(color: ClaudeTheme.charcoal),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Delete "${widget.workspace.name}"?',
              style: TextStyle(color: ClaudeTheme.charcoal, fontSize: 16),
            ),
            const SizedBox(height: 8),
            Text(
              'Path: ${widget.workspace.path}',
              style: TextStyle(color: ClaudeTheme.stone, fontSize: 13),
            ),
            const SizedBox(height: 12),
            Text(
              'This will delete the workspace and all chat history. This action cannot be undone.',
              style: TextStyle(
                color: ClaudeTheme.coral,
                fontSize: 13,
              ),
            ),
          ],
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
              Navigator.pop(context);
              await _deleteWorkspace();
            },
            child: const Text(
              'Delete',
              style: TextStyle(color: ClaudeTheme.coral),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _deleteWorkspace() async {
    try {
      // Remove workspace from storage
      await Storage.removeWorkspace(widget.device.deviceId, widget.workspace.id);

      // Go back to workspace list
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to delete workspace: $e'),
            backgroundColor: ClaudeTheme.coral,
          ),
        );
      }
    }
  }

  void _showMoreMenu() {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (context) => Container(
        decoration: BoxDecoration(
          color: ClaudeTheme.paperWhite,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 8),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: ClaudeTheme.sand,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 16),
              _buildMenuOption(
                icon: Icons.delete_sweep_rounded,
                title: 'Clear Messages',
                subtitle: 'Clear all chat messages',
                onTap: () {
                  Navigator.pop(context);
                  _showClearDialog();
                },
              ),
              _buildMenuOption(
                icon: Icons.folder_delete_rounded,
                title: 'Delete Workspace',
                subtitle: 'Delete workspace and history',
                color: ClaudeTheme.coral,
                onTap: () {
                  Navigator.pop(context);
                  _showDeleteWorkspaceDialog();
                },
              ),
              const SizedBox(height: 16),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMenuOption({
    required IconData icon,
    required String title,
    String? subtitle,
    Color? color,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      canRequestFocus: false,
      splashColor: Colors.transparent,
      focusColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        child: Row(
          children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: color != null
                    ? (color ?? ClaudeTheme.coral).withOpacity(0.1)
                    : ClaudeTheme.creamLight,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: 20,
                color: color ?? ClaudeTheme.charcoal,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: color ?? ClaudeTheme.charcoal,
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle,
                      style: TextStyle(
                        color: ClaudeTheme.stone,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: ClaudeTheme.stone,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final socketService = context.watch<SocketService>();

    return Scaffold(
      backgroundColor: ClaudeTheme.cream,
      body: Column(
        children: [
          _buildHeader(socketService),
          Expanded(
            child: _isLoading ? _buildLoadingState() : _buildBody(socketService),
          ),
          _buildInputArea(),
        ],
      ),
    );
  }

  Widget _buildHeader(SocketService socketService) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
      decoration: BoxDecoration(
        color: ClaudeTheme.paperWhite,
        border: const Border(
          bottom: BorderSide(color: ClaudeTheme.sand, width: 1),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Row(
          children: [
            IconButton(
              icon: const Icon(
                Icons.arrow_back_ios_new_rounded,
                color: ClaudeTheme.charcoal,
              ),
              onPressed: () {
                if (widget.onBack != null) {
                  widget.onBack!();
                }
                Navigator.pop(context);
              },
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.workspace.path,
                style: const TextStyle(
                  color: ClaudeTheme.charcoal,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
                overflow: TextOverflow.ellipsis,
                maxLines: 1,
              ),
            ),
            const Spacer(),
            InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (context) => FileBrowserScreen(
                    workspace: widget.workspace,
                  ),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ClaudeTheme.creamLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.folder_open_rounded,
                  size: 22,
                  color: ClaudeTheme.apricot,
                ),
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: () {
                setState(() => _isRefreshing = true);
                final socketService = context.read<SocketService>();
                socketService.startClaude();
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Reconnecting to Claude...'),
                    duration: Duration(seconds: 3),
                  ),
                );
              },
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ClaudeTheme.creamLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.refresh_rounded,
                  size: 22,
                  color: ClaudeTheme.warmGray,
                ),
              ),
            ),
            const SizedBox(width: 4),
            InkWell(
              onTap: _showMoreMenu,
              child: Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: ClaudeTheme.creamLight,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.more_vert_rounded,
                  size: 22,
                  color: ClaudeTheme.charcoal,
                ),
              ),
            ),
          ],
        ),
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

  Widget _buildBody(SocketService socketService) {
    // Build message list with background hint
    return Stack(
      children: [
        _buildMessageList(socketService),
        // Background hint (only show when no messages)
        if (socketService.messages.isEmpty)
          _buildBackgroundHint(socketService),
      ],
    );
  }

  Widget _buildBackgroundHint(SocketService socketService) {
    final isConnected = socketService.isConnected;
    final claudeStatus = socketService.status;

    String message;

    if (!isConnected) {
      message = 'Waiting for connection...';
    } else if (claudeStatus == ClaudeStatus.offline) {
      message = 'Claude is offline';
    } else {
      message = 'No messages yet';
    }

    return Positioned.fill(
      child: Center(
        child: Opacity(
          opacity: 0.4,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                Icons.chat_bubble_outline_rounded,
                size: 64,
                color: ClaudeTheme.stone,
              ),
              const SizedBox(height: 16),
              Text(
                message,
                style: const TextStyle(
                  color: ClaudeTheme.stone,
                  fontSize: 16,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildMessageList(SocketService socketService) {
    return ListView.builder(
      controller: _scrollController,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      itemCount: socketService.messages.length,
      itemBuilder: (context, index) {
        final message = socketService.messages[index];
        final isUser = message['isUser'] == true;
        final messageType = message['messageType'] ?? 'output';
        final toolEvent = message['toolEvent'];

        // 用户消息
        if (isUser) {
          return _buildUserMessage(message);
        }

        // 工具事件（旧格式）
        if (toolEvent != null) {
          return _buildToolEventCard(toolEvent);
        }

        // 工具执行状态（新格式）
        if (messageType == 'tool_action') {
          return _buildToolActionCard(message);
        }

        // 思考中/思考增量/思考中断消息
        if (messageType == 'thinking' || messageType == 'thinking_delta' ||
            messageType == 'thinking_complete' || messageType == 'thinking_aborted') {
          return _buildThinkingMessage(message);
        }

        // 最终消息或普通输出
        return _buildAssistantMessage(message);
      },
    );
  }

  // 用户消息
  Widget _buildUserMessage(Map<String, dynamic> message) {
    return Align(
      alignment: Alignment.centerRight,
      child: AnimatedContainer(
        duration: ClaudeAnimations.fast,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: ClaudeTheme.coral,
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: SelectableText(
          message['text'] ?? '',
          style: const TextStyle(
            color: ClaudeTheme.paperWhite,
            fontSize: 15,
            height: 1.4,
          ),
          cursorColor: ClaudeTheme.paperWhite,
          selectionColor: Colors.white.withOpacity(0.2),
        ),
      ),
    );
  }

  // 助手消息（最终结果）
  Widget _buildAssistantMessage(Map<String, dynamic> message) {
    final messageType = message['messageType'] ?? 'output';
    final text = message['text'] ?? '';

    return Align(
      alignment: Alignment.centerLeft,
      child: AnimatedContainer(
        duration: ClaudeAnimations.fast,
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
        decoration: BoxDecoration(
          color: ClaudeTheme.vanilla,
          borderRadius: const BorderRadius.all(Radius.circular(20)),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.05),
              blurRadius: 8,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: messageType == 'final'
            ? TypewriterText(
                text: text,
                style: const TextStyle(
                  color: ClaudeTheme.charcoal,
                  fontSize: 15,
                  height: 1.4,
                ),
                isComplete: true,
                isThinking: false,
              )
            : MarkdownBody(
                data: text,
                selectable: true,
                styleSheet: MarkdownStyleSheet(
                  p: const TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 15,
                    height: 1.4,
                  ),
                  code: const TextStyle(
                    fontFamily: 'monospace',
                    backgroundColor: ClaudeTheme.creamLight,
                    color: ClaudeTheme.charcoal,
                  ),
                  codeblockDecoration: BoxDecoration(
                    color: ClaudeTheme.creamLight,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  blockquote: TextStyle(
                    color: ClaudeTheme.charcoal.withOpacity(0.7),
                    fontStyle: FontStyle.italic,
                  ),
                  listBullet: const TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 15,
                  ),
                  h1: const TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    height: 1.3,
                  ),
                  h2: const TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 19,
                    fontWeight: FontWeight.bold,
                    height: 1.3,
                  ),
                  h3: const TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    height: 1.3,
                  ),
                  strong: const TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontWeight: FontWeight.bold,
                  ),
                  em: TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontStyle: FontStyle.italic,
                  ),
                  a: TextStyle(
                    color: ClaudeTheme.apricot,
                    decoration: TextDecoration.underline,
                  ),
                ),
              ),
      ),
    );
  }

  // 思考中消息（显示流式文本，可折叠）
  Widget _buildThinkingMessage(Map<String, dynamic> message) {
    final text = (message['text'] ?? '') as String;
    final messageType = message['messageType'] ?? 'thinking';
    final isComplete = messageType == 'thinking_complete';
    final isAborted = messageType == 'thinking_aborted';
    final isCollapsed = message['collapsed'] ?? false;
    final messageId = message['id']?.toString() ?? '';

    final lineCount = text.split('\n').where((l) => l.trim().isNotEmpty).length;

    return GestureDetector(
      onTap: () {
        if (isComplete || isAborted) {
          context.read<SocketService>().toggleCollapse(messageId);
        }
      },
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: ClaudeAnimations.fast,
        margin: const EdgeInsets.only(bottom: 8),
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: isCollapsed ? 8 : 12,
        ),
        decoration: BoxDecoration(
          color: isAborted ? ClaudeTheme.creamLight.withOpacity(0.6) : ClaudeTheme.creamLight,
          borderRadius: const BorderRadius.all(Radius.circular(16)),
          border: Border.all(
            color: isAborted
                ? ClaudeTheme.stone.withOpacity(0.4)
                : (isComplete ? ClaudeTheme.sand : ClaudeTheme.vanilla),
            width: 1,
          ),
        ),
        child: isCollapsed
            ? // 折叠状态
            Row(
                children: [
                  Icon(
                    isAborted || isComplete ? Icons.expand_more : Icons.psychology_rounded,
                  size: 16,
                  color: ClaudeTheme.stone,
                ),
                  const SizedBox(width: 8),
                  Text(
                    isAborted
                        ? (text.isEmpty ? 'Interrupted' : 'Interrupted ($lineCount lines)')
                        : (isComplete ? 'Thinking ($lineCount lines)' : 'Thinking...'),
                    style: const TextStyle(
                      color: ClaudeTheme.stone,
                      fontSize: 12,
                      fontStyle: FontStyle.italic,
                    ),
                  ),
                ],
              )
            : // 展开状态
            Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (!isComplete && !isAborted)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          valueColor: const AlwaysStoppedAnimation(ClaudeTheme.apricot),
                        ),
                      ),
                    ),
                  if (!isComplete && !isAborted) const SizedBox(width: 10),
                  if (isAborted)
                    Icon(
                      Icons.stop_circle_rounded,
                      size: 16,
                      color: ClaudeTheme.stone,
                    ),
                  if (isAborted) const SizedBox(width: 10),
                  if (isComplete)
                    Icon(
                      Icons.expand_less,
                      size: 16,
                      color: ClaudeTheme.stone,
                    ),
                  if (isComplete) const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (!isComplete && !isAborted)
                          const Text(
                            'Claude is thinking...',
                            style: TextStyle(
                              color: ClaudeTheme.stone,
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        if (isAborted)
                          const Text(
                            'Thinking interrupted',
                            style: TextStyle(
                              color: ClaudeTheme.stone,
                              fontSize: 12,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        if (text.isNotEmpty)
                          TypewriterText(
                            text: text,
                            style: TextStyle(
                              color: (isComplete || isAborted) ? ClaudeTheme.charcoal : ClaudeTheme.warmGray,
                              fontSize: 14,
                              height: 1.4,
                            ),
                            isComplete: isComplete || isAborted,
                            isThinking: !isComplete && !isAborted,
                          ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  // 工具执行卡片（可折叠）
  Widget _buildToolActionCard(Map<String, dynamic> message) {
    final tool = message['tool'] ?? 'Unknown';
    final status = message['status'] ?? 'start';
    final details = message['details']?.toString();
    final result = message['result']?.toString();
    final isCollapsed = message['collapsed'] ?? false;
    final messageId = message['id']?.toString() ?? '';
    final isComplete = status == 'complete';

    IconData icon;
    Color color;
    String title;

    // 使用工具名称作为标题前缀，更清晰
    switch (tool) {
      case 'Bash':
        icon = Icons.terminal_rounded;
        color = ClaudeTheme.apricot;
        title = 'Bash';
        break;
      case 'Read':
        icon = Icons.insert_drive_file_rounded;
        color = ClaudeTheme.tangerine;
        title = 'Read';
        break;
      case 'Edit':
        icon = Icons.edit_rounded;
        color = ClaudeTheme.coral;
        title = 'Edit';
        break;
      case 'Write':
        icon = Icons.save_rounded;
        color = ClaudeTheme.tangerine;
        title = 'Write';
        break;
      case 'Glob':
        icon = Icons.search_rounded;
        color = ClaudeTheme.stone;
        title = 'Glob';
        break;
      case 'Grep':
        icon = Icons.find_in_page_rounded;
        color = ClaudeTheme.stone;
        title = 'Grep';
        break;
      case 'LS':
        icon = Icons.folder_open_rounded;
        color = ClaudeTheme.apricot;
        title = 'LS';
        break;
      default:
        icon = Icons.build_rounded;
        color = ClaudeTheme.stone;
        title = tool;
    }

    final isStart = status == 'start';
    final isError = status == 'error';
    final isAborted = status == 'aborted';

    return GestureDetector(
      onTap: () {
        if (isComplete || isAborted) {
          context.read<SocketService>().toggleCollapse(messageId);
        }
      },
      behavior: HitTestBehavior.opaque,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: EdgeInsets.symmetric(
          horizontal: 16,
          vertical: isCollapsed ? 8 : 12,
        ),
        decoration: BoxDecoration(
          color: ClaudeTheme.paperWhite,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isError
                ? ClaudeTheme.coral.withOpacity(0.3)
                : isAborted
                    ? ClaudeTheme.stone.withOpacity(0.4)
                    : isComplete
                        ? ClaudeTheme.vanilla
                        : ClaudeTheme.sand,
            width: 1,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.03),
              blurRadius: 4,
              offset: const Offset(0, 1),
            ),
          ],
        ),
        child: isCollapsed
            ? // 折叠状态 - 只显示一行
            Row(
                children: [
                  Icon(
                    isComplete || isAborted ? Icons.expand_more : icon,
                    size: 16,
                    color: isComplete || isAborted ? ClaudeTheme.stone : color,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _formatToolTitle(title, details, isComplete, isError, isAborted),
                      style: TextStyle(
                        color: ClaudeTheme.charcoal,
                        fontSize: 12,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              )
            : // 展开状态 - 显示完整内容
            Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: color.withOpacity(0.1),
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          isError
                              ? Icons.error_rounded
                              : isAborted
                                  ? Icons.stop_circle_rounded
                                  : isComplete
                                      ? Icons.check_circle_rounded
                                      : icon,
                          size: 16,
                          color: isError
                              ? ClaudeTheme.coral
                              : isAborted
                                  ? ClaudeTheme.stone
                                  : isComplete
                                      ? ClaudeTheme.apricot
                                      : color,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _formatToolTitle(title, details, isComplete, isError, isAborted),
                              style: TextStyle(
                                color: ClaudeTheme.charcoal,
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isStart)
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation(color),
                          ),
                        ),
                      if (isComplete || isAborted)
                        Icon(
                          Icons.expand_less,
                          size: 16,
                          color: ClaudeTheme.stone,
                        ),
                    ],
                  ),
                  // 显示结果（如果有）
                  if (isComplete && result != null && result.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: ClaudeTheme.creamLight,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          result,
                          style: TextStyle(
                            color: ClaudeTheme.charcoal,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                          maxLines: 5,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  // 格式化工具标题
  String _formatToolTitle(String tool, String? details, bool isComplete, bool isError, [bool isAborted = false]) {
    final baseTitle = details != null && details.isNotEmpty
        ? '$tool: $details'
        : tool;

    if (isError) {
      return '$baseTitle (failed)';
    } else if (isAborted) {
      return '$baseTitle (interrupted)';
    } else if (isComplete) {
      return '$baseTitle ✓';
    }
    return baseTitle;
  }

  // 工具事件卡片（旧格式，保留兼容）
  Widget _buildToolEventCard(Map<String, dynamic> toolEvent) {
    final type = toolEvent['type'] ?? '';
    final tool = toolEvent['tool'] ?? 'Unknown';

    // 根据工具类型选择图标
    IconData icon;
    Color color;
    String title;
    String? subtitle;

    switch (tool) {
      case 'Bash':
        icon = Icons.terminal_rounded;
        color = ClaudeTheme.apricot;
        title = 'Bash';
        break;
      case 'Read':
        icon = Icons.insert_drive_file_rounded;
        color = ClaudeTheme.tangerine;
        title = 'Read';
        break;
      case 'Edit':
        icon = Icons.edit_rounded;
        color = ClaudeTheme.coral;
        title = 'Edit';
        break;
      case 'Write':
        icon = Icons.save_rounded;
        color = ClaudeTheme.tangerine;
        title = 'Write';
        break;
      case 'Glob':
        icon = Icons.search_rounded;
        color = ClaudeTheme.stone;
        title = 'Glob';
        break;
      case 'Grep':
        icon = Icons.find_in_page_rounded;
        color = ClaudeTheme.stone;
        title = 'Grep';
        break;
      case 'LS':
        icon = Icons.folder_open_rounded;
        color = ClaudeTheme.apricot;
        title = 'LS';
        break;
      default:
        icon = Icons.build_rounded;
        color = ClaudeTheme.stone;
        title = tool;
    }

    final isComplete = type == 'tool_complete';

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: ClaudeTheme.paperWhite,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isComplete ? ClaudeTheme.vanilla : ClaudeTheme.sand,
          width: 1,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.03),
            blurRadius: 4,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withOpacity(0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(
              isComplete ? Icons.check_circle_rounded : icon,
              size: 18,
              color: isComplete ? ClaudeTheme.apricot : color,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isComplete ? '$title completed' : title,
                  style: TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 14,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle,
                    style: TextStyle(
                      color: ClaudeTheme.stone,
                      fontSize: 12,
                    ),
                  ),
              ],
            ),
          ),
          if (!isComplete)
            SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation(color),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildInputArea() {
    final socketService = context.watch<SocketService>();
    final isConnected = socketService.isConnected;
    final isProcessing = socketService.isClaudeProcessing;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      child: SafeArea(
        top: false,
        bottom: false,
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: _inputController,
                focusNode: _focusNode,
                style: const TextStyle(
                  color: ClaudeTheme.charcoal,
                  fontSize: 15,
                ),
                enabled: isConnected && !isProcessing,
                decoration: InputDecoration(
                  hintText: !isConnected
                      ? 'Connecting...'
                      : isProcessing
                          ? 'Claude is thinking...'
                          : 'Message Claude...',
                  hintStyle: TextStyle(
                    color: ClaudeTheme.stone.withOpacity(0.5),
                    fontSize: 15,
                  ),
                  filled: true,
                  fillColor: ClaudeTheme.creamLight,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(color: ClaudeTheme.apricot, width: 2),
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 12,
                  ),
                ),
                onSubmitted: (_) => _sendMessage(),
              ),
            ),
            const SizedBox(width: 12),
            Container(
              height: 48,
              width: 48,
              decoration: BoxDecoration(
                color: isConnected && !isProcessing
                    ? ClaudeTheme.coral
                    : ClaudeTheme.stone,
                shape: BoxShape.circle,
                boxShadow: isConnected && !isProcessing
                    ? [
                        BoxShadow(
                          color: ClaudeTheme.coral.withOpacity(0.3),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: IconButton(
                icon: Icon(
                  isProcessing ? Icons.stop_rounded : Icons.send_rounded,
                  size: 20,
                ),
                color: ClaudeTheme.paperWhite,
                onPressed: isConnected
                    ? () {
                        if (isProcessing) {
                          socketService.stopClaude();
                        } else {
                          _sendMessage();
                        }
                      }
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
