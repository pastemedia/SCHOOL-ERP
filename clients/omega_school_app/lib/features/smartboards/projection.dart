part of 'smartboards.dart';

bool get _canProject =>
    !kIsWeb &&
    [TargetPlatform.windows, TargetPlatform.android]
        .contains(defaultTargetPlatform);

class _Projection {
  static const channel = MethodChannel('omega/display');
  Timer? timer;
  String? session;
  bool writing = false;
  bool get running => session != null;
  Future<void> stop() async {
    timer?.cancel();
    final old = session;
    session = null;
    if (old != null) {
      try {
        await channel.invokeMethod('panelStop', {'session': old});
      } catch (_) {}
    }
  }

  Future<void> toggle(
      BuildContext context, GlobalKey area, VoidCallback refresh,
      {int Function()? version}) async {
    if (running) {
      await stop();
      if (context.mounted) refresh();
      return;
    }
    try {
      final panels = await channel.invokeListMethod<dynamic>('panelList') ?? [];
      if (!context.mounted) return;
      final display = await showDialog<int>(
          context: context,
          builder: (ctx) => SimpleDialog(
                  title: const Text('Present to a display'),
                  children: [
                    if (panels.isEmpty)
                      const ListTile(
                          title: Text(
                              'Connect a presentation-capable wireless or HDMI display first.')),
                    for (final device in panels)
                      ListTile(
                          leading: const Icon(Icons.cast),
                          title: Text(device['name']),
                          onTap: () => Navigator.pop(ctx, device['id']))
                  ]));
      if (display == null || !context.mounted) return;
      final token = const Uuid().v4();
      session = token;
      if (await channel.invokeMethod<bool>(
              'panelStart', {'session': token, 'display': display}) !=
          true) {
        throw StateError('display');
      }
      if (!context.mounted || session != token) {
        await stop();
        return;
      }
      refresh();
      int? last;
      int idle = 0;
      timer = Timer.periodic(const Duration(milliseconds: 160), (_) async {
        if (writing || session != token) return;
        final now = version?.call();
        if (now != null && now == last && ++idle < 32) return;
        idle = 0;
        writing = true;
        try {
          await WidgetsBinding.instance.endOfFrame;
          if (session != token) return;
          final box =
              area.currentContext?.findRenderObject() as RenderRepaintBoundary?;
          if (box == null || !box.attached || box.size.isEmpty) {
            throw StateError('surface');
          }
          final image = await box.toImage(
              pixelRatio: math.min(2, 1280 / box.size.longestSide));
          final width = image.width, height = image.height;
          final ByteData? data;
          try {
            data = await image.toByteData(
                format: defaultTargetPlatform == TargetPlatform.windows
                    ? ui.ImageByteFormat.rawRgba
                    : ui.ImageByteFormat.png);
          } finally {
            image.dispose();
          }
          if (session != token) return;
          if (await channel.invokeMethod<bool>('panelFrame', {
                'session': token,
                'width': width,
                'height': height,
                'image': data!.buffer.asUint8List()
              }) !=
              true) {
            throw StateError('lost');
          }
          last = now;
        } catch (_) {
          if (session == token) {
            await stop();
            if (context.mounted) refresh();
          }
        } finally {
          writing = false;
        }
      });
    } catch (_) {
      await stop();
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Display unavailable. Reconnect and retry.')));
      }
    }
  }
}
