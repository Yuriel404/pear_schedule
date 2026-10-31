import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_ble_peripheral/flutter_ble_peripheral.dart';
import 'package:flutter_blue_plus/flutter_blue_plus.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/schedule_snapshot.dart';

/// 用 BLE GATT 在两台手机之间传课表码。
///
/// 发送端做 Peripheral（广播 + 提供 notify 特征值），接收端做 Central
/// （扫描 → 连接 → 订阅 → 拼包）。课表码有几 KB，必须分片发送。
///
/// 完成判定不靠长度头，而是**每次拼完就试着解析**：`ScheduleSnapshot.decode`
/// 只有在 base64 与 JSON 都完整时才返回非空，省掉一套长度协议。
class BleTransferService {
  BleTransferService();

  /// 私有 Service UUID，避免与周围其它 BLE 设备混淆。
  static const String serviceUuid = '6e6a7573-7420-636f-7572-736500000001';

  /// 发送端 notify、接收端订阅的特征值。
  static const String txUuid = '6e6a7573-7420-636f-7572-736500000002';

  /// 接收端写入验证码的特征值。
  static const String rxUuid = '6e6a7573-7420-636f-7572-736500000003';

  /// 广播名必须是 ASCII：中文在部分 Android 机型上会被截断或整包丢弃。
  static const String localName = 'LiCourse';

  /// 单次通知的字节数：偏保守，兼容未协商 MTU 的设备。
  static const int _chunkSize = 180;

  final FlutterBlePeripheral _peripheral = FlutterBlePeripheral();
  Uint8List _serverPayload = Uint8List(0);

  static void _log(String message) {
    if (kDebugMode) debugPrint('[BLE] $message');
  }

