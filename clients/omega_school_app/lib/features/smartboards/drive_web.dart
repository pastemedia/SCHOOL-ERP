Future<DriveSession> connectDrive(
        bool google, String client, String secret) async =>
    throw UnsupportedError('Desktop only');

abstract class DriveSession {
  Future<List<Map<String, dynamic>>> list();
  Future<List<int>> download(Map<String, dynamic> item);
  bool get google;
  Future<void> upload(List<int> bytes, {String? syncName});
  Future<Map<String, dynamic>?> lookup(String name);
  Future<void> replace(Map<String, dynamic> item, List<int> bytes);
  void close();
}
