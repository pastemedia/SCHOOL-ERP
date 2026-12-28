import 'pairing_scan.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:omega_design_system/omega_design_system.dart';

import '../../core/state/app_state.dart';
import '../../localization/app_localizations.dart';

class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  late final _endpointCtrl = TextEditingController(text: ref.read(appSessionProvider).serverEndpoint);
  final _emailCtrl = TextEditingController(text: 'admin@kvps.test');
  final _passCtrl = TextEditingController();
  final _totpCtrl = TextEditingController();
  final _qrCtrl = TextEditingController();
  final _deviceNameCtrl = TextEditingController(text: 'Office Client');

  final _bootTokenCtrl = TextEditingController();
  final _schoolNameCtrl = TextEditingController(text: 'Kangla Valley Public School');
  final _boardCtrl = TextEditingController(text: 'BSEM');
  final _cityCtrl = TextEditingController(text: 'Imphal');
  final _stateCtrl = TextEditingController(text: 'Manipur');
  final _yearCodeCtrl = TextEditingController(text: '2026-27');
  final _adminNameCtrl = TextEditingController(text: 'Principal Admin');
  final _adminEmailCtrl = TextEditingController(text: 'admin@school.local');
  final _adminPassCtrl = TextEditingController();

  bool _busy = false;
  bool _obscureSignInPass = true;
  bool _obscureAdminPass = true;
  bool _showMfaInput = false;
  String? _statusMessage;
  bool _isError = false;

  @override
  void dispose() {
    for (final c in [
      _endpointCtrl,
      _emailCtrl,
      _passCtrl,
      _totpCtrl,
      _qrCtrl,
      _deviceNameCtrl,
      _bootTokenCtrl,
      _schoolNameCtrl,
      _boardCtrl,
      _cityCtrl,
      _stateCtrl,
      _yearCodeCtrl,
      _adminNameCtrl,
      _adminEmailCtrl,
      _adminPassCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _probeServer() async {
    final ep = _endpointCtrl.text.trim();
    if (ep.isEmpty) {
      setState(() {
        _statusMessage = 'Please enter your school server address first.';
        _isError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      final res = await ref.read(appSessionProvider.notifier).probeHealth(ep);
      if (!mounted) return;
      final bootstrapped = res['bootstrapped'] == true || res['remote'] == true;
      setState(() {
        _statusMessage = bootstrapped
            ? 'School server is online and ready to sign in.'
            : 'School server is online! Go to the Bootstrap tab for first-time setup.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = friendlyErrorMessage(e);
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _chooseSchool() async {
    final session=ref.read(appSessionProvider.notifier);
    final schools=await session.pairedSchools();
    if(!mounted)return;
    final endpoint=await showDialog<String>(context:context,builder:(ctx)=>SimpleDialog(
      title:const Text('Paired schools'),
      children:[
        if(schools.isEmpty) const Padding(padding:EdgeInsets.all(20),child:Text('Pair a school using its QR details, then remember this server.')),
        for(final school in schools) ListTile(title:Text(school),
          onTap:()=>Navigator.pop(ctx,school),
          trailing:IconButton(tooltip:'Forget pairing',icon:const Icon(Icons.link_off),onPressed:()async{
            await session.forgetSchool(school);
            if(ctx.mounted) Navigator.pop(ctx);
          })),
        if(ref.read(appSessionProvider).isPaired)
          SimpleDialogOption(onPressed:()async{
            await session.rememberPairing();
            if(ctx.mounted)Navigator.pop(ctx,ref.read(appSessionProvider).serverEndpoint);
          },child:const Text('Remember this server on this device')),
      ]));
    if(endpoint==null || !mounted)return;
    await session.selectSchool(endpoint);
    if(!mounted)return;
    _endpointCtrl.text=endpoint;
    _passCtrl.clear();
    _emailCtrl.clear();
    _totpCtrl.clear();
    setState(()=>_statusMessage=null);
  }

  Future<void> _loginLive() async {
    final ep = _endpointCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final pass = _passCtrl.text;
    if (ep.isEmpty || email.isEmpty || pass.isEmpty) {
      setState(() {
        _statusMessage = 'Please enter server address, email, and password.';
        _isError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      await ref.read(appSessionProvider.notifier).loginLive(
            endpoint: ep,
            email: email,
            password: pass,
            totpCode: _showMfaInput ? _totpCtrl.text.trim() : '',
          );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = friendlyErrorMessage(e);
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  final _pairKey = GlobalKey();

  Future<void> _pairQr({bool camera=false, bool image=false}) async {
    if(_busy)return;
    setState(() {
      _busy = true;
      _statusMessage = null;
      _isError = false;
    });
    bool network=false;
    try {
      final raw=camera?await Navigator.of(context).push<String>(
        MaterialPageRoute(builder:(_)=>const PairCamera())):
        image?await chooseSchoolCode():_qrCtrl.text;
      if(!mounted||raw==null)return;
      final qr=raw.trim();
      final school=validateSchoolCode(qr);
      final approved=await showDialog<bool>(context:context,builder:(ctx)=>AlertDialog(
        title:const Text('Connect to this school?'),
        content:SingleChildScrollView(child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.start,children:[
          SelectableText(school.endpoint,style:Theme.of(ctx).textTheme.titleMedium),
          const SizedBox(height:12),
          const Text('Check the address with your school before pairing. This replaces the selected server. You will still need your own account to sign in.'),
        ])),
        actions:[
          TextButton(onPressed:()=>Navigator.pop(ctx,false),child:const Text('Cancel')),
          FilledButton(onPressed:()=>Navigator.pop(ctx,true),child:const Text('Pair device'))
        ]));
      if(!mounted||approved!=true)return;
      network=true;
      final parsed = await ref.read(appSessionProvider.notifier).redeemPairingQr(
            qr, platform: Theme.of(context).platform.name,
            deviceName: _deviceNameCtrl.text.trim().isEmpty ? 'Omega Device' : _deviceNameCtrl.text.trim(),
          );
      if (!mounted) return;
      _qrCtrl.clear();
      _emailCtrl.clear();
      _passCtrl.clear();
      _totpCtrl.clear();
      _showMfaInput=false;
      _endpointCtrl.text = parsed.endpoint;
      final tab=_pairKey.currentContext;
      if(tab!=null && tab.mounted)DefaultTabController.of(tab).animateTo(0);
      setState(() {
        _statusMessage = 'Device paired with ${parsed.endpoint}. Sign in with your school account.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = network?'Pairing failed. Check the connection or request a fresh single-use code.':
            e is FormatException && e.message.contains('expired')?'This pairing code has expired. Request a new code.':
            'Use a valid school HTTPS pairing QR. For remote access, ask for the QR from Cloudflare setup.';
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _bootstrapServer() async {
    if (_endpointCtrl.text.trim().isEmpty ||
        _bootTokenCtrl.text.trim().isEmpty ||
        _schoolNameCtrl.text.trim().isEmpty ||
        _adminEmailCtrl.text.trim().isEmpty) {
      setState(() {
        _statusMessage = 'Please fill in server address, setup token, school name, and admin email.';
        _isError = true;
      });
      return;
    }
    if (_adminPassCtrl.text.length < 8) {
      setState(() {
        _statusMessage = 'Admin password must be at least 8 characters long.';
        _isError = true;
      });
      return;
    }
    setState(() {
      _busy = true;
      _statusMessage = null;
      _isError = false;
    });
    try {
      await ref.read(appSessionProvider.notifier).bootstrapLiveServer(
            endpoint: _endpointCtrl.text.trim(),
            bootstrapToken: _bootTokenCtrl.text.trim(),
            schoolName: _schoolNameCtrl.text.trim(),
            board: _boardCtrl.text.trim(),
            city: _cityCtrl.text.trim(),
            stateName: _stateCtrl.text.trim(),
            academicYearCode: _yearCodeCtrl.text.trim(),
            startDate: '2026-04-01',
            endDate: '2027-03-31',
            adminFullName: _adminNameCtrl.text.trim(),
            adminEmail: _adminEmailCtrl.text.trim(),
            adminPassword: _adminPassCtrl.text,
          );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusMessage = friendlyErrorMessage(e);
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(appSessionProvider.select((s) => s.isPaired ? s.serverEndpoint : null), (_, endpoint) {
      if (endpoint != null && _endpointCtrl.text != endpoint) {
        _endpointCtrl.text = endpoint;
        _passCtrl.clear();
        _totpCtrl.clear();
      }
    });
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(appSessionProvider);

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: Card(
                margin: const EdgeInsets.symmetric(horizontal: 20),
                child: Padding(
                  padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 480 ? 14 : 28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const ModuleThumbnail(icon: Icons.school_rounded),
                              const SizedBox(width: 10),
                              Flexible(
                                child: Text(
                                  l10n.t('appTitle'),
                                  overflow: TextOverflow.ellipsis,
                                  style:
                                      Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                                ),
                              ),
                            ],
                          ),
                          DropdownButton<Locale>(
                            value: session.locale,
                            underline: const SizedBox.shrink(),
                            items: AppLocalizations.supportedLocales
                                .map((loc) => DropdownMenuItem(
                                      value: loc,
                                      child: Text(AppLocalizations.localeDisplayName(loc),
                                          style: const TextStyle(fontSize: 12)),
                                    ))
                                .toList(),
                            onChanged: (loc) {
                              if (loc != null) ref.read(appSessionProvider.notifier).setLocale(loc);
                            },
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      const Text('Use Pair QR to connect remotely or sign in to your school.'),
                      const SizedBox(height: 12),
                      const TabBar(
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        tabs: [
                          Tab(icon: Icon(Icons.login), text: 'Sign In'),
                          Tab(icon: Icon(Icons.qr_code_scanner), text: 'Pair QR'),
                          Tab(icon: Icon(Icons.rocket_launch_outlined), text: 'Bootstrap'),
                        ],
                      ),
                      if (_statusMessage != null) ...[
                        const SizedBox(height: 10),
                        OmegaFeedbackBanner(
                          message: _statusMessage!,
                          kind: _isError ? OmegaFeedbackKind.error : OmegaFeedbackKind.success,
                          onDismiss: () => setState(() => _statusMessage = null),
                        ),
                      ],
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 408,
                        child: TabBarView(
                          children: [
                            SingleChildScrollView(
                              padding: const EdgeInsets.only(top: 10, bottom: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  TextField(
                                    controller: _endpointCtrl,
                                    textInputAction: TextInputAction.next,
                                    decoration: const InputDecoration(labelText: 'School Server Address'),
                                  ),
                                  Wrap(
                                    alignment: WrapAlignment.spaceBetween,
                                    children: [
                                      TextButton.icon(
                                        onPressed: _busy ? null : _chooseSchool,
                                        icon: const Icon(Icons.domain_outlined, size: 18),
                                        label: const Text('Paired schools'),
                                      ),
                                      TextButton.icon(
                                        onPressed: _busy ? null : _probeServer,
                                        icon: const Icon(Icons.network_check, size: 18),
                                        label: const Text('Test server'),
                                      ),
                                    ],
                                  ),
                                  TextField(
                                    controller: _emailCtrl,
                                    textInputAction: TextInputAction.next,
                                    keyboardType: TextInputType.emailAddress,
                                    decoration: const InputDecoration(labelText: 'Email / Username'),
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    controller: _passCtrl,
                                    textInputAction: _showMfaInput ? TextInputAction.next : TextInputAction.done,
                                    onSubmitted: (_) {
                                      if (!_showMfaInput && !_busy) _loginLive();
                                    },
                                    obscureText: _obscureSignInPass,
                                    decoration: InputDecoration(
                                      labelText: 'Password',
                                      suffixIcon: IconButton(
                                        tooltip: _obscureSignInPass ? 'Show password' : 'Hide password',
                                        icon: Icon(_obscureSignInPass
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined),
                                        onPressed: () => setState(() => _obscureSignInPass = !_obscureSignInPass),
                                      ),
                                    ),
                                  ),
                                  CheckboxListTile(
                                    contentPadding: EdgeInsets.zero,
                                    dense: true,
                                    controlAffinity: ListTileControlAffinity.leading,
                                    title: const Text('I have a 2-step authenticator code',
                                        style: TextStyle(fontSize: 12.5)),
                                    value: _showMfaInput,
                                    onChanged: (v) => setState(() => _showMfaInput = v ?? false),
                                  ),
                                  if (_showMfaInput) ...[
                                    TextField(
                                      controller: _totpCtrl,
                                      onSubmitted: (_) {
                                        if (!_busy) _loginLive();
                                      },
                                      keyboardType: TextInputType.number,
                                      decoration: const InputDecoration(labelText: '6-Digit Authenticator Code'),
                                    ),
                                    const SizedBox(height: 10),
                                  ],
                                  const SizedBox(height: 6),
                                  FilledButton(
                                    onPressed: _busy ? null : _loginLive,
                                    child: Text(_busy ? 'Signing in...' : l10n.t('login')),
                                  ),
                                ],
                              ),
                            ),
                            SingleChildScrollView(
                              padding: const EdgeInsets.only(top: 10, bottom: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const OmegaStepHint(
                                    text:
                                        'Use the one-time QR issued by your school. Scan it, open a screenshot or paste the pairing text.',
                                  ),
                                  const SizedBox(height: 10),
                                  TextField(
                                    key:_pairKey,
                                    controller: _deviceNameCtrl,
                                    decoration:
                                        const InputDecoration(labelText: 'Name for this Device (e.g. Front Desk PC)'),
                                  ),
                                  const SizedBox(height: 10),
                                  if(supportsPairCamera)
                                    FilledButton.icon(onPressed:_busy?null:()=>_pairQr(camera:true),icon:const Icon(Icons.qr_code_scanner),label:const Text('Scan school QR')),
                                  OutlinedButton.icon(onPressed:_busy?null:()=>_pairQr(image:true),icon:const Icon(Icons.image_outlined),label:const Text('Open QR image')),
                                  const SizedBox(height:10),
                                  TextField(
                                    enableSuggestions:false,autocorrect:false,
                                    controller: _qrCtrl,
                                    maxLines: 4,
                                    decoration: InputDecoration(
                                      labelText: l10n.t('pairQr'),
                                      hintText: 'Paste pairing QR text here...',
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton.icon(
                                    onPressed: _busy ? null : () => _pairQr(),
                                    icon: const Icon(Icons.verified_user_outlined),
                                    label: const Text('Verify & Pair Device'),
                                  ),
                                ],
                              ),
                            ),
                            SingleChildScrollView(
                              padding: const EdgeInsets.only(top: 10, bottom: 4),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  const OmegaStepHint(
                                    text:
                                        'One-time setup for a brand new school server. On the server PC, run Omega School Setup Token as administrator.',
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _endpointCtrl,
                                    decoration: const InputDecoration(labelText: 'Local Server Address'),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _bootTokenCtrl,
                                    decoration: const InputDecoration(labelText: 'One-Time Setup Token *'),
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _schoolNameCtrl,
                                    decoration: const InputDecoration(labelText: 'School Name *'),
                                  ),
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: [
                                      SizedBox(
                                          width: 140,
                                          child: TextField(
                                              controller: _boardCtrl,
                                              decoration: const InputDecoration(labelText: 'Board'))),
                                      SizedBox(
                                          width: 140,
                                          child: TextField(
                                              controller: _cityCtrl,
                                              decoration: const InputDecoration(labelText: 'City'))),
                                      SizedBox(
                                          width: 140,
                                          child: TextField(
                                              controller: _yearCodeCtrl,
                                              decoration: const InputDecoration(labelText: 'Session'))),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  TextField(
                                      controller: _adminNameCtrl,
                                      decoration: const InputDecoration(labelText: 'Admin Full Name')),
                                  const SizedBox(height: 8),
                                  TextField(
                                      controller: _adminEmailCtrl,
                                      keyboardType: TextInputType.emailAddress,
                                      decoration: const InputDecoration(labelText: 'Admin Email *')),
                                  const SizedBox(height: 8),
                                  TextField(
                                    controller: _adminPassCtrl,
                                    obscureText: _obscureAdminPass,
                                    decoration: InputDecoration(
                                      labelText: 'Admin Password (min 8 chars) *',
                                      suffixIcon: IconButton(
                                        tooltip: _obscureAdminPass ? 'Show password' : 'Hide password',
                                        icon: Icon(_obscureAdminPass
                                            ? Icons.visibility_outlined
                                            : Icons.visibility_off_outlined),
                                        onPressed: () => setState(() => _obscureAdminPass = !_obscureAdminPass),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 12),
                                  FilledButton(
                                    onPressed: _busy ? null : _bootstrapServer,
                                    child: const Text('Initialize School Server'),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 20),
                      const Text(
                        'First time? Try Demo Mode (no server needed)',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Color(0xFF475569)),
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        alignment: WrapAlignment.center,
                        children: [
                          ActionChip(
                            avatar: const Icon(Icons.admin_panel_settings_outlined, size: 16),
                            label: const Text('Principal Demo'),
                            onPressed: () => ref
                                .read(appSessionProvider.notifier)
                                .enterDemoWorkspace(roles: ['SchoolAdmin', 'Principal'], userName: 'Principal Demo'),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.school_outlined, size: 16),
                            label: const Text('Teacher Demo'),
                            onPressed: () => ref
                                .read(appSessionProvider.notifier)
                                .enterDemoWorkspace(roles: ['Teacher'], userName: 'Teacher Demo'),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.payments_outlined, size: 16),
                            label: const Text('Cashier Demo'),
                            onPressed: () => ref
                                .read(appSessionProvider.notifier)
                                .enterDemoWorkspace(roles: ['Cashier'], userName: 'Cashier Demo'),
                          ),
                          ActionChip(
                            avatar: const Icon(Icons.family_restroom_outlined, size: 16),
                            label: const Text('Parent Demo'),
                            onPressed: () => ref
                                .read(appSessionProvider.notifier)
                                .enterDemoWorkspace(roles: ['Guardian'], userName: 'Parent Demo'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