  /// 申请蓝牙相关权限；没有全部授予时返回 false。
  ///
  /// 不写进 initState：进页面就弹权限会让用户莫名其妙，必须由他点按钮触发。
  Future<bool> ensurePermissions() async {
    final statuses = await <Permission>[
      Permission.bluetoothScan,
      Permission.bluetoothAdvertise,
      Permission.bluetoothConnect,
      // Android 11 及以下扫描 BLE 仍需定位权限；12+ 因 neverForLocation 不需要。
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

  Future<bool> hasPermissions() async {
    final scan = await Permission.bluetoothScan.status;
    final connect = await Permission.bluetoothConnect.status;
    return scan.isGranted && connect.isGranted;
  }

  Future<bool> get isAdvertising => _peripheral.isAdvertising;
  Future<bool> get isSubscribed => _peripheral.isSubscribed;

  /// 有设备请求接收时触发，携带对方写来的验证码（可能为空）。
  ///
  /// BLE 广播对周围所有设备可见，订阅更是谁都能发起，所以不能在订阅时
  /// 直接推数据——必须由用户核对验证码后再点头，否则等于把课表无差别
  /// 广播给整间教室。
  Stream<bool> get onRequest => _requestController.stream;

  final StreamController<bool> _requestController =
      StreamController<bool>.broadcast();
  bool _waitingApproval = false;

  /// 发送端自己生成的验证码，只显示在本机屏幕上。
  ///
  /// 秘密必须握在**数据所有者**手里：接收方要把这串数字输回来，才证明它
  /// 确实是在你面前那台设备，而不是旁边随便连上来的手机。
  String _approveCode = '';
  String get approveCode => _approveCode;

  StreamSubscription<Uint8List>? _dataSub;

  /// 作为发送端开始广播，等对方连上来。
  ///
  /// 只广播、不发送：数据要等用户点「允许发送」后由 [approveAndSend] 推出。
  Future<void> startAdvertising(String payload) async {
    _serverPayload = Uint8List.fromList(utf8.encode(payload));
    _approveCode = (Random().nextInt(9000) + 1000).toString();
    _log('startAdvertising ${_serverPayload.length} bytes code=$_approveCode');
    await _peripheral.start(
      advertiseData: const AdvertiseDataCore(
        serviceUuid: serviceUuid,
        localName: localName,
      ),
      gattServer: const GattServerSettings(
        characteristics: [
          GattCharacteristic.notify(txUuid),
          // 接收方通过这个特征值把验证码写过来。
          GattCharacteristic.write(rxUuid),
        ],
      ),
    );
    await _dataSub?.cancel();
    _dataSub = _peripheral.onDataReceived.listen((bytes) {
      final input = utf8.decode(bytes, allowMalformed: true).trim();
      _log('central typed "$input" (expect $_approveCode)');
      final ok = input == _approveCode;
      _waitingApproval = ok;
      if (!_requestController.isClosed) _requestController.add(ok);
    });
    _log('advertising started, waiting for a central');
    unawaited(_watchSubscription());
  }

  /// 轮询等待订阅；一旦有人连上就通知界面，然后停在这里等用户决定。
  Future<void> _watchSubscription() async {
    for (var i = 0; i < 300; i += 1) {
      if (await _peripheral.isSubscribed) {
        // 只记一笔：真正的放行要等对方把验证码输过来（由 onDataReceived 判断）。
        _log('central subscribed, waiting for it to type the code');
        return;
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
    _log('no central within 60s');
  }

  /// 用户点了「允许发送」：把课表码推给已订阅的那台设备。
  Future<bool> approveAndSend() async {
    if (!_waitingApproval) return false;
    _waitingApproval = false;
    if (!await _peripheral.isSubscribed) {
      _log('central left before approval');
      return false;
    }
    _log('approved, pushing chunks');
    final bytes = _serverPayload;
    var offset = 0;
    while (offset < bytes.length) {
      final end = offset + _chunkSize > bytes.length
          ? bytes.length
          : offset + _chunkSize;
      try {
        _peripheral.sendData(
          Uint8List.fromList(bytes.sublist(offset, end)),
          characteristicUuid: txUuid,
        );
      } catch (error) {
        _log('sendData failed at $offset: $error');
        return false;
      }
      offset = end;
      // 留出时间给协议栈排空缓冲：发太快会丢包，接收端拼不完整。
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    _log('all ${bytes.length} bytes sent');
    return true;
  }

  /// 用户点了「拒绝」：立即停止广播，什么都不发。
  Future<void> reject() async {
    _waitingApproval = false;
    _log('rejected by user');
    await stopServer();
  }

  Future<void> dispose() async {
    await _dataSub?.cancel();
    await _requestController.close();
  }

  Future<void> stopServer() async {
    if (await _peripheral.isAdvertising) await _peripheral.stop();
    _log('advertising stopped');
  }

  /// 作为接收端：扫描 → 连接 → 订阅 → 拼包，直到能解析出课表码。
  ///
  /// 先按 service 过滤扫 8 秒，扫不到再退化成全量扫描。部分机型对带 service
  /// 过滤的扫描支持不好，只靠过滤会一直扫不到。
  Future<String?> receive({
    Duration timeout = const Duration(seconds: 45),
    Future<String?> Function()? requestCode,
  }) async {
    final completer = Completer<String?>();
    final buffer = <int>[];
    BluetoothDevice? target;
    StreamSubscription<List<ScanResult>>? scanSub;
    StreamSubscription<List<int>>? valueSub;

    Future<void> cleanUp() async {
      await FlutterBluePlus.stopScan();
      await valueSub?.cancel();
      await scanSub?.cancel();
      final device = target;
      if (device != null) {
        try {
          await device.disconnect();
        } catch (_) {
          // 已经断开就忽略。
        }
      }
    }

    bool matches(ScanResult result) {
      final uuids = result.advertisementData.serviceUuids
          .map((uuid) => uuid.str.toLowerCase());
      if (uuids.contains(serviceUuid)) return true;
      return result.advertisementData.advName == localName;
    }

    try {
      scanSub = FlutterBluePlus.onScanResults.listen((results) {
        for (final result in results) {
          _log(
            'seen ${result.device.remoteId} '
            'name=${result.advertisementData.advName} '
            'uuids=${result.advertisementData.serviceUuids.length}',
          );
          if (target != null) continue;
          if (!matches(result)) continue;
          _log('match ${result.device.remoteId}, connecting');
          target = result.device;
          unawaited(
            _collect(
              target!,
              buffer,
              completer,
              (sub) => valueSub = sub,
              requestCode,
            ),
          );
        }
      });

      _log('scan with service filter');
      await FlutterBluePlus.startScan(
        withServices: [Guid(serviceUuid)],
        timeout: const Duration(seconds: 8),
      );
      await Future<void>.delayed(const Duration(seconds: 9));
      if (target == null && !completer.isCompleted) {
        _log('filtered scan found nothing, fallback to full scan');
        await FlutterBluePlus.startScan(
          timeout: const Duration(seconds: 15),
        );
      }

      final text = await completer.future.timeout(
        timeout,
        onTimeout: () => null,
      );
      _log('receive result: ${text == null ? 'null' : '${text.length} chars'}');
      return text;
    } catch (error) {
      _log('receive failed: $error');
      return null;
    } finally {
      await cleanUp();
    }
  }

  Future<void> _collect(
    BluetoothDevice device,
    List<int> buffer,
    Completer<String?> completer,
    void Function(StreamSubscription<List<int>>) onSubscribed,
    Future<String?> Function()? requestCode,
  ) async {
    try {
      await FlutterBluePlus.stopScan();
      _log('connecting ${device.remoteId}');
      await device.connect(timeout: const Duration(seconds: 12));
      _log('connected, discovering services');
      final services = await device.discoverServices();
      final characteristics = services
          .expand((service) => service.characteristics)
          .toList();
      final characteristic = characteristics.firstWhere(
        (item) => item.uuid.str.toLowerCase() == txUuid,
        orElse: () => throw StateError('未找到课表特征值'),
      );
      // 让用户输入**对方屏幕上**的验证码，再写过去由对方校验。
      BluetoothCharacteristic? rx;
      for (final item in characteristics) {
        if (item.uuid.str.toLowerCase() == rxUuid) rx = item;
      }
      if (rx == null) {
        _log('rx characteristic missing, abort');
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      final code = await requestCode?.call();
      if (code == null || code.trim().isEmpty) {
        _log('user cancelled or left code empty, abort');
        if (!completer.isCompleted) completer.complete(null);
        return;
      }
      await rx.write(utf8.encode(code.trim()));
      _log('code sent: ${code.trim()}');
      await characteristic.setNotifyValue(true);
      _log('subscribed, waiting for chunks');
      onSubscribed(
        characteristic.onValueReceived.listen((data) {
          buffer.addAll(data);
          _log('chunk ${data.length} bytes, total ${buffer.length}');
          if (completer.isCompleted) return;
          final text = utf8.decode(buffer, allowMalformed: true);
          if (ScheduleSnapshot.decode(text) != null) {
            _log('decode ok, done');
            completer.complete(text);
          }
        }),
      );
    } catch (error) {
      _log('collect failed: $error');
      if (!completer.isCompleted) completer.complete(null);
    }
  }
}
