import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class PrivateFiles {
  PrivateFiles._(this.root, this._key);

  final Directory root;
  final SecretKeyData _key;
  static const maxBytes = 20 * 1024 * 1024;
  static final _algorithm = DartAesGcm.with256bits();
  static final _magic = utf8.encode('PC-AES1:');
  static const _keyName = 'privateFiles.v1';

  static Future<PrivateFiles> open(Directory directory, FlutterSecureStorage secure) async {
    var encoded = await secure.read(key: _keyName);
    final marker = File('${directory.path}/vault.version');
    if (encoded == null) {
      if (await marker.exists() || await File('${directory.path}/encrypted.v1').exists()) {
        throw StateError('Device key unavailable.');
      }
      final key = await _algorithm.newSecretKey();
      encoded = base64Encode(await key.extractBytes());
      await secure.write(key: _keyName, value: encoded);
      if (await secure.read(key: _keyName) != encoded) throw StateError('Device key unavailable.');
    }
    final parent = directory.uri.pathSegments.where((v) => v.isNotEmpty).lastOrNull == 'conversations'
        ? directory.parent
        : directory;
    final vault = PrivateFiles._(Directory('${parent.path}/attachments'), SecretKeyData(base64Decode(encoded)));
    if (await marker.exists()) {
      vault.read(marker);
    } else {
      vault.write(marker, utf8.encode('PocketCode'));
    }
    return vault;
  }

  bool _sealed(List<int> bytes) =>
      bytes.length >= _magic.length && _magic.asMap().entries.every((entry) => bytes[entry.key] == entry.value);

  List<int> read(File file) {
    if (FileSystemEntity.isLinkSync(file.path)) throw const FormatException('Unsafe storage path.');
    final raw = file.readAsBytesSync();
    if (!_sealed(raw)) throw const FormatException('Unexpected storage format.');
    return _algorithm.decryptSync(
      SecretBox.fromConcatenation(Uint8List.sublistView(raw, _magic.length), nonceLength: 12, macLength: 16),
      secretKeyData: _key,
      aad: utf8.encode(file.uri.pathSegments.last),
    );
  }

  void write(File file, List<int> bytes) {
    final sealed = _algorithm.encryptSync(bytes, secretKeyData: _key, aad: utf8.encode(file.uri.pathSegments.last));
    final temp = File('${file.path}.tmp');
    if (FileSystemEntity.isLinkSync(temp.path)) throw const FormatException('Unsafe temporary file.');
    final output = temp.openSync(mode: FileMode.write);
    try {
      output.writeFromSync(_magic);
      output.writeFromSync(sealed.nonce);
      output.writeFromSync(sealed.cipherText);
      output.writeFromSync(sealed.mac.bytes);
      output.flushSync();
    } finally {
      output.closeSync();
    }
    temp.renameSync(file.path);
  }

  void migrate(Directory chats) {
    final done = File('${chats.path}/encrypted.v1');
    if (done.existsSync()) return;
    for (final folder in [chats, root]) {
      if (!folder.existsSync() || FileSystemEntity.isLinkSync(folder.path)) continue;
      for (final file in folder.listSync(followLinks: false).whereType<File>()) {
        final name = file.uri.pathSegments.last;
        if (folder == chats && name.startsWith('c_') && name.endsWith('.json.tmp')) {
          final target = File(file.path.substring(0, file.path.length - 4));
          if (target.existsSync()) {
            file.deleteSync();
            continue;
          }
          final temp = file.readAsBytesSync();
          if (!_sealed(temp)) {
            write(file, temp);
          }
          continue;
        }
        if (folder == chats && name != 'history.index' && !(name.startsWith('c_') && name.endsWith('.json'))) continue;
        if (folder == root && !RegExp(r'^\d+_').hasMatch(name)) continue;
        final bytes = file.readAsBytesSync();
        if (!_sealed(bytes)) write(file, bytes);
      }
    }
    done.writeAsStringSync('1', flush: true);
  }

  File owned(String path) {
    final file = File(path);
    if (FileSystemEntity.typeSync(root.path, followLinks: false) != FileSystemEntityType.directory ||
        FileSystemEntity.typeSync(path, followLinks: false) != FileSystemEntityType.file ||
        !FileSystemEntity.identicalSync(root.path, File(file.resolveSymbolicLinksSync()).parent.path)) {
      throw const FormatException('Reattach the file from this device.');
    }
    return file;
  }

  Future<Uint8List> attachment(String path) => Isolate.run(() {
        final file = owned(path);
        if (file.lengthSync() > maxBytes + 64) throw const FormatException('File exceeds 20 MB.');
        return Uint8List.fromList(read(file));
      });

  Future<String> store(Uint8List bytes) async {
    if (bytes.isEmpty || bytes.length > maxBytes) throw const FormatException('Invalid file size.');
    await root.create(recursive: true);
    if (FileSystemEntity.isLinkSync(root.path)) throw const FormatException('Unsafe directory.');
    final file =
        File('${root.path}/${DateTime.now().microsecondsSinceEpoch}_${base64UrlEncode(_algorithm.newNonce())}.bin');
    await Isolate.run(() => write(file, bytes));
    return file.path;
  }
}
