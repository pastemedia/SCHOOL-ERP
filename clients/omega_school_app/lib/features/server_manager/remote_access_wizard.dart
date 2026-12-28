import '../../core/network/local_pin.dart';
import 'remote_test.dart';
import 'tunnel_stub.dart' if (dart.library.io) 'tunnel_io.dart';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

String? schoolHostname(String input) {
  final host = input
      .trim()
      .toLowerCase()
      .replaceFirst(RegExp(r'^https://'), '')
      .replaceFirst(RegExp(r'/$'), '');
  final parts = host.split('.');
  if (host.length > 253 ||
      parts.length < 3 ||
      !RegExp(r'^[a-z]{2,63}$').hasMatch(parts.last) ||
      const ['local', 'localhost', 'internal', 'invalid', 'test', 'example']
          .contains(parts.last) ||
      host.endsWith('.trycloudflare.com') ||
      parts.any((p) =>
          !RegExp(r'^[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?$').hasMatch(p))) {
    return null;
  }
  return host;
}

class RemoteAccessWizard extends StatefulWidget {
  final Future<Map<String, dynamic>> Function(String endpoint) issue;
  final bool localAdmin;
  final bool pairOnly;
  final String? initialHost;
  final ValueChanged<String> verified;
  const RemoteAccessWizard(
      {super.key,
      required this.issue,
      required this.verified,
      this.initialHost,
      this.pairOnly = false,
      this.localAdmin = false});

  @override
  State<RemoteAccessWizard> createState() => _RemoteAccessWizardState();
}

class _RemoteAccessWizardState extends State<RemoteAccessWizard> {
  static const steps = [
    'School address',
    'Connect Windows',
    'Publish API',
    'Verify and pair'
  ];
  late final input = TextEditingController(text: widget.initialHost);
  late int page = widget.pairOnly && schoolHostname(widget.initialHost ?? '') != null ? 3 : 0;
  bool busy = false, installed = false, published = false, approved = false;
  String? error, payload;
  Uint8List? code;
  String get host => schoolHostname(input.text) ?? '';

  @override
  void dispose() {
    input.dispose();
    super.dispose();
  }

  bool consent = false, configured = false;
  String? progress;
  static const problems = {
    10: 'Start the updated Windows server and check access to the installation folder.',
    11: 'Check the API token, Zone Read permission and active school domain.',
    12: 'Existing DNS, tunnel or service detected. Review its owner and DNS permissions. Nothing was replaced.',
    13: 'Tunnel setup stopped. Check Cloudflare Tunnel Edit access and existing tunnel rules.',
    14: 'The connector could not be installed. Check GitHub download access and the Windows service.',
    15: 'The connector is offline. Allow outbound Cloudflare Tunnel traffic on port 7844 and retry.',
    16: 'DNS was not confirmed. Check DNS Edit permission, then retry.',
    17: 'Windows did not authorize setup. Use an administrator account on the school server.',
  };

