part of 'smartboards.dart';

enum SyncAction { push, pull, same, conflict }

SyncAction compareBoard(int revision, String digest, String localDigest,
    int? lastRevision, String? lastDigest) {
  if (localDigest == digest) return SyncAction.same;
  if (lastRevision == null || lastDigest == null) return SyncAction.conflict;
  if (lastRevision == revision && lastDigest == digest) return SyncAction.same;
  if (lastRevision == revision) return SyncAction.pull;
  if (lastDigest == digest) return SyncAction.push;
  return SyncAction.conflict;
}

class _BoardSync extends StatefulWidget {
  final OmegaApiClient api;
  final String scope;
  final VoidCallback refresh;
  const _BoardSync(this.api, this.scope, this.refresh, {super.key});
  @override
  State<_BoardSync> createState() => _SyncState();
}

class _SyncState extends State<_BoardSync> {
  DriveSession? drive;
  Timer? timer;
  bool active = false;
  String status = '', id = '', stamp = '';
  int revision = -1;
  final vault = SecureVault();

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  void stop() {
    timer?.cancel();
    drive?.close();
    drive = null;
    stamp = '';
    revision = -1;
  }

  Future<void> start() async {
    if (active) return;
    setState(() => active = true);
    try {
      final boards = await widget.api.boardList('files');
      if (!mounted) return;
      final selected = await showDialog<String>(
          context: context,
          builder: (ctx) => SimpleDialog(
                  title: const Text('Sync saved changes both ways'),
                  children: [
                    const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text(
                            'Choose a board. Changes sync every 30 seconds while Smartboards stays open. Deletions never sync.')),
                    for (final b in boards)
                      if (b['archived'] != true)
                        ListTile(
                            title: Text(b['title']),
                            onTap: () => Navigator.pop(ctx, b['id'])),
                    if (!boards.any((b) => b['archived'] != true))
                      const ListTile(title: Text('Save a board first.'))
                  ]));
      if (selected == null || !mounted) return;
      id = selected;
      await _provider(context, sync: (session) {
        drive = session;
      });
    } catch (_) {
      status = 'Sign-in failed.';
    } finally {
      if (mounted) setState(() => active = false);
    }
    if (!mounted || drive == null) return;
    timer = Timer.periodic(const Duration(seconds: 30), (_) => tick());
    await tick();
  }

  Future<void> tick() async {
    final session = drive;
    if (session == null || active) return;
    setState(() => active = true);
    try {
      final rows = await widget.api.boardList('files');
      final row =
          rows.singleWhere((r) => r['id'] == id && r['archived'] != true);
      final name = 'Omega-Sync-$id.json';
      final key = 'sync.${widget.scope}.${session.google}.$id';
      final previous =
          jsonDecode(await vault.readPersistent(key) ?? '{}') as _Json;
      final item = await session.lookup(name);
      final version = '${item?["id"]}:${item?["version"]}';
      if (item != null && version == stamp && revision == row['revision']) {
        return;
      }
      if (!mounted || drive != session) return;
      final local = await widget.api.boardRequest('files/$id');
      final bytes = utf8.encode(jsonEncode({
        'format': 'omega-board-1',
        'title': local['title'],
        'drawing': local['drawing']
      }));
      decodeBoardFile(bytes);
      final digest = sha256.convert(bytes).toString();
      int next = local['revision'];
      var hash = digest;
      if (item == null) {
        if (previous.isNotEmpty) {
          stop();
          status =
              'Cloud file missing. Check the account or restore a separate copy.';
          return;
        }
        if (!mounted || drive != session) return;
        await session.upload(bytes, syncName: name);
        status = 'Cloud file created';
      } else {
        final remote = await session.download(item);
        final doc = decodeBoardFile(remote);
        final remoteHash = sha256.convert(remote).toString();
        if (!mounted || drive != session) return;
        var action = compareBoard(
            next, remoteHash, digest, previous['revision'], previous['hash']);
        if (action == SyncAction.conflict &&
            ModalRoute.of(context)?.isCurrent == true) {
          final accept = await _confirm(context,
              'Both copies differ. Use cloud “${doc["title"]}” as the next school revision of “${local["title"]}”? Your current version remains in school history. Cancel to keep both unchanged.');
          if (!mounted || drive != session) return;
          if (accept) action = SyncAction.pull;
        }
        switch (action) {
          case SyncAction.same:
            hash = remoteHash;
            status = 'Up to date';
            break;
          case SyncAction.conflict:
            stop();
            status =
                'Versions differ. Restore the cloud copy separately to compare. Both files were kept.';
            return;
          case SyncAction.push:
            await session.replace(item, bytes);
            status = 'Uploaded saved changes';
            break;
          case SyncAction.pull:
            final result = await widget.api.boardRequest('files/$id',
                method: 'PUT', body: {...doc, 'revision': next});
            next = result['revision'];
            hash = remoteHash;
            if (mounted) widget.refresh();
            status = 'Downloaded changes. Reopen the board to see them.';
            break;
        }
      }
      if (!mounted || drive != session) return;
      await vault.writePersistent(
          key, jsonEncode({'revision': next, 'hash': hash}));
      stamp = version;
      revision = next;
    } catch (_) {
      stop();
      status =
          'Sync paused. Check access and sign in again. No automatic retry.';
    } finally {
      if (mounted) setState(() => active = false);
    }
  }

  @override
  Widget build(BuildContext context) =>
      Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
        OutlinedButton.icon(
            onPressed: active
                ? null
                : drive == null
                    ? start
                    : () {
                        stop();
                        setState(() => status = 'Sync stopped');
                      },
            icon: Icon(drive == null ? Icons.sync : Icons.sync_disabled),
            label: Text(active
                ? 'Checking…'
                : drive == null
                    ? 'Two-way cloud sync'
                    : 'Stop cloud sync')),
        if (drive != null)
          IconButton(
              onPressed: active ? null : tick,
              tooltip: 'Sync now',
              icon: const Icon(Icons.refresh)),
        if (status.isNotEmpty)
          Padding(padding: const EdgeInsets.all(8), child: Text(status))
      ]);
}
