bool get supportsMirror => false;
Future<void> mirrorBoard(
        String folder, String id, int revision, String content) async =>
    throw UnsupportedError('Use the file picker');
