import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/schedule_snapshot.dart';

/// 扫描到的接收端。
class BleReceiver {
  const BleReceiver({
    required this.device,
    required this.label,
    required this.code,
  });

  final BluetoothDevice device;

  /// 展示名，例如「LikeC-A3F2」。
  final String label;

  /// 4 位标识，与对方屏幕上显示的一致，用于人工核对。
  final String code;
}

/// 用 BLE GATT 在两台设备间传课表码。
///
/// **角色分配（与早期版本相反）**：
/// - 接收端做 Peripheral：广播「我在等接收」，屏幕显示 4 位标识；
/// - 发送端做 Central：扫描列表、由用户点选目标，再把数据写过去。
///
/// 这样发送端能主动挑人——Peripheral 无法选择客户端，只有反过来才行。
/// 代价是数据方向从 notify 变成 write，分包与超时逻辑全部反向。
class BleTransferService {
  BleTransferService();

  static const String serviceUuid = '6e6a7573-7420-636f-7572-736500000001';

  /// 发送端写入课表数据的特征值。
  static const String dataUuid = '6e6a7573-7420-636f-7572-736500000002';

  static const String namePrefix = 'LikeC-';

  /// 自定义厂商 ID，仅用于本机识别（`0x4C43` = 'LC'）。
  ///
  /// Android 不广播 `localName`（库的注释已注明），只能把标识塞进
  /// manufacturerData；iOS/Windows 仍然读名字。
  static const int manufacturerId = 0x4C43;

  static const int chunkSize = 180;

  final FlutterBlePeripheral _peripheral = FlutterBlePeripheral();
  final StreamController<String> _receivedController =
      StreamController<String>.broadcast();
  StreamSubscription<Uint8List>? _dataSub;
  final List<int> _buffer = [];

  /// 本机作为接收端时的 4 位标识，广播名与屏幕上显示的是同一个。
  String _code = '';
  String get code => _code;

  /// 收到完整课表码时触发。
  Stream<String> get onReceived => _receivedController.stream;

  static void _log(String message) {
    if (kDebugMode) debugPrint('[BLE] $message');
  }

