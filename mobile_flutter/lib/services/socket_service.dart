import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;
import 'config.dart';
import 'storage.dart';

enum ClaudeStatus { offline, ready, running, stopped }

class SocketService extends ChangeNotifier {
  io.Socket? _socket;
  ClaudeStatus _status = ClaudeStatus.offline;
  final List<Map<String, dynamic>> _messages = [];
  final Map<String, dynamic> _fileTree = {};
  String? _fileContent;
  String? _fileError;
  String? _fileMimeType;  // 文件 MIME 类型
  bool _fileIsBase64 = false;  // 是否为 base64 编码（图片）
  bool _fileCompressed = false;  // 是否已压缩
  int? _fileOriginalSize;  // 原始文件大小
  String? _currentDeviceId;
  Workspace? _currentWorkspace;
  bool _hasError = false;
  String? _errorMessage;
  bool _isClaudeProcessing = false;

  // Store device status for all devices
  final Map<String, String> _deviceStatus = {};

  // Track if listeners are registered
  bool _listenersRegistered = false;

  // Message ID counter to ensure uniqueness
  int _messageIdCounter = 0;

  // Callbacks for device info updates
  final List<void Function(Map<String, dynamic>)> _onDeviceInfoUpdateCallbacks = [];

  // Root path changed data
  Map<String, dynamic>? _rootPathChangedData;

  ClaudeStatus get status => _status;
  List<Map<String, dynamic>> get messages => _messages;
  Map<String, dynamic> get fileTree => _fileTree;
  String? get fileContent => _fileContent;
  String? get fileError => _fileError;
  String? get fileMimeType => _fileMimeType;
  bool get fileIsBase64 => _fileIsBase64;
  bool get fileCompressed => _fileCompressed;
  int? get fileOriginalSize => _fileOriginalSize;
  set fileContent(String? value) {
    _fileContent = value;
  }
  bool get isConnected => _socket?.connected ?? false;
  bool get hasError => _hasError;
  String? get errorMessage => _errorMessage;
  String? get currentDeviceId => _currentDeviceId;
  Workspace? get currentWorkspace => _currentWorkspace;
  bool get isClaudeProcessing => _isClaudeProcessing;
  Map<String, dynamic>? get rootPathChangedData => _rootPathChangedData;

  // Get device status (for HomeScreen)
  String? getDeviceStatus(String deviceId) => _deviceStatus[deviceId];
  Map<String, String> get allDeviceStatus => Map.unmodifiable(_deviceStatus);

