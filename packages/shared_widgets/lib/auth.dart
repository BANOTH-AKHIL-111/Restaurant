part of 'shared_widgets.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key, required this.owner});
  final bool owner;
  @override
  State<LoginPage> createState() => _LoginState();
}

class _LoginState extends State<LoginPage> {
  final key = GlobalKey<FormState>();
  final values = <String, String>{};
  bool signup = false, busy = false;
  String? problem;
  Widget input(
    String k,
    String label, {
    bool secret = false,
    String? initial,
    TextInputType? keyboard,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: TextFormField(
      key: ValueKey(k),
      initialValue: values[k] ?? initial,
      obscureText: secret,
      keyboardType: keyboard,
      decoration: InputDecoration(labelText: label),
      onChanged: (v) => values[k] = v,
      validator: (v) {
        if (v == null || v.trim().isEmpty) return 'Required';
        if (k == 'confirm' && v != values['password'])
          return 'Passwords differ';
        if (k == 'phone' && !RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(v))
          return 'Include country code, for example +91';
        if (k == 'password' && signup && v.length < 10)
          return 'Use at least 10 characters';
        return null;
      },
    ),
  );
  Future<void> submit() async {
    if (!key.currentState!.validate()) return;
    setState(() {
      busy = true;
      problem = null;
    });
    try {
      if (signup) {
        await account({
          'action': 'owner_signup',
          'phone': values['phone'],
          'password': values['password'],
          'full_name': values['name'],
          'restaurant_name': values['restaurant'] ?? 'My Restaurant',
          'contact_email': values['email'],
        });
      }
      if (widget.owner) {
        await api.auth.signInWithPassword(
          phone: values['phone'],
          password: values['password']!,
        );
      } else {
        final res = await account({
          'action': 'login',
          'login_id': values['login'],
          'password': values['password'],
        });
        await api.auth.setSession(res['refresh_token']);
      }
    } catch (e) {
      if (mounted) setState(() => problem = describe(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext c) => Scaffold(
    body: SafeArea(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 430),
            child: Form(
              key: key,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      padding: const EdgeInsets.all(15),
                      decoration: BoxDecoration(
                        color: Theme.of(c).colorScheme.primary,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Icon(
                        widget.owner ? Icons.storefront : Icons.restaurant,
                        color: Theme.of(c).colorScheme.onPrimary,
                        size: 34,
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    'My Restaurant',
                    style: Theme.of(c).textTheme.displaySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    widget.owner ? 'Owner application' : 'Staff application',
                  ),
                  const SizedBox(height: 22),
                  titleBlock(c, signup ? 'Create restaurant' : 'Sign in'),
                  if (signup) ...[
                    input('name', 'Full name'),
                    input(
                      'restaurant',
                      'Restaurant name',
                      initial: 'My Restaurant',
                    ),
                    input(
                      'email',
                      'Email address',
                      keyboard: TextInputType.emailAddress,
                    ),
                  ],
                  if (widget.owner)
                    input(
                      'phone',
                      'Mobile number (+91…)',
                      keyboard: TextInputType.phone,
                    ),
                  if (!widget.owner) input('login', 'Assigned login ID'),
                  input('password', 'Password', secret: true),
                  if (signup)
                    input('confirm', 'Confirm password', secret: true),
                  if (problem != null)
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text(
                        problem!,
                        style: TextStyle(color: Theme.of(c).colorScheme.error),
                      ),
                    ),
                  FilledButton(
                    onPressed: busy ? null : submit,
                    child: Text(
                      busy
                          ? 'Please wait…'
                          : signup
                          ? 'Create account'
                          : 'Sign in',
                    ),
                  ),
                  if (widget.owner)
                    TextButton(
                      onPressed: busy
                          ? null
                          : () => setState(() {
                              signup = !signup;
                              problem = null;
                            }),
                      child: Text(
                        signup ? 'Back to sign in' : 'Create an owner account',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

Future<void> changePassword(BuildContext c) async {
  final form = await fields(c, 'Change password', [
    const Field(
      'current_password',
      'Current or temporary password',
      secret: true,
    ),
    const Field(
      'new_password',
      'New password (10–72 characters)',
      secret: true,
    ),
    const Field('confirm', 'Confirm new password', secret: true),
  ], submit: 'Change password');
  if (form == null || !c.mounted) return;
  await run(c, () async {
    if (form['new_password'] != form['confirm']) {
      throw StateError('Passwords differ');
    }
    await account({
      'action': 'change_password',
      'current_password': form['current_password'],
      'new_password': form['new_password'],
    });
    await logout();
    return 'Password changed. Sign in with your new password.';
  });
}