  Future<void> automate({bool testOnly = false}) async {
    if (busy || host.isEmpty) return;
    setState(() {
      busy = true;
      error = null;
      progress = testOnly
          ? 'Checking public HTTPS…'
          : 'Approve Windows setup and enter the API token in the protected prompt.';
    });
    final probe = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 6),
        receiveTimeout: const Duration(seconds: 8),
        followRedirects: false));
    try {
      final pin = installedPin('https://127.0.0.1:54800');
      if (pin.isEmpty) {
        throw const RemoteCheckFailure(
            'The server certificate is missing. Run setup on the installed school server.');
      }
      if (!testOnly) {
        final result = await installSchoolTunnel(host);
        if (!mounted) return;
        if (result != 0) {
          throw RemoteCheckFailure(problems[result] ??
              'Windows setup did not complete. Check PowerShell policy and service permissions.');
        }
        setState(() => configured = true);
      }
      for (int attempt = 1; attempt <= 10; attempt++) {
        if (!mounted) return;
        setState(() => progress =
            'Checking public DNS, HTTPS and school identity ($attempt/10)…');
        try {
          await checkSchoolRoute(probe, 'https://$host', pin: pin);
          if (!mounted) return;
          widget.verified(host);
          setState(() {
            progress =
                'HTTPS, school identity and remote database readiness verified.';
            page = 3;
            installed = true;
            published = true;
          });
          return;
        } on DioException {
          if (attempt == 10) {
            throw const RemoteCheckFailure(
                'The public address is not ready. Check DNS and origin TLS, then retry the test without reinstalling.');
          }
          await Future<void>.delayed(const Duration(seconds: 4));
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          error = e is RemoteCheckFailure
              ? e.message
              : 'Setup stopped. Check Windows permissions and try again.';
          progress = null;
        });
      }
    } finally {
      probe.close(force: true);
      if (mounted) setState(() => busy = false);
    }
  }

  void advance() {
    if (host.isEmpty) {
      setState(() => error =
          'Enter a subdomain such as erp.yourschool.org without a path or port.');
      return;
    }
    setState(() {
      page++;
      error = null;
    });
  }

  Future<void> issue() async {
    final endpoint = 'https://$host';
    setState(() {
      busy = true;
      error = null;
      payload = null;
      code = null;
    });
    final probe = Dio(BaseOptions(
        connectTimeout: const Duration(seconds: 8),
        receiveTimeout: const Duration(seconds: 10),
        followRedirects: false));
    try {
      // Never send administrator credentials, ERP cookies or a QR token to the probe.
      final fingerprint = await checkSchoolRoute(probe, endpoint);
      if (!mounted) return;
      final result = await widget.issue(endpoint);
      final raw = result['qrPayload'] as String;
      final qr = jsonDecode(raw) as Map<String, dynamic>;
      if (qr['endpoint'] != endpoint || qr['certPinSha256'] != fingerprint) {
        if (mounted) {
          setState(() => error =
              'Wrong school server. Check the tunnel destination before pairing.');
        }
        return;
      }
      if (!mounted) return;
      final png = base64Decode(result['qrPngBase64'] as String);
      widget.verified(host);
      setState(() {
        payload = raw;
        code = png;
      });
    } catch (_) {
      if (mounted) {
        setState(() => error =
            'Verification failed. Check DNS, tunnel health, origin TLS, server version and local administrator access. Wait a minute if pairing many devices.');
      }
    } finally {
      probe.close(force: true);
      if (mounted) setState(() => busy = false);
    }
  }

  Widget copy(String label, String value) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      subtitle: SelectableText(value),
      trailing: IconButton(
          tooltip: 'Copy $label',
          icon: const Icon(Icons.copy),
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: value));
            if (mounted) {
              ScaffoldMessenger.of(context)
                  .showSnackBar(SnackBar(content: Text('$label copied')));
            }
          }));

  Widget dashboard() => OutlinedButton.icon(
      icon: const Icon(Icons.open_in_new),
      label: const Text('Open Cloudflare Zero Trust'),
      onPressed: () async {
        try {
          if (await launchUrl(Uri.parse('https://one.dash.cloudflare.com/'),
              mode: LaunchMode.externalApplication)) {
            return;
          }
        } catch (_) {}
        if (mounted) {
          setState(() =>
              error = 'Open https://one.dash.cloudflare.com/ in your browser.');
        }
      });

  @override
  Widget build(BuildContext context) {
    final ready = [true, installed, published, approved][page] && !busy;
    return PopScope(
        canPop: !busy,
        child: Scaffold(
          appBar: AppBar(title: const Text('Remote access')),
          body: SafeArea(
              child: Center(
                  child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: SingleChildScrollView(
                key: ValueKey(page),
                padding: const EdgeInsets.all(20),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LinearProgressIndicator(value: (page + 1) / steps.length),
                      const SizedBox(height: 18),
                      Text('Step ${page + 1} of 4'),
                      Text(steps[page],
                          style: Theme.of(context).textTheme.headlineSmall),
                      const SizedBox(height: 16),
                      if (page == 0) ...[
                        const Text(
                            'Use a domain your school controls with active Cloudflare DNS. Choose the Free plan. The domain itself may cost money.'),
                        const SizedBox(height: 16),
                        TextField(
                            controller: input,
                            autocorrect: false,
                            enableSuggestions: false,
                            keyboardType: TextInputType.url,
                            onSubmitted: (_) => advance(),
                            decoration: const InputDecoration(
                                labelText: 'School subdomain',
                                hintText: 'erp.yourschool.org',
                                border: OutlineInputBorder())),
                        const SizedBox(height: 16),
                        const Text(
                            'Staff, students and parents use the ERP apps and their individual school accounts. The API login will be public. Use administrator MFA, current backups and unique passwords before publishing.'),
                        const SizedBox(height: 12),
                        const Text(
                            'This uses a published tunnel with ERP authentication. It does not enroll families in WARP or Cloudflare Access. Check current Cloudflare terms and your school privacy policy.'),
                      ],
                      if (progress != null)
                        Semantics(
                            liveRegion: true,
                            child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(vertical: 12),
                                child: Text(progress!))),
                      if (page == 1) ...[
                        if (widget.localAdmin && canInstallTunnel) ...[
                          Text('Automatic setup',
                              style: Theme.of(context).textTheme.titleMedium),
                          const Text(
                              'Create a short-lived API token for the school account with Cloudflare Tunnel Edit, Zone Read and DNS Edit. Restrict DNS to the school zone. Enter the token only in the Windows prompt.'),
                          OutlinedButton.icon(
                              icon: const Icon(Icons.key),
                              onPressed: busy
                                  ? null
                                  : () async {
                                      try {
                                        if (await launchUrl(
                                            Uri.parse(
                                                'https://dash.cloudflare.com/profile/api-tokens'),
                                            mode: LaunchMode
                                                .externalApplication)) {
                                          return;
                                        }
                                      } catch (_) {}
                                      if (mounted) {
                                        setState(() => error =
                                            'Open dash.cloudflare.com/profile/api-tokens in your browser.');
                                      }
                                    },
                              label: const Text('Create Cloudflare API token')),
                          CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              value: consent,
                              onChanged: busy
                                  ? null
                                  : (v) => setState(() => consent = v == true),
                              title: Text(
                                  'Install the Windows connector and publish the ERP login at $host. I have school approval and a current backup.')),
                          FilledButton.icon(
                              onPressed: busy || !consent
                                  ? null
                                  : () => automate(testOnly: configured),
                              icon: const Icon(Icons.cloud_sync_outlined),
                              label: Text(configured
                                  ? 'Retry remote test'
                                  : 'Install, configure DNS and test')),
                          if (!busy && !configured)
                            TextButton(
                                onPressed: () => automate(testOnly: true),
                                child: const Text('Test an existing tunnel')),
                          if (busy) const LinearProgressIndicator(),
                          const SizedBox(height: 16),
                          Text('Manual setup',
                              style: Theme.of(context).textTheme.titleMedium),
                        ] else
                          const Text(
                              'For automatic setup, sign in locally as a school administrator or principal on the Windows server.'),
                        const Text(
                            'On the Windows PC hosting the school database, finish school setup and install the matching ERP server update. Keep this PC powered on.'),
                        dashboard(),
                        const Text(
                            'In Networks, find Tunnels or Connectors. Create a Cloudflared tunnel. Choose Windows 64-bit, install the connector and run the dashboard service command in an administrator terminal on that PC.'),
                        copy('Suggested tunnel name',
                            'school-${host.split('.').first}'),
                        const Text(
                            'Keep the tunnel token private. Never paste it into the ERP. Do not forward router ports or expose PostgreSQL.'),
                        CheckboxListTile(
                            value: installed,
                            title: const Text(
                                'Cloudflare shows a healthy connector on the school server'),
                            onChanged: busy
                                ? null
                                : (v) => setState(() => installed = v == true)),
                      ],
                      if (page == 2) ...[
                        const Text(
                            'Add a Published application route on the tunnel. Use the school subdomain below. Leave the path blank.'),
                        copy('Hostname', host),
                        copy('Service type', 'HTTPS'),
                        copy('Service URL without scheme', '127.0.0.1:54800'),
                        const Text(
                            'Under additional TLS settings, set the origin server name and CA pool. Keep No TLS Verify switched off.'),
                        copy('Origin Server Name', 'localhost'),
                        copy('CA Pool on Windows',
                            r'C:\ProgramData\Omega\SchoolERP\config\cloudflare-origin.pem'),
                        const Text(
                            'Save the route. Bypass caching for this hostname. Do not enable a browser login challenge on the app API. Keep the default Cloudflare security protections.'),
                        dashboard(),
                        CheckboxListTile(
                            value: published,
                            title: const Text(
                                'I have saved the route and verified origin TLS settings'),
                            onChanged: (v) =>
                                setState(() => published = v == true)),
                      ],
                      if (page == 3) ...[
                        copy('Family and staff app address', 'https://$host'),
                        const Text(
                            'The wizard checks the public HTTPS address and compares the school certificate fingerprint before showing a single-use pairing code.'),
                        CheckboxListTile(
                            value: approved,
                            title: const Text(
                                'I control this address and approve pairing one device'),
                            onChanged: busy
                                ? null
                                : (v) => setState(() => approved = v == true)),
                        if (payload != null) ...[
                          const Text(
                              'Server matched. Give this code privately to one approved person. It expires in about 10 minutes.'),
                          InkWell(
                              onTap: () => showDialog<void>(
                                  context: context,
                                  builder: (ctx) => Dialog(
                                      backgroundColor: Colors.white,
                                      child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                                child: Image.memory(code!,
                                                    filterQuality:
                                                        FilterQuality.none)),
                                            TextButton(
                                                onPressed: () =>
                                                    Navigator.pop(ctx),
                                                child: const Text('Close'))
                                          ]))),
                              child: Image.memory(code!,
                                  width: 280,
                                  height: 280,
                                  filterQuality: FilterQuality.none,
                                  semanticLabel: 'Enlarge pairing QR')),
                          const Center(child: Text('Tap QR to enlarge')),
                          ExpansionTile(
                              title: const Text('Show pairing text'),
                              children: [
                                SelectableText(payload!,
                                    style: const TextStyle(fontSize: 12)),
                              ]),
                          const Text(
                              'On the device, turn off school Wi-Fi. Open Pair QR → Scan school QR, confirm the school address and sign in. You can also open a QR image. Check that the account sees only its authorized records. Repeat with a new code for each device.'),
                        ],
                        const Divider(),
                        const Text(
                            'To disconnect, remove the published route in Cloudflare. Revoke lost devices in Server Manager. Deleting a code from this screen does not revoke it.'),
                      ],
                      if (error != null)
                        Semantics(
                            liveRegion: true,
                            child: Text(error!,
                                style: TextStyle(
                                    color:
                                        Theme.of(context).colorScheme.error))),
                      const SizedBox(height: 16),
                      Wrap(spacing: 12, runSpacing: 8, children: [
                        if (page > 0)
                          OutlinedButton(
                              onPressed: busy
                                  ? null
                                  : () => setState(() {
                                        page--;
                                        error = null;
                                        code = null;
                                        payload = null;
                                        approved = false;
                                        if (page < 3) progress = null;
                                        if (page == 0) {
                                          consent = false;
                                          configured = false;
                                          installed = false;
                                          published = false;
                                        }
                                      }),
                              child: const Text('Back')),
                        FilledButton(
                            onPressed: !ready
                                ? null
                                : page == 3
                                    ? issue
                                    : advance,
                            child: Text(busy
                                ? 'Checking…'
                                : page < 3
                                    ? 'Continue'
                                    : payload == null
                                        ? 'Verify and pair'
                                        : 'Pair another device')),
                      ]),
                    ])),
          ))),
        ));
  }
}
