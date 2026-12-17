import 'package:flutter/material.dart';
import '../ui.dart';

enum AccountScreen { login, alternate, registration }

class AccountPreview extends StatefulWidget {
  const AccountPreview({super.key, required this.initial});
  final AccountScreen initial;
  @override
  State<AccountPreview> createState() => _AccountPreviewState();
}

class _AccountPreviewState extends State<AccountPreview> {
  late AccountScreen screen = widget.initial;
  bool remember = false;
  Widget field(
    String label,
    IconData icon,
    String hint, {
    bool forgot = false,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          Expanded(child: Text(label, style: labelStyle)),
          if (forgot)
            TextButton(
              onPressed: () => preview(context, 'Password recovery'),
              child: Text(
                screen == AccountScreen.login ? 'Forgot Password?' : 'Forgot?',
              ),
            ),
        ],
      ),
      const SizedBox(height: 6),
      Row(
        children: [
          if (icon == Icons.phone_outlined) ...[
            panelCode(),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: TextField(
              readOnly: true,
              enableInteractiveSelection: false,
              onTap: () => preview(context, 'Account access'),
              decoration: InputDecoration(
                prefixIcon: Icon(icon),
                suffixIcon: icon == Icons.lock_outline
                    ? const Icon(Icons.visibility_outlined)
                    : null,
                hintText: hint,
                filled: true,
                fillColor: soft,
                border: OutlineInputBorder(
                  borderSide: BorderSide.none,
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ],
      ),
      const SizedBox(height: 16),
    ],
  );
  Widget panelCode() => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: soft,
      borderRadius: BorderRadius.circular(12),
    ),
    child: const Text('+63'),
  );
  @override
  Widget build(BuildContext context) {
    final register = screen == AccountScreen.registration;
    final alt = screen == AccountScreen.alternate;
    return Scaffold(
      appBar: AppBar(title: const Text('Account preview', style: labelStyle)),
      body: SafeArea(
        child: ListView(
          key: ValueKey(screen),
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Center(child: photo('logo', size: register ? 108 : 82, radius: 22)),
            const SizedBox(height: 24),
            Text(
              register ? 'Join GuardME' : 'Welcome Back',
              style: heading,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              register
                  ? 'Start your journey to a safer daily life with AI-powered protection.'
                  : alt
                  ? 'Secure access to your protective suite'
                  : 'Enter your credentials to access GuardME',
              textAlign: TextAlign.center,
              style: bodyStyle,
            ),
            const SizedBox(height: 24),
            panel(
              [
                if (register)
                  field('Full Name', Icons.person_outline, 'John Doe'),
                field(
                  'Email Address',
                  Icons.mail_outline,
                  alt ? 'name@company.com' : 'name@example.com',
                ),
                if (register)
                  field('Phone Number', Icons.phone_outlined, '917 123 4567'),
                field(
                  'Password',
                  Icons.lock_outline,
                  '••••••••',
                  forgot: !register,
                ),
                if (register)
                  const Text(
                    'Must be at least 8 characters long.',
                    style: bodyStyle,
                  ),
                if (!alt && !register)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: remember,
                    onChanged: (v) => setState(() => remember = v!),
                    title: const Text('Remember this device', style: bodyStyle),
                  ),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () => preview(context, 'Account access'),
                  icon: Icon(
                    register || alt ? Icons.arrow_forward : Icons.login,
                  ),
                  label: Text(
                    register
                        ? 'Create Account'
                        : alt
                        ? 'Login to Guardly'
                        : 'Sign In',
                  ),
                ),
                const SizedBox(height: 26),
                Row(
                  children: [
                    const Expanded(child: Divider()),
                    Text(
                      alt ? '  OR CONTINUE WITH  ' : '  OR  ',
                      style: const TextStyle(fontSize: 11),
                    ),
                    const Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: 18),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 12,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => preview(context, 'Google login'),
                      icon: const Text('G', style: titleStyle),
                      label: Text(register ? 'Continue with Google' : 'Google'),
                    ),
                    if (!register)
                      OutlinedButton.icon(
                        onPressed: () => preview(context, 'Sign in'),
                        icon: Icon(alt ? Icons.apple : Icons.terminal),
                        label: Text(alt ? 'Apple' : 'SSO'),
                      ),
                  ],
                ),
              ],
              padding: 24,
              radius: 24,
            ),
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.center,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  register
                      ? 'Already have an account?'
                      : alt
                      ? 'New to Guardly?'
                      : "Don’t have an account?",
                ),
                TextButton(
                  onPressed: () => setState(
                    () => screen = register
                        ? AccountScreen.login
                        : AccountScreen.registration,
                  ),
                  child: Text(
                    register
                        ? 'Log In'
                        : alt
                        ? 'Create an account'
                        : 'Sign Up',
                  ),
                ),
              ],
            ),
            if (!alt)
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  for (final label in [
                    'Privacy Policy',
                    'Terms of Service',
                    if (!register) 'Security Center',
                  ])
                    TextButton(
                      onPressed: () => preview(context, label),
                      child: Text(label, style: const TextStyle(fontSize: 11)),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class OnboardingPreview extends StatefulWidget {
  const OnboardingPreview({super.key});
  @override
  State<OnboardingPreview> createState() => _OnboardingPreviewState();
}

class _OnboardingPreviewState extends State<OnboardingPreview> {
  static const pages = [
    (
      'AI-Powered Protection',
      'Preview voice and motion detection for future safety monitoring.',
    ),
    (
      'Navigate with Confidence',
      'Explore live heat-maps of your area and find the safest routes to your destination.',
    ),
    (
      'Instant Emergency SOS',
      'Use SOS on Home to prepare a message or open the dialer for a trusted contact.',
    ),
    (
      'Voice-Activated SOS',
      'Preview a custom safe-word or keyword for a future voice trigger.',
    ),
    (
      'Fall & Impact Detection',
      'Preview a countdown triggered by sudden impacts or hard falls.',
    ),
    (
      'Your Safety Circle',
      'Manage trusted contacts and choose who to text during an emergency.',
    ),
  ];
  final controller = PageController();
  int page = 0;
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  Widget art(int i) {
    switch (i) {
      case 0:
        return photo('mascot', size: 218, radius: 50);
      case 1:
        return Stack(
          children: [
            photo('streets', height: 320, radius: 28),
            Positioned(left: 18, bottom: 16, child: photo('route', size: 72)),
            const Positioned(
              top: 42,
              right: 28,
              child: CircleAvatar(
                backgroundColor: blue,
                child: Icon(Icons.location_on, color: Colors.white),
              ),
            ),
          ],
        );
      case 2:
        return photo('shield', size: 248, radius: 42);
      case 3:
        return Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 180,
              height: 290,
              alignment: Alignment.bottomCenter,
              padding: const EdgeInsets.all(36),
              decoration: BoxDecoration(
                color: const Color(0xffe3edff),
                borderRadius: BorderRadius.circular(44),
                border: Border.all(width: 2, color: Colors.white),
              ),
              child: const CircleAvatar(
                radius: 42,
                backgroundColor: blue,
                child: Icon(Icons.mic, color: Colors.white, size: 34),
              ),
            ),
            Positioned(
              top: 8,
              right: 14,
              child: tileIcon(Icons.lock_outline, color: green),
            ),
            Positioned(
              left: 12,
              bottom: 16,
              child: tileIcon(Icons.record_voice_over),
            ),
          ],
        );
      case 4:
        return Stack(
          alignment: Alignment.center,
          children: [
            Opacity(
              opacity: .16,
              child: photo('fall', height: 315, radius: 48),
            ),
            Container(
              width: 124,
              height: 124,
              decoration: BoxDecoration(
                color: blue,
                borderRadius: BorderRadius.circular(26),
              ),
              child: const Icon(Icons.vibration, color: Colors.white, size: 60),
            ),
            Positioned(
              bottom: 24,
              child: badge('Sensing preview', background: Colors.white),
            ),
          ],
        );
      default:
        return SizedBox.square(
          dimension: 310,
          child: Stack(
            alignment: Alignment.center,
            children: [
              const CircleAvatar(
                radius: 154,
                backgroundColor: Color(0xffdde9fb),
                child: CircleAvatar(
                  radius: 118,
                  backgroundColor: Color(0xffd1e1fa),
                  child: CircleAvatar(
                    radius: 60,
                    backgroundColor: blue,
                    child: Icon(Icons.shield, color: Colors.white, size: 50),
                  ),
                ),
              ),
              for (final (j, alignment) in [
                const Alignment(-.85, -1),
                const Alignment(.92, -.7),
                const Alignment(-.95, .7),
                const Alignment(.8, .95),
              ].indexed)
                Align(
                  alignment: alignment,
                  child: photo(
                    ['circle1', 'circle2', 'circle3', 'profile'][j],
                    size: 54,
                    radius: 32,
                  ),
                ),
            ],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      centerTitle: true,
      title: const Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.shield, color: blue),
          SizedBox(width: 6),
          Text(
            'GuardME',
            style: TextStyle(color: blue, fontWeight: FontWeight.bold),
          ),
        ],
      ),
      leading: const CloseButton(),
    ),
    body: SafeArea(
      child: Column(
        children: [
          badge('Feature preview'),
          Expanded(
            child: PageView.builder(
              controller: controller,
              itemCount: pages.length,
              onPageChanged: (i) => setState(() => page = i),
              itemBuilder: (context, i) => LayoutBuilder(
                builder: (context, box) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: box.maxHeight),
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Center(child: art(i)),
                          SizedBox(height: i == 0 ? 76 : 34),
                          Text(
                            pages[i].$1,
                            style: heading,
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            pages[i].$2,
                            style: bodyStyle.copyWith(
                              fontSize: 16,
                              height: 1.6,
                            ),
                            textAlign: TextAlign.center,
                          ),
                          if (i == 3) ...[
                            const SizedBox(height: 24),
                            panel([
                              const Text('EXAMPLE SAFE-WORD'),
                              Text(
                                '“Bluebird, Activate”',
                                style: titleStyle.copyWith(color: blue),
                              ),
                            ]),
                          ],
                          if (i == 2) ...[
                            const SizedBox(height: 26),
                            const Text('Manual SOS available on Home'),
                          ],
                          if (i == 5) ...[
                            const SizedBox(height: 26),
                            badge('0 / 10 added · Preview'),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (int i = 0; i < pages.length; i++)
                Container(
                  width: i == page ? 30 : 8,
                  height: 8,
                  margin: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: i == page ? blue : Colors.black12,
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.all(20),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => page == 0
                        ? Navigator.pop(context)
                        : controller.previousPage(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                          ),
                    child: const Text('Back'),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 2,
                  child: FilledButton.icon(
                    onPressed: () => page == pages.length - 1
                        ? Navigator.pop(context)
                        : controller.nextPage(
                            duration: const Duration(milliseconds: 220),
                            curve: Curves.easeOut,
                          ),
                    label: Text(page == 5 ? 'Done' : 'Next'),
                    icon: const Icon(Icons.arrow_forward),
                    iconAlignment: IconAlignment.end,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
