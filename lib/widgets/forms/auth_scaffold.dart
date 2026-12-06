import 'package:flutter/material.dart';

import 'language_toggle.dart';

/// Centered, width-limited card used by every sign-in / setup screen so it
/// looks right on a phone and in a resizable Windows window.
class AuthScaffold extends StatelessWidget {
  final String title;
  final Widget child;
  final List<Widget> actions;
  final double maxWidth;

  const AuthScaffold({
    super.key,
    required this.title,
    required this.child,
    this.actions = const [],
    this.maxWidth = 460,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [...actions, const LanguageToggle()],
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxWidth),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