  // Register event listeners once
  void _registerListeners() {
    if (_listenersRegistered || _socket == null) return;

    _socket!.on('connect', (_) {
      debugPrint('✅ Socket connected');
    });

    _socket!.on('device_status_changed', (data) {
      debugPrint('📱 Received device_status_changed: $data');
      final deviceId = data['deviceId'] as String?;
      final status = data['status'] as String?;
      if (deviceId != null && status != null) {
        _deviceStatus[deviceId] = status;
        debugPrint('📱 Device $deviceId status updated to $status');
        notifyListeners();
      }
    });

    _socket!.on('device_info_updated', (data) {
      debugPrint('📱 Received device_info_updated: $data');
      // 设备信息更新（如设备名），触发UI刷新
      notifyListeners();
      // Notify all registered callbacks
      for (final callback in _onDeviceInfoUpdateCallbacks) {
        callback(data as Map<String, dynamic>);
      }
    });

    _socket!.on('mobile:joined', (data) async {
      debugPrint('✅ Received mobile:joined event: $data');
      _currentDeviceId = data['deviceId'];
      _status = stringToStatus(data['status'] ?? 'offline');
      debugPrint('✅ Set current device ID to: $_currentDeviceId');
      notifyListeners();
    });

    _socket!.on('claude_output', (data) async {
      final type = data['type']?.toString() ?? 'output';
      final requestId = data['requestId']?.toString();

      // 处理不同类型的消息
      if (type == 'thinking_start') {
        // 开始思考 - 添加一个思考中的消息
        final message = {
          'id': _generateMessageId(),
          'text': '',
          'isUser': false,
          'timestamp': DateTime.now().toIso8601String(),
          'messageType': 'thinking',
          'requestId': requestId,
        };
        _messages.add(message);
        notifyListeners();
      } else if (type == 'thinking_delta') {
        // 思考文本增量 - 更新匹配 requestId 的 thinking 消息
        final deltaText = data['data']?.toString() ?? '';
        debugPrint('[Mobile] Received thinking_delta (requestId: $requestId): "${deltaText.substring(0, deltaText.length > 50 ? 50 : deltaText.length)}..."');
        // 从后往前查找匹配的 thinking 消息
        int foundIndex = -1;
        for (int i = _messages.length - 1; i >= 0; i--) {
          final msg = _messages[i];
          final msgType = msg['messageType'] ?? 'output';
          final msgRequestId = msg['requestId']?.toString();
          if ((msgType == 'thinking' || msgType == 'thinking_delta') &&
              msgRequestId == requestId) {
            foundIndex = i;
            break;
          }
        }

        if (foundIndex >= 0) {
          // 更新现有消息
          _messages[foundIndex] = {
            ..._messages[foundIndex],
            'text': (_messages[foundIndex]['text'] ?? '') + deltaText,
            'messageType': 'thinking_delta',
          };
          notifyListeners();
        } else {
          // 没有找到匹配的消息，创建新的
          debugPrint('[Mobile] No matching thinking message found, creating new one');
          final message = {
            'id': _generateMessageId(),
            'text': deltaText,
            'isUser': false,
            'timestamp': DateTime.now().toIso8601String(),
            'messageType': 'thinking_delta',
            'requestId': requestId,
          };
          _messages.add(message);
          notifyListeners();
        }
      } else if (type == 'thinking_end') {
        // 思考结束 - 将思考消息标记为完成
        final lastIndex = _messages.length - 1;
        if (lastIndex >= 0) {
          final lastMessage = _messages[lastIndex];
          final lastRequestId = lastMessage['requestId']?.toString();
          if (lastRequestId == requestId) {
            _messages[lastIndex] = {
              ...lastMessage,
              'messageType': 'thinking_complete',
            };
            notifyListeners();
          }
        }
      } else if (type == 'thinking_aborted') {
        // 思考被打断 - 将思考消息标记为已中断，保留内容
        if (requestId != null) {
          for (int i = _messages.length - 1; i >= 0; i--) {
            final msg = _messages[i];
            final msgRequestId = msg['requestId']?.toString();
            final msgType = msg['messageType'] ?? 'output';

            if (msgRequestId == requestId) {
              if (msgType == 'thinking' || msgType == 'thinking_delta' || msgType == 'thinking_complete') {
                // 将thinking消息标记为中断
                _messages[i] = {
                  ...msg,
                  'messageType': 'thinking_aborted',
                  'aborted': true,
                };
              } else if (msgType == 'tool_action') {
                // 工具执行消息也标记为中断
                final status = msg['status']?.toString() ?? 'start';
                if (status == 'start') {
                  _messages[i] = {
                    ...msg,
                    'status': 'aborted',
                  };
                }
              }
            }
          }
        }
        _isClaudeProcessing = false;
        notifyListeners();
      } else if (type == 'final') {
        // 最终结果 - 自动折叠之前的思考和行动消息
        final text = data['data']?.toString() ?? '';
        debugPrint('[Mobile] Received final (requestId: $requestId)');
        debugPrint('[Mobile] Final text length: ${text.length} characters');
        debugPrint('[Mobile] Final text (first 200 chars): ${text.substring(0, text.length > 200 ? 200 : text.length)}');
        debugPrint('[Mobile] Final text (last 200 chars): ${text.substring(text.length > 200 ? text.length - 200 : 0)}');

        // 将最后的 thinking 消息标记为完成
        final lastIndex = _messages.length - 1;
        if (lastIndex >= 0) {
          final lastMessage = _messages[lastIndex];
          final lastRequestId = lastMessage['requestId']?.toString();
          final lastType = lastMessage['messageType'] ?? 'output';
          if (lastRequestId == requestId &&
              (lastType == 'thinking' || lastType == 'thinking_delta')) {
            _messages[lastIndex] = {
              ...lastMessage,
              'messageType': 'thinking_complete',
            };
          }
        }

        // 折叠之前的 thinking 和 tool_action 消息
        for (int i = 0; i < _messages.length; i++) {
          final msg = _messages[i];
          final msgRequestId = msg['requestId']?.toString();
          final msgType = msg['messageType'] ?? 'output';
          if (msgRequestId == requestId &&
              (msgType == 'thinking' || msgType == 'thinking_delta' ||
               msgType == 'thinking_complete' || msgType == 'tool_action')) {
            _messages[i] = {
              ...msg,
              'collapsed': true,  // 自动折叠
            };
          }
        }

        // 添加最终消息
        final message = {
          'id': _generateMessageId(),
          'text': text,
          'isUser': false,
          'timestamp': DateTime.now().toIso8601String(),
          'messageType': 'final',
          'requestId': requestId,
        };
        _messages.add(message);
        notifyListeners();

        // 保存到存储
        if (_currentDeviceId != null && _currentWorkspace != null) {
          await Storage.addMessage(_currentDeviceId!, _currentWorkspace!.id, message);
        }

        // 处理完成，重置状态
        _isClaudeProcessing = false;
        notifyListeners();
      } else if (type == 'tool_action') {
        // 工具执行状态 - 每个状态都创建独立卡片
        final message = {
          'id': _generateMessageId(),
          'text': '',
          'isUser': false,
          'timestamp': DateTime.now().toIso8601String(),
          'messageType': 'tool_action',
          'tool': data['tool']?.toString() ?? '',
          'status': data['status']?.toString() ?? 'start',
          'details': data['details']?.toString(),  // 工具详情
          'result': data['result']?.toString(),    // 工具结果
          'requestId': requestId,
        };
        _messages.add(message);
        notifyListeners();
      } else if (type == 'error') {
        // 错误消息
        final message = {
          'id': _generateMessageId(),
          'text': data['data']?.toString() ?? '',
          'isUser': false,
          'timestamp': DateTime.now().toIso8601String(),
          'messageType': 'error',
        };
        _messages.add(message);
        notifyListeners();
      } else {
        // 普通输出（兼容旧逻辑）
        final message = {
          'id': _generateMessageId(),
          'text': data['data']?.toString() ?? '',
          'isUser': false,
          'timestamp': DateTime.now().toIso8601String(),
          'messageType': 'output',
        };
        _messages.add(message);
        notifyListeners();

        if (_currentDeviceId != null && _currentWorkspace != null) {
          await Storage.addMessage(_currentDeviceId!, _currentWorkspace!.id, message);
        }
      }
    });

    _socket!.on('claude_status', (data) {
      _status = stringToStatus(data['status'] ?? 'offline');
      notifyListeners();
    });

    _socket!.on('file_tree', (data) {
      _fileTree.clear();
      _fileTree.addAll(data['tree'] ?? {});
      notifyListeners();
    });

    _socket!.on('file_content', (data) {
      if (data['error'] != null) {
        // 文件读取错误
        _fileContent = null;
        _fileError = data['error'].toString();
        _fileMimeType = null;
        _fileIsBase64 = false;
        _fileCompressed = false;
        _fileOriginalSize = null;
      } else {
        _fileContent = data['content'];
        _fileError = null;
        _fileMimeType = data['mimeType']?.toString();
        _fileIsBase64 = data['isBase64'] == true;
        _fileCompressed = data['compressed'] == true;
        _fileOriginalSize = data['originalSize'] as int?;
      }
      notifyListeners();
    });

    _socket!.on('tool_use', (data) {
      // 工具使用事件 - 添加到消息列表
      final message = {
        'id': _generateMessageId(),
        'text': '',
        'isUser': false,
        'timestamp': DateTime.now().toIso8601String(),
        'toolEvent': data,  // 存储工具事件
      };
      _messages.add(message);
      notifyListeners();

      if (_currentDeviceId != null && _currentWorkspace != null) {
        Storage.addMessage(_currentDeviceId!, _currentWorkspace!.id, message);
      }
    });

    _socket!.on('error', (data) {
      debugPrint('❌ Socket error: ${data['message']}');
      _hasError = true;
      _errorMessage = data['message']?.toString() ?? 'Connection error';
      notifyListeners();
    });

    _socket!.on('disconnect', (_) {
      debugPrint('❌ Socket disconnected');
      _status = ClaudeStatus.offline;
      notifyListeners();
    });

    _socket!.on('connect_error', (data) {
      debugPrint('❌ Connection error: $data');
      _hasError = true;
      _errorMessage = 'Failed to connect to server';
      notifyListeners();
    });

    // Root path changed on agent
    _socket!.on('root_path_changed', (data) {
      debugPrint('⚠️ Agent root path changed: ${data['oldPath']} → ${data['newPath']}');
      // Store this info for the UI to handle
      _rootPathChangedData = Map<String, dynamic>.from(data);
      notifyListeners();
    });

    _listenersRegistered = true;
    debugPrint('✅ Socket listeners registered');
  }

