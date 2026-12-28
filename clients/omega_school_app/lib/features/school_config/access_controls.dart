import 'package:flutter/material.dart';
import 'package:omega_api_client/omega_api_client.dart';

typedef RowData = Map<String, dynamic>;

class AccessControls extends StatefulWidget {
  final OmegaApiClient api;
  final bool admin;
  final String self;
  final Future<void> Function() reload;
  const AccessControls(
      {super.key,
      required this.api,
      required this.admin,
      required this.self,
      required this.reload});
  @override
  State<AccessControls> createState() => _AccessState();
}

class _AccessState extends State<AccessControls> {
  String tab = 'parents', query = '';
  bool busy = false;
  String? status;
  RowData links = {};
  Future<void> load() async {
    if (busy) return;
    setState(() {
      busy = true;
      status = null;
    });
    try {
      final rows = await widget.api.accessLinks();
      if (widget.admin) {
        rows['users'] = [
          for (final u in await widget.api.getUsers())
            if (u['id'] != widget.self)
              {
                ...u,
                'name': u['fullName'],
                'detail': "${u['email']} · ${(u['roles'] as List).join(', ')}"
              }
        ];
      }
      try {
        rows['delivery'] = await widget.api.deliveryStatus();
      } catch (_) {
        rows['delivery'] = null;
      }
      if (mounted) setState(() => links = rows);
    } catch (_) {
      if (mounted) {
        setState(
            () => status = 'Connect on the school network to manage access.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> change(RowData row, String action) async {
    final section = tab;
    final data = <String, dynamic>{'action': action};
    final form = GlobalKey<FormState>();
    const rights = {
      'academic': 'Academic records',
      'finance': 'Invoices and receipts',
      'notices': 'Notices',
      'chat': 'Class chat and prior messages'
    };
    if (section == 'parents') {
      data['revoked'] = action == 'Revoke';
      data['academic'] = row['canViewAcademic'];
      data['finance'] = row['canViewFinance'];
      data['notices'] = row['canReceiveNotices'];
      data['chat'] = row['canChat'];
    }
    final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
            builder: (ctx, update) => AlertDialog(
                    title: Text(action),
                    content: SingleChildScrollView(
                        child: Form(
                            key: form,
                            child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text("${row['name']} · ${row['detail']}"),
                                  if (section == 'parents' &&
                                      action != 'Revoke') ...[
                                    const Text(
                                        'Confirm the relationship and school records before granting access.'),
                                    for (final entry in rights.entries)
                                      CheckboxListTile(
                                          contentPadding: EdgeInsets.zero,
                                          title: Text(entry.value),
                                          value: data[entry.key] == true,
                                          onChanged: (v) =>
                                              update(() => data[entry.key] = v))
                                  ],
                                  if (section == 'users')
                                    const Text(
                                        'All existing sessions for this account will end.'),
                                  if (action == 'Replace role')
                                    DropdownButtonFormField<String>(
                                        decoration: const InputDecoration(
                                            labelText:
                                                'Replace all existing roles with'),
                                        items: [
                                          for (final r in [
                                            'SchoolAdmin',
                                            'Principal',
                                            'AdmissionClerk',
                                            'Teacher',
                                            'Accountant',
                                            'Cashier',
                                            'Librarian',
                                            'TransportClerk',
                                            'Guardian',
                                            'Student',
                                            'Auditor',
                                            'TechnicalSupport'
                                          ])
                                            DropdownMenuItem(
                                                value: r, child: Text(r))
                                        ],
                                        onChanged: (v) => data['role'] = v,
                                        validator: (v) =>
                                            v == null ? 'Choose a role' : null),
                                  if (action == 'Reset password')
                                    TextFormField(
                                        decoration: const InputDecoration(
                                            labelText: 'New password'),
                                        obscureText: true,
                                        enableSuggestions: false,
                                        autocorrect: false,
                                        validator: (v) => (v ?? '').length < 8
                                            ? 'At least 8 characters'
                                            : null,
                                        onSaved: (v) => data['password'] = v),
                                  TextFormField(
                                      decoration: const InputDecoration(
                                          labelText: 'Reason for audit log'),
                                      maxLength: 240,
                                      validator: (v) => (v ?? '').trim().isEmpty
                                          ? 'Enter a reason'
                                          : null,
                                      onSaved: (v) =>
                                          data['reason'] = v!.trim())
                                ]))),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('Cancel')),
                      FilledButton(
                          onPressed: () {
                            if (form.currentState!.validate()) {
                              form.currentState!.save();
                              Navigator.pop(ctx, true);
                            }
                          },
                          child: Text(action))
                    ])));
    if (ok != true || !mounted) return;
    setState(() => busy = true);
    try {
      await widget.api.changeAccess(section, row['id'], data);
      if (!mounted) return;
      setState(() => busy = false);
      await load();
      if (mounted) await widget.reload();
    } catch (e) {
      if (mounted) {
        setState(() {
          busy = false;
          status = e is OmegaApiException
              ? e.message
              : 'Update failed. Refresh and retry.';
        });
      }
    } finally {
      data.remove('password');
    }
  }

  @override
  Widget build(BuildContext context) {
    final rows = ((links[tab] as List?) ?? [])
        .cast<RowData>()
        .where(
            (r) => "${r['name']} ${r['detail']}".toLowerCase().contains(query))
        .toList();
    return Card(
        child: ExpansionTile(
            title: const Text('Manage access'),
            leading: const Icon(Icons.manage_accounts_outlined),
            onExpansionChanged: (open) {
              if (open) load();
            },
            children: [
          if (!busy && links.isNotEmpty)
            ExpansionTile(
              title: const Text('Notification queue'),
              subtitle: const Text('Accepted means the relay received the request. Delivery to phones is unconfirmed.'),
              children: [
                if (links['delivery'] == null)
                  const Text('Queue unavailable')
                else if ((links['delivery'] as List).isEmpty)
                  const Text('No queued messages')
                else
                  for (final row in links['delivery'] as List)
                    ListTile(title: Text("${row['status']} · ${row['count']}"),
                      subtitle: Text("Oldest entry · ${row['oldest']}")),
              ],
            ),
          Wrap(spacing: 8, children: [
            for (final item in {
              'parents': 'Parents',
              'teachers': 'Teachers',
              if (widget.admin) 'users': 'Accounts'
            }.entries)
              ChoiceChip(
                  label: Text(item.value),
                  selected: tab == item.key,
                  onSelected:
                      busy ? null : (_) => setState(() => tab = item.key)),
            IconButton(
                tooltip: 'Refresh',
                onPressed: busy ? null : load,
                icon: const Icon(Icons.refresh))
          ]),
          Padding(
              padding: const EdgeInsets.all(12),
              child: TextField(
                  decoration: const InputDecoration(
                      hintText: 'Search by name or class',
                      prefixIcon: Icon(Icons.search)),
                  onChanged: (v) =>
                      setState(() => query = v.toLowerCase().trim()))),
          if (busy) const LinearProgressIndicator(),
          if (status != null) Text(status!),
          if (!busy && status == null && rows.isEmpty)
            const Text('No matching records'),
          SizedBox(
              height: rows.isEmpty ? 12 : 320,
              child: ListView.builder(
                  itemCount: rows.length,
                  itemBuilder: (_, i) {
                    final r = rows[i];
                    final actions = tab == 'users'
                        ? [
                            r['isActive'] == true ? 'Suspend' : 'Restore',
                            'Replace role',
                            'Reset password'
                          ]
                        : tab == 'teachers'
                            ? ['Unassign']
                            : [
                                'Verify and save',
                                if (r['isRevoked'] != true) 'Revoke'
                              ];
                    final state = tab == 'parents'
                        ? (r['isRevoked'] == true
                            ? 'Revoked'
                            : r['isVerified'] == true
                                ? 'Verified'
                                : 'Pending verification')
                        : tab == 'users' && r['isActive'] == false
                            ? 'Suspended'
                            : 'Active';
                    return ListTile(
                        title: Text(r['name']),
                        subtitle: Text("${r['detail']} · $state"),
                        trailing: PopupMenuButton<String>(
                            tooltip: 'Manage access',
                            enabled: !busy,
                            onSelected: (v) => change(r, v),
                            itemBuilder: (_) => [
                                  for (final a in actions)
                                    PopupMenuItem(value: a, child: Text(a))
                                ]));
                  }))
        ]));
  }
}
