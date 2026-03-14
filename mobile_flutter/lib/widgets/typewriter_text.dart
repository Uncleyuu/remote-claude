import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_markdown/flutter_markdown.dart';
import '../theme/claude_theme.dart';

/// 打字机效果的文本widget，支持Markdown渲染
class TypewriterText extends StatefulWidget {
  final String text;
  final TextStyle style;
  final Duration duration;
  final bool isComplete;
  final bool isThinking;

  const TypewriterText({
    super.key,
    required this.text,
    required this.style,
    this.duration = const Duration(milliseconds: 10),
    this.isComplete = false,
    this.isThinking = true,
  });

  @override
  State<TypewriterText> createState() => _TypewriterTextState();
}

class _TypewriterTextState extends State<TypewriterText> {
  String _displayText = '';
  Timer? _timer;
  int _displayIndex = 0;

  @override
  void initState() {
    super.initState();
    _displayText = widget.text;
    _displayIndex = widget.text.length;
    if (widget.isThinking && !widget.isComplete) {
      _startTypewriter();
    }
  }

  @override
  void didUpdateWidget(TypewriterText oldWidget) {
    super.didUpdateWidget(oldWidget);

    final newText = widget.text;
    final oldText = oldWidget.text;

    if (oldWidget.isComplete != widget.isComplete ||
        oldWidget.isThinking != widget.isThinking) {
      if (widget.isComplete || !widget.isThinking) {
        _timer?.cancel();
        setState(() {
          _displayText = widget.text;
          _displayIndex = widget.text.length;
        });
        return;
      }
    }

    if (newText != oldText) {
      if (widget.isComplete || !widget.isThinking) {
        _timer?.cancel();
        setState(() {
          _displayText = newText;
          _displayIndex = newText.length;
        });
      } else if (newText.startsWith(oldText)) {
        // 流式更新，继续打字
      } else {
        _timer?.cancel();
        _displayIndex = 0;
        _displayText = '';
        _startTypewriter();
      }
    }
  }

  void _startTypewriter() {
    if (_displayIndex >= widget.text.length) return;

    _timer = Timer.periodic(widget.duration, (timer) {
      if (_displayIndex < widget.text.length) {
        setState(() {
          _displayIndex++;
          _displayText = widget.text.substring(0, _displayIndex);
        });
      } else {
        timer.cancel();
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // 完成状态显示Markdown，正在思考显示纯文本
    if (widget.isComplete || !widget.isThinking) {
      return MarkdownBody(
        data: _displayText,
        selectable: true,
        styleSheet: MarkdownStyleSheet(
          p: widget.style,
          code: widget.style.copyWith(
            fontFamily: 'monospace',
            backgroundColor: ClaudeTheme.creamLight,
          ),
          codeblockDecoration: BoxDecoration(
            color: ClaudeTheme.creamLight,
            borderRadius: BorderRadius.circular(8),
          ),
          blockquote: widget.style.copyWith(
            color: widget.style.color?.withOpacity(0.7),
            fontStyle: FontStyle.italic,
          ),
          listBullet: widget.style,
          h1: widget.style.copyWith(
            fontSize: widget.style.fontSize! * 1.5,
            fontWeight: FontWeight.bold,
          ),
          h2: widget.style.copyWith(
            fontSize: widget.style.fontSize! * 1.3,
            fontWeight: FontWeight.bold,
          ),
          h3: widget.style.copyWith(
            fontSize: widget.style.fontSize! * 1.15,
            fontWeight: FontWeight.bold,
          ),
          strong: widget.style.copyWith(fontWeight: FontWeight.bold),
          em: widget.style.copyWith(fontStyle: FontStyle.italic),
          a: widget.style.copyWith(
            color: ClaudeTheme.apricot,
            decoration: TextDecoration.underline,
          ),
        ),
      );
    }

    // 正在思考时显示纯文本
    return SelectableText(
      _displayText,
      style: widget.style,
      selectionColor: ClaudeTheme.apricot.withOpacity(0.15),
    );
  }
}