  Future<bool> ensurePermissions() async {
    final statuses = await <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      Permission.locationWhenInUse,
    ].request();
    final scan = statuses[Permission.bluetoothScan];
    final advertise = statuses[Permission.bluetoothAdvertise];
    final connect = statuses[Permission.bluetoothConnect];
    _log('permissions scan=$scan advertise=$advertise connect=$connect');
    return scan != PermissionStatus.denied &&
        advertise != PermissionStatus.denied &&
        connect != PermissionStatus.denied;
  }

  // === 接收端（Peripheral）===

  /// 开始等接收：广播 `LikeC-<标识>`，并准备接收写入的数据。
  ///
  /// [label] 是用户自定义的标识（如姓名拼音），非法字符会被剔除；
  /// 留空时退回 4 位随机码。
  Future<void> startReceiving({String? label}) async {
    _code = _sanitizeLabel(label);
    _buffer.clear();
    _log('startReceiving code=$_code');
    // 重复点「等待接收」时先停掉上一次广播，否则底层会报已在广播。
    if (await _peripheral.isAdvertising) await _peripheral.stop();
    await _peripheral.start(
      // Service UUID 必须广播：GATT 服务靠它被发现，去掉后对端
      // `discoverServices` 找不到特征值。它占 18 字节，所以标识只能很短：
      // Flags 3 + UUID 18 + 厂商数据 (2+2+4) = 29，刚好在 31 以内。
      advertiseData: AdvertiseDataCore(
        serviceUuid: serviceUuid,
        localName: '$namePrefix$_code',
        manufacturerId: manufacturerId,
        manufacturerData: Uint8List.fromList(utf8.encode(_code)),
      ),
      gattServer: const GattServerSettings(
        characteristics: [GattCharacteristic.write(dataUuid)],
      ),
    );
    await _dataSub?.cancel();
    _dataSub = _peripheral.onDataReceived.listen((bytes) {
      _buffer.addAll(bytes);
      _log('received ${bytes.length}B, total ${_buffer.length}B');
      final text = utf8.decode(_buffer, allowMalformed: true);
      if (ScheduleSnapshot.decode(text) == null) return;
      _log('decode ok, done');
      if (!_receivedController.isClosed) {
        _receivedController.add(text);
      }
      _buffer.clear();
    });
  }

  Future<void> stopReceiving() async {
    if (await _peripheral.isAdvertising) await _peripheral.stop();
    _log('stopReceiving');
  }

  /// 标识上限 4 位。
  ///
  /// 广播包只有 31 字节：Flags 3 + 128 位 UUID 18 + 厂商数据(2+2+N)，
  /// N 最多 4 才能不超限。再长底层会报 `ADVERTISE_FAILED_DATA_TOO_LARGE`。
  static const int maxLabelLength = 4;

  String _sanitizeLabel(String? raw) {
    final cleaned = (raw ?? '')
        .replaceAll(RegExp(r'[^A-Za-z0-9]'), '')
        .toLowerCase();
    if (cleaned.isEmpty) return _randomCode();
    return cleaned.length <= maxLabelLength
        ? cleaned
        : cleaned.substring(0, maxLabelLength);
  }

  String _randomCode() {
    const alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    final random = Random();
    return List.generate(
      4,
      (_) => alphabet[random.nextInt(alphabet.length)],
    ).join();
  }

  // === 发送端（Central）===

  /// 扫描在等接收的设备；同一台设备只保留一次。
  Future<List<BleReceiver>> scanReceivers({
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final found = <String, BleReceiver>{};
    StreamSubscription<List<ScanResult>>? sub;

    bool matches(ScanResult result) {
      // 广播里不再带 Service UUID，只认厂商 ID；iOS 的名字仍可作为兜底。
      final data = result.advertisementData.manufacturerData[manufacturerId];
      if (data != null && data.isNotEmpty) return true;
      return result.advertisementData.advName.startsWith(namePrefix);
    }

    try {
      sub = FlutterBluePlus.onScanResults.listen((results) {
        for (final result in results) {
          if (!matches(result)) continue;
          final id = result.device.remoteId.str;
          if (found.containsKey(id)) continue;
          // Android 不广播名字，标识在 manufacturerData 里；iOS 走名字兜底。
          final raw = result.advertisementData.manufacturerData[manufacturerId];
          var code = raw == null
              ? ''
              : utf8.decode(raw, allowMalformed: true).trim();
          if (code.isEmpty) {
            final name = result.advertisementData.advName;
            if (name.startsWith(namePrefix)) {
              code = name.substring(namePrefix.length);
            }
          }
          final label = code.isEmpty ? '未命名设备' : '$namePrefix$code';
          found[id] = BleReceiver(
            device: result.device,
            label: label,
            code: code,
          );
          _log('found $label ($id)');
        }
      });
      // UUID 已回到广播里，仍按它过滤：比全量扫描省电，也不会混进无关设备。
      await FlutterBluePlus.startScan(
        withServices: [Guid(serviceUuid)],
        timeout: timeout,
      );
      await Future<void>.delayed(timeout + const Duration(seconds: 1));
    } catch (error) {
      _log('scan failed: $error');
    } finally {
      await FlutterBluePlus.stopScan();
      await sub?.cancel();
    }
    return found.values.toList();
  }

  /// 连到指定接收端，把课表码分片写过去。
  Future<bool> sendTo(BleReceiver receiver, String payload) async {
    final bytes = utf8.encode(payload);
    BluetoothDevice? connected;
    try {
      _log('connecting ${receiver.label}');
      await receiver.device.connect(timeout: const Duration(seconds: 12));
      connected = receiver.device;
      final services = await receiver.device.discoverServices();
      final characteristic = services
          .expand((service) => service.characteristics)
          .firstWhere(
            (item) => item.uuid.str.toLowerCase() == dataUuid,
            orElse: () => throw StateError('未找到数据特征值'),
          );
      var offset = 0;
      while (offset < bytes.length) {
        final end = offset + chunkSize > bytes.length
            ? bytes.length
            : offset + chunkSize;
        // 必须带响应：无响应写入在弱信号下会静默丢包，接收端拼不完整。
        await characteristic.write(bytes.sublist(offset, end));
        offset = end;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      _log('sent ${bytes.length}B');
      return true;
    } catch (error) {
      _log('send failed: $error');
      return false;
    } finally {
      if (connected != null) {
        try {
          await connected.disconnect();
        } catch (_) {
          // 已经断开就忽略。
        }
      }
    }
  }

  Future<void> dispose() async {
    await _dataSub?.cancel();
    await _receivedController.close();
  }
}
