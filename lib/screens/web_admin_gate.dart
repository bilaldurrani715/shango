import 'dart:async';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import '../services/auth_service.dart';
import '../services/notification_service.dart';
import '../theme.dart';
import '../widgets.dart';
import 'admin_panel.dart';

/// Web-only entry gate that authenticates Admin users and launches the exact
/// same [AdminPanelScreen] used in the mobile app.
class WebAdminGate extends StatefulWidget {
  const WebAdminGate({super.key});

  @override
  State<WebAdminGate> createState() => _WebAdminGateState();
}

class _WebAdminGateState extends State<WebAdminGate> {
  final AuthService _authService = AuthService();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passCtrl = TextEditingController();

  bool _loading = false;
  bool _obscurePass = true;
  String? _errorMsg;
  StreamSubscription<Map<String, dynamic>>? _webAlertSub;

  @override
  void initState() {
    super.initState();
    _webAlertSub = NotificationService.webAlertStream.stream.listen((alert) {
      if (!mounted) return;
      final title = (alert['title'] ?? 'ShanGo Alert').toString();
      final body = (alert['body'] ?? '').toString();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: C.black,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 6),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(color: C.yellow, fontWeight: FontWeight.w800)),
              if (body.isNotEmpty)
                Text(
                  body,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
            ],
          ),
        ),
      );
    });
  }

  @override
  void dispose() {
    _webAlertSub?.cancel();
    _emailCtrl.dispose();
    _passCtrl.dispose();
    super.dispose();
  }

  Future<bool> _verifyAndStartAdmin(User user) async {
    final data = await _authService.getUserData(user.uid);
    final email = (user.email ?? '').trim().toLowerCase();
    final isAdmin = (data?['isAdmin'] == true) ||
        (data?['role'] == 'admin') ||
        email == 'shango1132@gmail.com' ||
        email == 'shango@gmail.com';
    if (!isAdmin) return false;
    await _authService.setUserAdminStatus(user.uid, isAdmin: true);
    NotificationService().startLiveNotificationListener('admin', isAdmin: true);
    return true;
  }

  Future<void> _signInEmail() async {
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;
    if (email.isEmpty || pass.isEmpty) {
      setState(() => _errorMsg = 'Please enter admin email and password.');
      return;
    }

    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    try {
      final cred = await _authService.signInAdmin(email: email, password: pass);
      final user = cred.user;
      if (user == null || !await _verifyAndStartAdmin(user)) {
        await _authService.signOut();
        if (mounted) {
          setState(() => _errorMsg = 'This account does not have Admin privileges.');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = e.toString());
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInGoogle() async {
    setState(() {
      _loading = true;
      _errorMsg = null;
    });
    try {
      final cred = await _authService.signInWithGoogle();
      final user = cred?.user;
      if (user == null) {
        if (mounted) setState(() => _loading = false);
        return;
      }
      if (!await _verifyAndStartAdmin(user)) {
        await _authService.signOut();
        if (mounted) {
          setState(() => _errorMsg = 'This Google account does not have Admin privileges.');
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _errorMsg = e.toString());
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<User?>(
      stream: FirebaseAuth.instance.authStateChanges(),
      builder: (context, authSnap) {
        final user = authSnap.data;
        if (authSnap.connectionState == ConnectionState.waiting) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator(color: C.yellow)),
          );
        }

        if (user == null) {
          return _buildLoginView();
        }

        return FutureBuilder<bool>(
          future: _verifyAndStartAdmin(user),
          builder: (context, adminSnap) {
            if (adminSnap.connectionState == ConnectionState.waiting) {
              return const Scaffold(
                body: Center(child: CircularProgressIndicator(color: C.yellow)),
              );
            }
            if (adminSnap.data == true) {
              return const AdminPanelScreen();
            }
            return _buildUnauthorizedView(user.email);
          },
        );
      },
    );
  }

  Widget _buildUnauthorizedView(String? email) {
    return Scaffold(
      backgroundColor: const Color(0xFFF5F6F8),
      body: Center(
        child: Container(
          constraints: const BoxConstraints(maxWidth: 420),
          padding: const EdgeInsets.all(28),
          margin: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: const [BoxShadow(color: Colors.black12, blurRadius: 20, offset: Offset(0, 8))],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_person_rounded, size: 52, color: Colors.red),
              const SizedBox(height: 14),
              const Text(
                'Admin Access Required',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                'Signed in as ${email ?? 'Unknown'}, which does not have Admin permissions.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.grey.shade700, fontSize: 13.5),
              ),
              const SizedBox(height: 20),
              PrimaryButton(
                'Sign Out & Switch Account',
                bg: C.black,
                fg: C.white,
                onTap: () => _authService.signOut(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLoginView() {
    return Scaffold(
      backgroundColor: const Color(0xFF111827),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 430),
            padding: const EdgeInsets.all(30),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.25),
                  blurRadius: 30,
                  offset: const Offset(0, 12),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const Center(child: Logo(size: 52)),
                const SizedBox(height: 14),
                const Text(
                  'ShanGo Web Admin Console',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 21, fontWeight: FontWeight.w900, color: C.black),
                ),
                const SizedBox(height: 4),
                Text(
                  'Sign in with an Administrator account',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
                ),
                const SizedBox(height: 22),
                TextField(
                  controller: _emailCtrl,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(
                    labelText: 'Admin Email',
                    prefixIcon: const Icon(Icons.email_outlined),
                    filled: true,
                    fillColor: C.grey,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _passCtrl,
                  obscureText: _obscurePass,
                  onSubmitted: (_) => _signInEmail(),
                  decoration: InputDecoration(
                    labelText: 'Password',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(_obscurePass ? Icons.visibility_off : Icons.visibility),
                      onPressed: () => setState(() => _obscurePass = !_obscurePass),
                    ),
                    filled: true,
                    fillColor: C.grey,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                if (_errorMsg != null) ...[
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: Colors.red.shade50,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: Colors.red.shade200),
                    ),
                    child: Text(
                      _errorMsg!,
                      style: TextStyle(color: Colors.red.shade800, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
                const SizedBox(height: 18),
                if (_loading)
                  const Center(child: CircularProgressIndicator(color: C.yellow))
                else ...[
                  PrimaryButton('Sign In to Admin Panel', onTap: _signInEmail),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(double.infinity, 48),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    ),
                    icon: const Icon(Icons.g_mobiledata_rounded, size: 26, color: C.black),
                    label: const Text(
                      'Continue with Google',
                      style: TextStyle(fontWeight: FontWeight.w700, color: C.black),
                    ),
                    onPressed: _signInGoogle,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