  // Connect to server (for status updates, without joining a device)
  Future<void> connectForStatusUpdates() async {
    try {
      if (_socket != null && _socket!.connected) {
        debugPrint('♻️ Already connected to server');
        return;
      }

      // Disconnect old socket if exists
      if (_socket != null) {
        debugPrint('🔄 Disconnecting old socket before creating new one');
        await _socket!.disconnect();
        _socket = null;
      }

      // Reset listeners flag since we're creating a new socket
      _listenersRegistered = false;

      _socket = io.io(Config.serverUrl, io.OptionBuilder()
          .setTransports(['websocket'])
          .build());

      _registerListeners();
      _socket!.connect();
    } catch (e) {
      debugPrint('❌ Connection error: $e');
      _hasError = true;
      _errorMessage = 'Failed to connect: $e';
      notifyListeners();
    }
  }

  // Connect and join a specific device room
  Future<void> connect(String deviceToken) async {
    try {
      _hasError = false;
      _errorMessage = null;
      _messages.clear();
      notifyListeners();

      debugPrint('📱 Attempting to connect with deviceToken: ${deviceToken.substring(0, 10)}...');

      // Reuse existing socket if already connected
      if (_socket != null && _socket!.connected) {
        debugPrint('♻️ Reusing existing socket, joining device');
        debugPrint('📱 Emitting mobile:join event');

        // Wait for mobile:joined response
        final completer = Completer<void>();

        // Listen for mobile:joined response
        void onJoined(data) {
          debugPrint('✅ Received mobile:joined response');
          _socket!.off('mobile:joined', onJoined);
          completer.complete();
        }

        _socket!.on('mobile:joined', onJoined);
        _socket!.emit('mobile:join', {'deviceToken': deviceToken});

        // Wait for response (with timeout)
        await completer.future.timeout(
          const Duration(seconds: 5),
          onTimeout: () {
            _socket!.off('mobile:joined', onJoined);
            debugPrint('⏱️ Timeout waiting for mobile:joined');
          },
        );

        return;
      }

      // Disconnect old socket if exists
      if (_socket != null) {
        debugPrint('🔄 Disconnecting old socket before creating new one');
        await _socket!.disconnect();
        _socket = null;
      }

      // Reset listeners flag since we're creating a new socket
      _listenersRegistered = false;

      _socket = io.io(Config.serverUrl, io.OptionBuilder()
          .setTransports(['websocket'])
          .build());

      _registerListeners();

      // Store the pending device token to join after connect
      final pendingToken = deviceToken;

      // Wait for mobile:joined response
      final completer = Completer<void>();

      // Listen for mobile:joined response
      void onJoined(data) {
        debugPrint('✅ Received mobile:joined response');
        _socket!.off('mobile:joined', onJoined);
        completer.complete();
      }

      _socket!.on('mobile:joined', onJoined);

      // Add one-time listener for connect event
      _socket!.once('connect', (_) {
        debugPrint('✅ Socket connected, joining device');
        _socket!.emit('mobile:join', {'deviceToken': pendingToken});
      });

      _socket!.connect();

      // Wait for mobile:joined response (with timeout)
      await completer.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () {
          _socket!.off('mobile:joined', onJoined);
          debugPrint('⏱️ Timeout waiting for mobile:joined');
        },
      );
    } catch (e) {
      debugPrint('❌ Connection error: $e');
      _hasError = true;
      _errorMessage = 'Failed to connect: $e';
      notifyListeners();
    }
  }

  // Update device status from API response
  void updateDeviceStatus(Map<String, dynamic> statusData) {
    final deviceId = statusData['id'] as String?;
    final status = statusData['isOnline'] == true ? 'online' : 'offline';
    if (deviceId != null) {
      _deviceStatus[deviceId] = status;
      debugPrint('📱 Updated device $deviceId status to $status');
    }
  }

  void updateAllDeviceStatus(List<Map<String, dynamic>> statusList) {
    debugPrint('📱 Updating ${statusList.length} device statuses');
    for (final item in statusList) {
      final deviceId = item['id'] as String?;
      final status = item['status'] as String?;
      if (deviceId != null && status != null) {
        _deviceStatus[deviceId] = status;
        debugPrint('📱   Device $deviceId: $status');
      } else {
        debugPrint('📱   Invalid item: $item');
      }
    }
    notifyListeners();
    debugPrint('📱 Device status map: $_deviceStatus');
  }

  Future<void> setWorkspace(Workspace? workspace) async {
    _currentWorkspace = workspace;
    _messages.clear();
    notifyListeners();

    if (workspace != null && _currentDeviceId != null) {
      final savedMessages = await Storage.getMessages(_currentDeviceId!, workspace.id);
      _messages.addAll(savedMessages);
      notifyListeners();
      await Storage.setCurrentWorkspace(_currentDeviceId!, workspace);
    } else if (_currentDeviceId != null) {
      await Storage.setCurrentWorkspace(_currentDeviceId!, null);
    }
  }

  void disconnect() {
    _socket?.disconnect();
    _socket = null;
    _status = ClaudeStatus.offline;
    _currentDeviceId = null;
    _currentWorkspace = null;
    _messages.clear();
    _listenersRegistered = false;
    notifyListeners();
  }

  Future<void> sendMessage(String message) async {
    if (_currentWorkspace == null) {
      debugPrint('Cannot send message: No workspace selected');
      return;
    }

    if (_isClaudeProcessing) {
      debugPrint('Cannot send message: Already processing');
      return;
    }

    _isClaudeProcessing = true;
    notifyListeners();

    final msg = {
      'id': _generateMessageId(),
      'text': message,
      'isUser': true,
      'timestamp': DateTime.now().toIso8601String(),
    };
    _messages.add(msg);
    notifyListeners();

    if (_currentDeviceId != null && _currentWorkspace != null) {
      await Storage.addMessage(_currentDeviceId!, _currentWorkspace!.id, msg);
    }

    _socket?.emit('send_message', {
      'content': message,
      'workspacePath': _currentWorkspace!.path,
    });
  }

  Future<void> clearMessages() async {
    _messages.clear();
    notifyListeners();
    if (_currentDeviceId != null && _currentWorkspace != null) {
      await Storage.clearMessages(_currentDeviceId!, _currentWorkspace!.id);
    }
  }

  // Clear root path changed data after handling
  void clearRootPathChangedData() {
    _rootPathChangedData = null;
  }

  void startClaude() {
    _socket?.emit('start_claude', {
      'projectPath': _currentWorkspace?.path,
    });
  }

  void stopClaude() {
    _socket?.emit('stop_claude');
  }

  void getFileTree(String path) {
    debugPrint('📱 Requesting file tree for: $path');
    _socket?.emit('get_file_tree', {'path': path});
  }

  // Browse root workspace (E:\) for adding new workspace
  void browseRootWorkspace(String relativePath) {
    debugPrint('📱 Browsing root workspace: $relativePath');
    debugPrint('📱 Socket connected: ${_socket?.connected}');
    debugPrint('📱 Current device ID: $_currentDeviceId');
    if (_socket?.connected != true) {
      debugPrint('❌ Socket not connected, cannot browse');
    } else if (_currentDeviceId == null) {
      debugPrint('❌ No device ID, not joined to device room');
    }
    _socket?.emit('browse_root_workspace', {'path': relativePath});
  }

  void getFileContent(String filePath) {
    debugPrint('📱 Requesting file content for: $filePath');
    _fileError = null;
    _fileContent = null;
    _fileMimeType = null;
    _fileIsBase64 = false;
    _fileCompressed = false;
    _fileOriginalSize = null;
    notifyListeners();
    _socket?.emit('get_file_content', {'filePath': filePath});
  }

  // 切换消息的折叠状态
  // Generate unique message ID
  String _generateMessageId() {
    _messageIdCounter++;
    return '${DateTime.now().millisecondsSinceEpoch}_$_messageIdCounter';
  }

  void toggleCollapse(String messageId) {
    final index = _messages.indexWhere((msg) => msg['id']?.toString() == messageId);
    if (index >= 0) {
      _messages[index] = {
        ..._messages[index],
        'collapsed': !(_messages[index]['collapsed'] ?? false),
      };
      notifyListeners();
    }
  }

  ClaudeStatus stringToStatus(String status) {
    switch (status) {
      case 'ready':
        return ClaudeStatus.ready;
      case 'running':
        return ClaudeStatus.running;
      case 'stopped':
        return ClaudeStatus.stopped;
      default:
        return ClaudeStatus.offline;
    }
  }

  // Register callback for device info updates
  void onDeviceInfoUpdate(void Function(Map<String, dynamic>) callback) {
    _onDeviceInfoUpdateCallbacks.add(callback);
  }

  // Unregister callback for device info updates
  void removeDeviceInfoUpdateCallback(void Function(Map<String, dynamic>) callback) {
    _onDeviceInfoUpdateCallbacks.remove(callback);
  }
}
