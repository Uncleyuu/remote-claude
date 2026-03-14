import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'config.dart';

class ApiService {
  static const String _baseUrl = Config.serverUrl;

  static Future<Map<String, dynamic>> bindDevice(String code) async {
    try {
      final response = await http.post(
        Uri.parse('$_baseUrl/api/bind'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'code': code.toUpperCase()}),
      );

      if (response.statusCode == 200) {
        return jsonDecode(response.body);
      } else {
        final error = jsonDecode(response.body);
        throw Exception(error['error'] ?? 'Binding failed');
      }
    } catch (e) {
      throw Exception('Network error: $e');
    }
  }

  static Future<List<Map<String, dynamic>>> getDevicesStatus() async {
    try {
      final response = await http.get(
        Uri.parse('$_baseUrl/api/devices/status'),
        headers: {'Content-Type': 'application/json'},
      );

      if (response.statusCode == 200) {
        final List<dynamic> data = jsonDecode(response.body);
        return data.cast<Map<String, dynamic>>();
      } else {
        return [];
      }
    } catch (e) {
      // On error, return empty list (don't block the app)
      return [];
    }
  }

  static Future<void> saveDeviceInfo(Map<String, dynamic> data) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('device_${data['deviceId']}', jsonEncode(data));
  }
}
