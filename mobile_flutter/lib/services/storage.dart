import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

class Device {
  final String deviceId;
  final String deviceToken;
  final String name;
  final String status;

  Device({
    required this.deviceId,
    required this.deviceToken,
    required this.name,
    required this.status,
  });

  Map<String, dynamic> toJson() {
    return {
      'deviceId': deviceId,
      'deviceToken': deviceToken,
      'name': name,
      'status': status,
    };
  }

  factory Device.fromJson(Map<String, dynamic> json) {
    return Device(
      deviceId: json['deviceId'] ?? '',
      deviceToken: json['deviceToken'] ?? '',
      name: json['name'] ?? 'Unknown Device',
      status: json['status'] ?? 'offline',
    );
  }

  // Create a copy with updated fields
  Device copyWith({String? name, String? status}) {
    return Device(
      deviceId: deviceId,
      deviceToken: deviceToken,
      name: name ?? this.name,
      status: status ?? this.status,
    );
  }
}

class Workspace {
  final String id;
  final String path;
  final String name;
  final DateTime createdAt;
  final DateTime lastAccessedAt;

  Workspace({
    required this.id,
    required this.path,
    required this.name,
    required this.createdAt,
    required this.lastAccessedAt,
  });

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'path': path,
      'name': name,
      'createdAt': createdAt.toIso8601String(),
      'lastAccessedAt': lastAccessedAt.toIso8601String(),
    };
  }

  factory Workspace.fromJson(Map<String, dynamic> json) {
    return Workspace(
      id: json['id'],
      path: json['path'],
      name: json['name'],
      createdAt: DateTime.parse(json['createdAt']),
      lastAccessedAt: DateTime.parse(json['lastAccessedAt']),
    );
  }

  Workspace copyWith({String? name, DateTime? lastAccessedAt}) {
    return Workspace(
      id: id,
      path: path,
      name: name ?? this.name,
      createdAt: createdAt,
      lastAccessedAt: lastAccessedAt ?? this.lastAccessedAt,
    );
  }
}

class Storage {
  static const String _devicesKey = 'devices';
  static const String _currentDeviceKey = 'current_device';
  static const String _workspacesPrefix = 'workspaces_';
  static const String _currentWorkspacePrefix = 'current_workspace_';
  static const String _messagesPrefix = 'messages_';

  // ========== Workspaces ==========

  static Future<List<Workspace>> getWorkspaces(String deviceId) async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('$_workspacesPrefix$deviceId');
    if (data == null) return [];

