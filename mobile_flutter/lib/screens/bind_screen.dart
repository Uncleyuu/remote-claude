import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/api.dart';
import '../services/storage.dart';
import '../services/config.dart';
import '../theme/claude_theme.dart';

class UppercaseInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue oldValue, TextEditingValue newValue) {
    return TextEditingValue(
      text: newValue.text.toUpperCase(),
      selection: newValue.selection,
    );
  }
}

class BindScreen extends StatefulWidget {
  const BindScreen({super.key});

  @override
  State<BindScreen> createState() => _BindScreenState();
}

class _BindScreenState extends State<BindScreen>
    with SingleTickerProviderStateMixin {
  final _codeController = TextEditingController();
  bool _isLoading = false;
  String? _errorMessage;
  late AnimationController _checkController;
  late Animation<double> _checkScale;

  @override
  void initState() {
    super.initState();
    _checkController = AnimationController(
      vsync: this,
      duration: ClaudeAnimations.slow,
    );
    _checkScale = Tween<double>(begin: 0.8, end: 1.0).animate(
      CurvedAnimation(
        parent: _checkController,
        curve: ClaudeAnimations.easeInOut,
      ),
    );
    _checkController.repeat(reverse: true);
  }

  @override
  void dispose() {
    _codeController.dispose();
    _checkController.dispose();
    super.dispose();
  }

  Future<void> _bindDevice() async {
    final code = _codeController.text.trim();
    if (code.length != 6) {
      setState(() => _errorMessage = 'Please enter a 6-character code');
      return;
    }

    setState(() => _isLoading = true);
    _errorMessage = null;

    try {
      final result = await ApiService.bindDevice(code);

      final device = Device(
        deviceId: result['deviceId'] as String,
        deviceToken: result['deviceToken'] as String,
        name: result['name'] as String,
        status: 'offline',
      );

      await Storage.saveDevice(device);
      await Storage.setCurrentDevice(device);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Connected to ${device.name}'),
            backgroundColor: ClaudeTheme.coral,
            behavior: SnackBarBehavior.floating,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() => _errorMessage = e.toString().replaceAll('Exception: ', ''));
    } finally {
      setState(() => _isLoading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final keyboardType = TextInputType.text;
    final textCapitalization = TextCapitalization.characters;

    return Scaffold(
      backgroundColor: ClaudeTheme.cream,
      appBar: AppBar(
        title: const Text('Connect to Device'),
        backgroundColor: ClaudeTheme.cream,
        foregroundColor: ClaudeTheme.charcoal,
        elevation: 0,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                // Animated icon
                ScaleTransition(
                  scale: _checkScale,
                  child: Container(
                    width: 90,
                    height: 90,
                    decoration: BoxDecoration(
                      color: ClaudeTheme.vanilla,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.link_rounded,
                      size: 40,
                      color: ClaudeTheme.coral,
                    ),
                  ),
                ),
                const SizedBox(height: 32),

                // Title
                const Text(
                  'Enter Device Code',
                  style: TextStyle(
                    color: ClaudeTheme.charcoal,
                    fontSize: 28,
                    fontWeight: FontWeight.bold,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  'Enter the 6-character code displayed on your computer',
                  style: TextStyle(
                    color: ClaudeTheme.stone,
                    fontSize: 15,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 48),

                // Code input
                Container(
                  decoration: BoxDecoration(
                    color: ClaudeTheme.paperWhite,
                    borderRadius: BorderRadius.circular(20),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withOpacity(0.04),
                        blurRadius: 20,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: TextField(
                    controller: _codeController,
                    textAlign: TextAlign.center,
                    textCapitalization: textCapitalization,
                    keyboardType: keyboardType,
                    maxLength: 6,
                    style: const TextStyle(
                      letterSpacing: 12,
                      fontSize: 32,
                      fontWeight: FontWeight.bold,
                      color: ClaudeTheme.charcoal,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[A-Z0-9]')),
                      UppercaseInputFormatter(),
                    ],
                    decoration: InputDecoration(
                      hintText: 'ABC123',
                      hintStyle: TextStyle(
                        color: ClaudeTheme.sand.withOpacity(0.5),
                        letterSpacing: 12,
                        fontSize: 32,
                        fontWeight: FontWeight.bold,
                      ),
                      filled: false,
                      border: InputBorder.none,
                      counterStyle: TextStyle(
                        color: ClaudeTheme.stone,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Error message
                if (_errorMessage != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                    decoration: BoxDecoration(
                      color: ClaudeTheme.sand.withOpacity(0.3),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.info_outline_rounded,
                            size: 18, color: ClaudeTheme.coral),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(
                              color: ClaudeTheme.coralDark,
                              fontSize: 14,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),

                // Connect button
                SizedBox(
                  width: double.infinity,
                  height: 56,
                  child: ElevatedButton(
                    onPressed: _isLoading ? null : _bindDevice,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: ClaudeTheme.coral,
                      foregroundColor: ClaudeTheme.paperWhite,
                      elevation: 0,
                      padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                    ),
                    child: _isLoading
                        ? const SizedBox(
                            height: 24,
                            width: 24,
                            child: CircularProgressIndicator(
                              color: Colors.white,
                              strokeWidth: 2.5,
                            ),
                          )
                        : const Text(
                            'Connect',
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.3,
                            ),
                          ),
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
