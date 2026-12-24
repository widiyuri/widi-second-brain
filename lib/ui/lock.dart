import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:local_auth/local_auth.dart';

import '../core/app_state.dart';
import '../core/crypto.dart';
import '../core/theme.dart';

/// Shows the PIN / biometric screen at start and after the app was in the
/// background longer than the auto-lock time.
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});
  final Widget child;
  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
  bool locked = false;
  DateTime? pausedAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    locked = ref.read(prefsProvider).lockEnabled;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final prefs = ref.read(prefsProvider);
    if (!prefs.lockEnabled) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final p = pausedAt;
      pausedAt = null;
      if (p != null && DateTime.now().difference(p).inMinutes >= prefs.autoLockMinutes) setState(() => locked = true);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!locked) return widget.child;
    return LockScreen(onUnlocked: () => setState(() => locked = false));
  }
}

class LockScreen extends ConsumerStatefulWidget {
  const LockScreen({super.key, required this.onUnlocked});
  final VoidCallback onUnlocked;
  @override
  ConsumerState<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends ConsumerState<LockScreen> {
  String pin = '';
  String? error;
  int fails = 0;
  DateTime? waitUntil;
  final auth = LocalAuthentication();

  @override
  void initState() {
    super.initState();
    if (ref.read(prefsProvider).biometric) WidgetsBinding.instance.addPostFrameCallback((_) => _bio());
  }

  Future<void> _bio() async {
    try {
      if (!await auth.isDeviceSupported()) return;
      final ok = await auth.authenticate(localizedReason: 'Buka Widi Second Brain', biometricOnly: false);
      if (ok && mounted) widget.onUnlocked();
    } catch (_) {
      // Fall back to PIN.
    }
  }

  Future<void> _check() async {
    if (waitUntil != null && DateTime.now().isBefore(waitUntil!)) {
      setState(() => error = 'Tunggu ${waitUntil!.difference(DateTime.now()).inSeconds + 1} detik');
      return;
    }
    final stored = await ref.read(secureStoreProvider).read(SecureStore.pinHash);
    if (stored == null) {
      widget.onUnlocked(); // PIN was removed; nothing to check
      return;
    }
    if (await SecretBox2.verifyPin(pin, stored)) {
      widget.onUnlocked();
    } else {
      fails++;
      setState(() {
        pin = '';
        error = 'PIN salah';
        if (fails >= 5) waitUntil = DateTime.now().add(Duration(seconds: 30 * (fails - 4)));
      });
    }
  }

  void _tap(String d) {
    if (pin.length >= 8) return;
    setState(() {
      pin += d;
      error = null;
    });
    if (pin.length >= 4) {
      // auto-check once length matches stored PIN length is unknown; check at 4..8 on confirm button
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    Widget key(String label, {VoidCallback? onTap, IconData? icon}) => Padding(
      padding: const EdgeInsets.all(8),
      child: SizedBox(
        width: 72,
        height: 72,
        child: FilledButton.tonal(
          style: FilledButton.styleFrom(shape: const CircleBorder(), padding: EdgeInsets.zero),
          onPressed: onTap ?? () => _tap(label),
          child: icon != null ? Icon(icon) : Text(label, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600)),
        ),
      ),
    );
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(gradient: Brand.gradient),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ClipRRect(borderRadius: BorderRadius.circular(22), child: Image.asset('assets/brand/logo.png', width: 88, height: 88)),
                  const SizedBox(height: 16),
                  Text('Widi Second Brain', style: t.textTheme.titleLarge?.copyWith(color: Colors.white)),
                  const SizedBox(height: 4),
                  const Text('Masukkan PIN', style: TextStyle(color: Colors.white70)),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < (pin.length < 4 ? 4 : pin.length); i++)
                        Container(
                          margin: const EdgeInsets.all(6),
                          width: 14,
                          height: 14,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: i < pin.length ? Brand.emerald : Colors.white24),
                        ),
                    ],
                  ),
                  SizedBox(
                    height: 24,
                    child: error == null ? null : Text(error!, style: const TextStyle(color: Color(0xFFFFB4C0))),
                  ),
                  for (final row in const [
                    ['1', '2', '3'],
                    ['4', '5', '6'],
                    ['7', '8', '9'],
                  ])
                    Row(mainAxisSize: MainAxisSize.min, children: [for (final d in row) key(d)]),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      key('', icon: Icons.fingerprint, onTap: _bio),
                      key('0'),
                      key('', icon: Icons.backspace_outlined, onTap: () => setState(() => pin = pin.isEmpty ? '' : pin.substring(0, pin.length - 1))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Brand.emerald, minimumSize: const Size(220, 48)),
                    onPressed: pin.length >= 4 ? _check : null,
                    child: const Text('Buka'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
