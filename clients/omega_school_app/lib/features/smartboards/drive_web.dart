Future<DriveSession> connectDrive(
        bool google, String client, String secret) async =>
    throw UnsupportedError('Desktop only');

abstract class DriveSession {
  Future<List<Map<String, dynamic>>> list();
  Future<List<int>> download(Map<String, dynamic> item);
  Future<void> upload(List<int> bytes);
  void close();
}