    final List<dynamic> jsonList = jsonDecode(data);
    return jsonList.map((json) => Workspace.fromJson(json)).toList()
      ..sort((a, b) => b.lastAccessedAt.compareTo(a.lastAccessedAt));
  }

  static Future<void> saveWorkspaces(String deviceId, List<Workspace> workspaces) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_workspacesPrefix$deviceId',
      jsonEncode(workspaces.map((w) => w.toJson()).toList()),
    );
  }

  static Future<Workspace?> getCurrentWorkspace(String deviceId) async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('$_currentWorkspacePrefix$deviceId');
    if (data == null) return null;
    return Workspace.fromJson(jsonDecode(data));
  }

  static Future<void> setCurrentWorkspace(String deviceId, Workspace? workspace) async {
    final prefs = await SharedPreferences.getInstance();
    if (workspace == null) {
      await prefs.remove('$_currentWorkspacePrefix$deviceId');
    } else {
      // Update last accessed time
      final updated = workspace.copyWith(lastAccessedAt: DateTime.now());
      await prefs.setString('$_currentWorkspacePrefix$deviceId', jsonEncode(updated.toJson()));

      // Also update in the workspaces list
      final workspaces = await getWorkspaces(deviceId);
      final index = workspaces.indexWhere((w) => w.id == workspace.id);
      if (index >= 0) {
        workspaces[index] = updated;
        await saveWorkspaces(deviceId, workspaces);
      }
    }
  }

  static Future<Workspace> addWorkspace(String deviceId, String path, String name) async {
    final workspaces = await getWorkspaces(deviceId);
    final id = '${deviceId}_${DateTime.now().millisecondsSinceEpoch}';
    final workspace = Workspace(
      id: id,
      path: path,
      name: name,
      createdAt: DateTime.now(),
      lastAccessedAt: DateTime.now(),
    );
    workspaces.add(workspace);
    await saveWorkspaces(deviceId, workspaces);
    return workspace;
  }

  static Future<void> removeWorkspace(String deviceId, String workspaceId) async {
    final workspaces = await getWorkspaces(deviceId);
    workspaces.removeWhere((w) => w.id == workspaceId);
    await saveWorkspaces(deviceId, workspaces);

    // Also clear messages for this workspace
    await prefsRemove('$_messagesPrefix${deviceId}_$workspaceId');
  }

  // ========== Messages (per workspace) ==========

  static Future<List<Map<String, dynamic>>> getMessages(String deviceId, String workspaceId) async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString('$_messagesPrefix${deviceId}_$workspaceId');
    if (data == null) return [];

    final List<dynamic> jsonList = jsonDecode(data);
    return jsonList.cast<Map<String, dynamic>>();
  }

  static Future<void> saveMessages(String deviceId, String workspaceId, List<Map<String, dynamic>> messages) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_messagesPrefix${deviceId}_$workspaceId', jsonEncode(messages));
  }

  static Future<void> addMessage(String deviceId, String workspaceId, Map<String, dynamic> message) async {
    final messages = await getMessages(deviceId, workspaceId);
    messages.add(message);
    if (messages.length > 500) {
      messages.removeRange(0, messages.length - 500);
    }
    await saveMessages(deviceId, workspaceId, messages);
  }

  static Future<void> clearMessages(String deviceId, String workspaceId) async {
    await prefsRemove('$_messagesPrefix${deviceId}_$workspaceId');
  }

  // Helper for removing from prefs
  static Future<void> prefsRemove(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(key);
  }

  // ========== Devices (unchanged) ==========

  static Future<List<Device>> getDevices() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString(_devicesKey);
    if (data == null) return [];

    final List<dynamic> jsonList = jsonDecode(data);
    return jsonList.map((json) => Device.fromJson(json)).toList();
  }

  static Future<void> saveDevice(Device device) async {
    final prefs = await SharedPreferences.getInstance();
    final devices = await getDevices();

    final index = devices.indexWhere((d) => d.deviceId == device.deviceId);
    if (index >= 0) {
      devices[index] = device;
    } else {
      devices.add(device);
    }

    await prefs.setString(_devicesKey, jsonEncode(devices.map((d) => d.toJson()).toList()));
  }

  static Future<void> updateDeviceName(String deviceId, String name) async {
    final prefs = await SharedPreferences.getInstance();
    final devices = await getDevices();

    final index = devices.indexWhere((d) => d.deviceId == deviceId);
    if (index >= 0) {
      devices[index] = devices[index].copyWith(name: name);
      await prefs.setString(_devicesKey, jsonEncode(devices.map((d) => d.toJson()).toList()));
    }
  }

  static Future<void> removeDevice(String deviceId) async {
    final prefs = await SharedPreferences.getInstance();
    final devices = await getDevices();
    devices.removeWhere((d) => d.deviceId == deviceId);
    await prefs.setString(_devicesKey, jsonEncode(devices.map((d) => d.toJson()).toList()));

    // Also remove all workspaces and messages for this device
    final workspaces = await getWorkspaces(deviceId);
    for (final ws in workspaces) {
      await prefsRemove('$_messagesPrefix${deviceId}_${ws.id}');
    }
    await prefsRemove('$_workspacesPrefix$deviceId');
    await prefsRemove('$_currentWorkspacePrefix$deviceId');
  }

  static Future<Device?> getCurrentDevice() async {
    final prefs = await SharedPreferences.getInstance();
    final data = prefs.getString(_currentDeviceKey);
    if (data == null) return null;
    return Device.fromJson(jsonDecode(data));
  }

  static Future<void> setCurrentDevice(Device? device) async {
    final prefs = await SharedPreferences.getInstance();
    if (device == null) {
      await prefs.remove(_currentDeviceKey);
    } else {
      await prefs.setString(_currentDeviceKey, jsonEncode(device.toJson()));
    }
  }
}
