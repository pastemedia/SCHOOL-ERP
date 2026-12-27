part of 'smartboards.dart';

Future<_Json?> _provider(BuildContext context,
    {List<int>? upload, void Function(DriveSession)? sync}) async {
  final google = await showDialog<bool>(
      context: context,
      builder: (ctx) => SimpleDialog(
              title: Text(sync != null
                  ? 'Sync a saved board'
                  : upload == null
                      ? 'Restore a private copy'
                      : 'Upload a private copy'),
              children: [
                for (final g in [true, false])
                  SimpleDialogOption(
                      onPressed: () => Navigator.pop(ctx, g),
                      child: Text(g ? 'Google Drive' : 'Microsoft OneDrive'))
              ]));
  if (google == null || !context.mounted) return null;
  String client = '', secret = '';
  final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
              title: Text(
                  google ? 'Google desktop app' : 'Microsoft public client'),
              content: SingleChildScrollView(
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                    'Use the school’s registered desktop application. Only use an approved school account. ${sync == null ? 'Sign-in lasts for this transfer.' : 'Keep Smartboards open for automatic two-way sync until sign-out or expiry.'} ${sync != null ? "All saved pages are shared with this cloud account." : upload == null ? "Restore opens a separate copy." : "All pages will be uploaded."}'),
                TextField(
                    decoration: const InputDecoration(
                        labelText: 'Application client ID'),
                    onChanged: (v) => client = v.trim()),
                if (google)
                  TextField(
                      obscureText: true,
                      enableSuggestions: false,
                      autocorrect: false,
                      decoration: const InputDecoration(
                          labelText: 'Desktop client secret'),
                      onChanged: (v) => secret = v.trim())
              ])),
              actions: [
                TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Cancel')),
                FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Sign in'))
              ]));
  if (ok != true || !context.mounted) return null;
  DriveSession? session;
  final messenger = ScaffoldMessenger.of(context);
  try {
    if (client.isEmpty || google && secret.isEmpty) {
      throw const FormatException();
    }
    messenger.showSnackBar(
        const SnackBar(content: Text('Complete sign-in in your browser.')));
    final drive = session = await connectDrive(google, client, secret);
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) {
      return null;
    }
    if (sync != null) {
      sync(drive);
      session = null;
      return null;
    }
    if (upload != null) {
      await drive.upload(upload);
      if (context.mounted) {
        messenger.showSnackBar(
            const SnackBar(content: Text('Private copy uploaded.')));
      }
      return null;
    }
    final items = await drive.list();
    if (!context.mounted) return null;
    final item = await showDialog<_Json>(
        context: context,
        builder: (ctx) =>
            SimpleDialog(title: const Text('Recent copies (UTC)'), children: [
              if (items.isEmpty)
                const ListTile(title: Text('No copies available')),
              for (final row in items)
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, row),
                    child: Text(row['name']))
            ]));
    if (item != null) return decodeBoardFile(await drive.download(item));
  } catch (_) {
    if (context.mounted) {
      messenger.showSnackBar(const SnackBar(
          content: Text(
              'Transfer failed. Check the desktop registration, permission and file size.')));
    }
  } finally {
    session?.close();
  }
  return null;
}
