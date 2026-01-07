import 'package:flutter/material.dart';
import "../manager/matrix_client_manager.dart";
import 'room_list_page.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _homeserverController = TextEditingController(
    text: 'https://matrix.famclub.live',
  );
  final _usernameController = TextEditingController();
  final _passwordController = TextEditingController();
  final _manager = MatrixClientManager();
  bool _isLoading = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _checkExistingLogin();
  }

  Future<void> _checkExistingLogin() async {
    setState(() => _isLoading = true);

    try {
      await _manager.init();
      final restored = await _manager.restoreCredentials();

      if (restored && mounted) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const RoomListPage()),
        );
      }
    } catch (e) {
      debugPrint('Error restoring credentials: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _login() async {
    // Validate inputs
    if (_usernameController.text.trim().isEmpty) {
      setState(() => _errorMessage = 'Please enter a username');
      return;
    }

    if (_passwordController.text.isEmpty) {
      setState(() => _errorMessage = 'Please enter a password');
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });

    try {
      // Ensure homeserver has https:// prefix
      String homeserver = _homeserverController.text.trim();
      if (!homeserver.startsWith('http://') &&
          !homeserver.startsWith('https://')) {
        homeserver = 'https://$homeserver';
      }

      // ✅ Use the manager's login method (includes encryption setup)
      await _manager.login(
        homeserver,
        _usernameController.text.trim(),
        _passwordController.text,
      );

      if (mounted) {
        // Show success message
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Login successful! 🎉'),
            backgroundColor: Colors.green,
          ),
        );

        // Navigate to room list
        Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => const RoomListPage()),
        );
      }
    } catch (e) {
      setState(() {
        // Provide user-friendly error messages
        if (e.toString().contains('Forbidden') ||
            e.toString().contains('M_FORBIDDEN')) {
          _errorMessage = 'Invalid username or password';
        } else if (e.toString().contains('not found') ||
            e.toString().contains('M_NOT_FOUND')) {
          _errorMessage = 'User not found on this homeserver';
        } else if (e.toString().contains('network') ||
            e.toString().contains('SocketException')) {
          _errorMessage =
              'Network error. Check your connection and homeserver URL';
        } else {
          _errorMessage = 'Login failed: ${e.toString()}';
        }
      });

      debugPrint('Login error: $e');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Matrix Login'), centerTitle: true),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Logo or icon
              const Icon(Icons.lock_outline, size: 80, color: Colors.blue),
              const SizedBox(height: 24),
              const Text(
                'Sign In',
                style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              const Text(
                'Enter your Matrix credentials',
                style: TextStyle(fontSize: 14, color: Colors.grey),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 32),

              // Homeserver field
              TextField(
                controller: _homeserverController,
                enabled: !_isLoading,
                decoration: const InputDecoration(
                  labelText: 'Homeserver',
                  hintText: 'matrix.org',
                  prefixIcon: Icon(Icons.dns),
                  border: OutlineInputBorder(),
                  helperText: 'Your Matrix homeserver URL',
                ),
                keyboardType: TextInputType.url,
              ),
              const SizedBox(height: 16),

              // Username field
              TextField(
                controller: _usernameController,
                enabled: !_isLoading,
                decoration: const InputDecoration(
                  labelText: 'Username',
                  hintText: 'username or @username:server.com',
                  prefixIcon: Icon(Icons.person),
                  border: OutlineInputBorder(),
                ),
                keyboardType: TextInputType.emailAddress,
                textInputAction: TextInputAction.next,
              ),
              const SizedBox(height: 16),

              // Password field
              TextField(
                controller: _passwordController,
                enabled: !_isLoading,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Password',
                  prefixIcon: Icon(Icons.lock),
                  border: OutlineInputBorder(),
                ),
                textInputAction: TextInputAction.done,
                onSubmitted: (_) => _login(),
              ),

              // Error message
              if (_errorMessage != null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.red.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: Colors.red.shade200),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: Colors.red.shade700),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          _errorMessage!,
                          style: TextStyle(color: Colors.red.shade700),
                        ),
                      ),
                    ],
                  ),
                ),
              ],

              const SizedBox(height: 24),

              // Login button
              SizedBox(
                height: 50,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _login,
                  style: ElevatedButton.styleFrom(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  child: _isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            valueColor: AlwaysStoppedAnimation<Color>(
                              Colors.white,
                            ),
                          ),
                        )
                      : const Text('Sign In', style: TextStyle(fontSize: 16)),
                ),
              ),

              const SizedBox(height: 16),

              // Info text
              const Text(
                '🔒 End-to-end encryption enabled',
                style: TextStyle(fontSize: 12, color: Colors.grey),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _homeserverController.dispose();
    _usernameController.dispose();
    _passwordController.dispose();
    super.dispose();
  }
}
