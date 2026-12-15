# 第三方组件清单

梨课程（南京理工大学课程表）v1.2.2+10126。本文件是随包分发的第三方组件索引，由 `tool/gen_third_party_notices.py` 生成，勿手工编辑。

覆盖四类来源：应用 Dart/Flutter 运行时（133）、应用 Android 原生（131）、服务端与工具链、开发与构建期依赖（Dart 20 + npm 3）。前两类随安装包分发，后两类不随包分发，分节列出以免混淆。

许可证全文不在此处重复：Flutter 构建会把 Dart 依赖的 LICENSE 汇总进产物 `NOTICES`（Web 端位于 `assets/NOTICES`）；Android 库的许可声明随各库 POM/AAR 分发；应用内「关于 → 开源许可」读的是同一份 Flutter 数据。

```powershell
flutter pub get
python tool/gen_third_party_notices.py
python tool/gen_third_party_notices.py --check    # CI 校验是否为最新
```

## 一、应用：Dart / Flutter 运行时依赖（133 个，随包分发）

| 组件 | 版本 | 许可证 | 地址 |
| --- | --- | --- | --- |
| archive | 4.3.0 | MIT | <https://pub.dev/packages/archive> |
| args | 2.7.0 | BSD-3-Clause | <https://pub.dev/packages/args> |
| asn1lib | 1.6.5 | BSD-2-Clause | <https://pub.dev/packages/asn1lib> |
| async | 2.13.1 | BSD-3-Clause | <https://pub.dev/packages/async> |
| bluez | 0.8.3 | MPL-2.0 | <https://pub.dev/packages/bluez> |
| characters | 1.4.1 | BSD-3-Clause | <https://pub.dev/packages/characters> |
| clarity_flutter | 1.10.0 | MIT | <https://pub.dev/packages/clarity_flutter> |
| clock | 1.1.3 | Apache-2.0 | <https://pub.dev/packages/clock> |
| collection | 1.19.1 | BSD-3-Clause | <https://pub.dev/packages/collection> |
| convert | 3.1.2 | BSD-3-Clause | <https://pub.dev/packages/convert> |
| cross_file | 0.3.5+5 | BSD-3-Clause | <https://pub.dev/packages/cross_file> |
| crypto | 3.0.7 | BSD-3-Clause | <https://pub.dev/packages/crypto> |
| csslib | 1.0.2 | BSD-3-Clause | <https://pub.dev/packages/csslib> |
| cupertino_icons | 1.0.9 | MIT | <https://pub.dev/packages/cupertino_icons> |
| dbus | 0.7.15 | MPL-2.0 | <https://pub.dev/packages/dbus> |
| encrypt | 5.0.3 | BSD-3-Clause | <https://pub.dev/packages/encrypt> |
| excel2003 | 1.0.0 | MIT | <https://pub.dev/packages/excel2003> |
| ffi | 2.2.0 | BSD-3-Clause | <https://pub.dev/packages/ffi> |
| file | 7.0.1 | BSD-3-Clause | <https://pub.dev/packages/file> |
| file_picker | 10.3.10 | MIT | <https://pub.dev/packages/file_picker> |
| file_selector_linux | 0.9.4+1 | BSD-3-Clause | <https://pub.dev/packages/file_selector_linux> |
| file_selector_macos | 0.9.5+1 | BSD-3-Clause | <https://pub.dev/packages/file_selector_macos> |
| file_selector_platform_interface | 2.7.0 | BSD-3-Clause | <https://pub.dev/packages/file_selector_platform_interface> |
| file_selector_windows | 0.9.3+6 | BSD-3-Clause | <https://pub.dev/packages/file_selector_windows> |
| fixnum | 1.1.1 | BSD-3-Clause | <https://pub.dev/packages/fixnum> |
| flutter_ble_peripheral | 3.1.0 | BSD-3-Clause | <https://pub.dev/packages/flutter_ble_peripheral> |
| flutter_blue_plus | 1.36.8 | BSD-3-Clause | <https://pub.dev/packages/flutter_blue_plus> |
| flutter_blue_plus_android | 7.0.4 | BSD-3-Clause | <https://pub.dev/packages/flutter_blue_plus_android> |
| flutter_blue_plus_darwin | 7.0.3 | BSD-3-Clause | <https://pub.dev/packages/flutter_blue_plus_darwin> |
| flutter_blue_plus_linux | 7.0.3 | BSD-3-Clause | <https://pub.dev/packages/flutter_blue_plus_linux> |
| flutter_blue_plus_platform_interface | 7.0.0 | BSD-3-Clause | <https://pub.dev/packages/flutter_blue_plus_platform_interface> |
| flutter_blue_plus_web | 7.0.2 | BSD-3-Clause | <https://pub.dev/packages/flutter_blue_plus_web> |
| flutter_local_notifications | 22.3.1 | BSD-3-Clause | <https://pub.dev/packages/flutter_local_notifications> |
| flutter_local_notifications_linux | 8.0.1 | BSD-3-Clause | <https://pub.dev/packages/flutter_local_notifications_linux> |
| flutter_local_notifications_platform_interface | 12.2.0 | BSD-3-Clause | <https://pub.dev/packages/flutter_local_notifications_platform_interface> |
| flutter_local_notifications_web | 1.0.0 | BSD-3-Clause | <https://pub.dev/packages/flutter_local_notifications_web> |
| flutter_local_notifications_windows | 3.1.1 | BSD-3-Clause | <https://pub.dev/packages/flutter_local_notifications_windows> |
| flutter_plugin_android_lifecycle | 2.0.35 | BSD-3-Clause | <https://pub.dev/packages/flutter_plugin_android_lifecycle> |
| html | 0.15.7 | MIT | <https://pub.dev/packages/html> |
| http | 1.6.0 | BSD-3-Clause | <https://pub.dev/packages/http> |
| http_parser | 4.1.2 | BSD-3-Clause | <https://pub.dev/packages/http_parser> |
| image | 4.10.1 | MIT | <https://pub.dev/packages/image> |
| image_picker | 1.2.3 | BSD-3-Clause | <https://pub.dev/packages/image_picker> |
| image_picker_android | 0.8.13+23 | BSD-3-Clause | <https://pub.dev/packages/image_picker_android> |
| image_picker_for_web | 3.1.1 | BSD-3-Clause | <https://pub.dev/packages/image_picker_for_web> |
| image_picker_ios | 0.8.13+7 | BSD-3-Clause | <https://pub.dev/packages/image_picker_ios> |
| image_picker_linux | 0.2.2 | BSD-3-Clause | <https://pub.dev/packages/image_picker_linux> |
| image_picker_macos | 0.2.2+1 | BSD-3-Clause | <https://pub.dev/packages/image_picker_macos> |
| image_picker_platform_interface | 2.11.1 | BSD-3-Clause | <https://pub.dev/packages/image_picker_platform_interface> |
| image_picker_windows | 0.2.2 | BSD-3-Clause | <https://pub.dev/packages/image_picker_windows> |
| intl | 0.20.3 | BSD-3-Clause | <https://pub.dev/packages/intl> |
| jni | 1.0.3 | BSD-3-Clause | <https://pub.dev/packages/jni> |
| jni_flutter | 1.0.3 | BSD-3-Clause | <https://pub.dev/packages/jni_flutter> |
| jni_util | 1.0.0 | BSD-3-Clause | <https://pub.dev/packages/jni_util> |
| js | 0.7.2 | BSD-3-Clause | <https://pub.dev/packages/js> |
| json_annotation | 4.12.0 | BSD-3-Clause | <https://pub.dev/packages/json_annotation> |
| logging | 1.3.0 | BSD-3-Clause | <https://pub.dev/packages/logging> |
| material_color_utilities | 0.13.0 | Apache-2.0 | <https://pub.dev/packages/material_color_utilities> |
| meta | 1.19.0 | BSD-3-Clause | <https://pub.dev/packages/meta> |
| mime | 2.1.0 | BSD-3-Clause | <https://pub.dev/packages/mime> |
| objective_c | 9.6.1 | BSD-3-Clause | <https://pub.dev/packages/objective_c> |
| open_filex | 4.7.0 | BSD-3-Clause | <https://pub.dev/packages/open_filex> |
| package_config | 3.0.0 | BSD-3-Clause | <https://pub.dev/packages/package_config> |
| package_info_plus | 8.3.1 | BSD-3-Clause | <https://pub.dev/packages/package_info_plus> |
| package_info_plus_platform_interface | 3.2.1 | BSD-3-Clause | <https://pub.dev/packages/package_info_plus_platform_interface> |
| path | 1.9.1 | BSD-3-Clause | <https://pub.dev/packages/path> |
| path_provider | 2.1.6 | BSD-3-Clause | <https://pub.dev/packages/path_provider> |
| path_provider_android | 2.3.1 | BSD-3-Clause | <https://pub.dev/packages/path_provider_android> |
| path_provider_foundation | 2.6.0 | BSD-3-Clause | <https://pub.dev/packages/path_provider_foundation> |
| path_provider_linux | 2.2.2 | BSD-3-Clause | <https://pub.dev/packages/path_provider_linux> |
| path_provider_platform_interface | 2.1.3 | BSD-3-Clause | <https://pub.dev/packages/path_provider_platform_interface> |
| path_provider_windows | 2.3.0 | BSD-3-Clause | <https://pub.dev/packages/path_provider_windows> |
| permission_handler | 11.3.0 | MIT | <https://pub.dev/packages/permission_handler> |
| permission_handler_android | 12.1.0 | MIT | <https://pub.dev/packages/permission_handler_android> |
| permission_handler_apple | 9.6.4 | MIT | <https://pub.dev/packages/permission_handler_apple> |
| permission_handler_html | 0.1.4+1 | MIT | <https://pub.dev/packages/permission_handler_html> |
| permission_handler_platform_interface | 4.4.1 | MIT | <https://pub.dev/packages/permission_handler_platform_interface> |
| permission_handler_windows | 0.2.2 | MIT | <https://pub.dev/packages/permission_handler_windows> |
| petitparser | 7.1.0 | MIT | <https://pub.dev/packages/petitparser> |
| platform | 3.2.0 | BSD-3-Clause | <https://pub.dev/packages/platform> |
| plugin_platform_interface | 2.1.8 | BSD-3-Clause | <https://pub.dev/packages/plugin_platform_interface> |
| pointycastle | 3.9.1 | MIT | <https://pub.dev/packages/pointycastle> |
| posix | 6.5.2 | MIT | <https://pub.dev/packages/posix> |
| protobuf | 6.1.0 | BSD-3-Clause | <https://pub.dev/packages/protobuf> |
| pub_semver | 2.2.1 | BSD-3-Clause | <https://pub.dev/packages/pub_semver> |
| qr | 3.0.2 | BSD-3-Clause | <https://pub.dev/packages/qr> |
| qr_flutter | 4.1.0 | BSD-3-Clause | <https://pub.dev/packages/qr_flutter> |
| rxdart | 0.28.0 | Apache-2.0 | <https://pub.dev/packages/rxdart> |
| share_plus | 12.0.2 | BSD-3-Clause | <https://pub.dev/packages/share_plus> |
| share_plus_platform_interface | 6.1.0 | BSD-3-Clause | <https://pub.dev/packages/share_plus_platform_interface> |
| shared_preferences | 2.5.5 | BSD-3-Clause | <https://pub.dev/packages/shared_preferences> |
| shared_preferences_android | 2.4.28 | BSD-3-Clause | <https://pub.dev/packages/shared_preferences_android> |
| shared_preferences_foundation | 2.5.7 | BSD-3-Clause | <https://pub.dev/packages/shared_preferences_foundation> |
| shared_preferences_linux | 2.4.1 | BSD-3-Clause | <https://pub.dev/packages/shared_preferences_linux> |
| shared_preferences_platform_interface | 2.4.2 | BSD-3-Clause | <https://pub.dev/packages/shared_preferences_platform_interface> |
| shared_preferences_web | 2.4.3 | BSD-3-Clause | <https://pub.dev/packages/shared_preferences_web> |
| shared_preferences_windows | 2.4.1 | BSD-3-Clause | <https://pub.dev/packages/shared_preferences_windows> |
| source_span | 1.10.2 | BSD-3-Clause | <https://pub.dev/packages/source_span> |
| string_scanner | 1.4.1 | BSD-3-Clause | <https://pub.dev/packages/string_scanner> |
| term_glyph | 1.2.2 | BSD-3-Clause | <https://pub.dev/packages/term_glyph> |
| timezone | 0.11.1 | BSD-2-Clause | <https://pub.dev/packages/timezone> |
| typed_data | 1.4.0 | BSD-3-Clause | <https://pub.dev/packages/typed_data> |
| url_launcher | 6.3.2 | BSD-3-Clause | <https://pub.dev/packages/url_launcher> |
| url_launcher_android | 6.3.33 | BSD-3-Clause | <https://pub.dev/packages/url_launcher_android> |
| url_launcher_ios | 6.4.2 | BSD-3-Clause | <https://pub.dev/packages/url_launcher_ios> |
| url_launcher_linux | 3.2.3 | BSD-3-Clause | <https://pub.dev/packages/url_launcher_linux> |
| url_launcher_macos | 3.2.6 | BSD-3-Clause | <https://pub.dev/packages/url_launcher_macos> |
| url_launcher_platform_interface | 2.3.2 | BSD-3-Clause | <https://pub.dev/packages/url_launcher_platform_interface> |
| url_launcher_web | 2.4.3 | BSD-3-Clause | <https://pub.dev/packages/url_launcher_web> |
| url_launcher_windows | 3.1.6 | BSD-3-Clause | <https://pub.dev/packages/url_launcher_windows> |
| uuid | 4.6.0 | MIT | <https://pub.dev/packages/uuid> |
| vector_math | 2.4.3 | BSD-3-Clause | <https://pub.dev/packages/vector_math> |
| video_player | 2.14.1 | BSD-3-Clause | <https://pub.dev/packages/video_player> |
| video_player_android | 2.12.4 | BSD-3-Clause | <https://pub.dev/packages/video_player_android> |
| video_player_avfoundation | 2.12.4 | BSD-3-Clause | <https://pub.dev/packages/video_player_avfoundation> |
| video_player_platform_interface | 6.9.0 | BSD-3-Clause | <https://pub.dev/packages/video_player_platform_interface> |
| video_player_web | 2.4.0 | BSD-3-Clause | <https://pub.dev/packages/video_player_web> |
| web | 1.1.1 | BSD-3-Clause | <https://pub.dev/packages/web> |
| webview_flutter | 4.14.1 | BSD-3-Clause | <https://pub.dev/packages/webview_flutter> |
| webview_flutter_android | 4.14.1 | BSD-3-Clause | <https://pub.dev/packages/webview_flutter_android> |
| webview_flutter_platform_interface | 2.15.1 | BSD-3-Clause | <https://pub.dev/packages/webview_flutter_platform_interface> |
| webview_flutter_wkwebview | 3.27.2 | BSD-3-Clause | <https://pub.dev/packages/webview_flutter_wkwebview> |
| win32 | 5.15.0 | BSD-3-Clause | <https://pub.dev/packages/win32> |
| workmanager | 0.10.10 | MIT | <https://pub.dev/packages/workmanager> |
| workmanager_android | 0.10.9 | MIT | <https://pub.dev/packages/workmanager_android> |
| workmanager_apple | 0.9.11 | MIT | <https://pub.dev/packages/workmanager_apple> |
| workmanager_linux | 0.1.1+1 | MIT | <https://pub.dev/packages/workmanager_linux> |
| workmanager_platform_interface | 0.10.5 | MIT | <https://pub.dev/packages/workmanager_platform_interface> |
| workmanager_web | 0.2.0 | MIT | <https://pub.dev/packages/workmanager_web> |
| xdg_directories | 1.1.0 | BSD-3-Clause | <https://pub.dev/packages/xdg_directories> |
| xml | 7.1.0 | MIT | <https://pub.dev/packages/xml> |
| xxh3 | 1.2.0 | MIT | <https://pub.dev/packages/xxh3> |
| yaml | 3.1.4 | MIT | <https://pub.dev/packages/yaml> |

## 二、应用：Android 原生依赖（131 个，随包分发）

由 `gradlew :app:dependencies --configuration releaseRuntimeClasspath` 解析（快照生成于 2026-12-14），已按 Gradle 解析后的版本列出。许可证按发布方归属：`androidx.*`、`com.google.*`、`org.jetbrains*`、`org.jspecify`、`org.apache.tika`、`commons-io`、`com.squareup.okio`、`com.getkeepsafe.relinker` 为 Apache-2.0，`org.slf4j` 为 MIT。

| 模块 | 版本 | 许可证 |
| --- | --- | --- |
| androidx.activity:activity | 1.13.0 | Apache-2.0 |
| androidx.activity:activity-ktx | 1.13.0 | Apache-2.0 |
| androidx.annotation:annotation | 1.10.0 | Apache-2.0 |
| androidx.annotation:annotation-experimental | 1.4.1 | Apache-2.0 |
| androidx.annotation:annotation-jvm | 1.10.0 | Apache-2.0 |
| androidx.appcompat:appcompat | 1.6.1 | Apache-2.0 |
| androidx.appcompat:appcompat-resources | 1.6.1 | Apache-2.0 |
| androidx.arch.core:core-common | 2.2.0 | Apache-2.0 |
| androidx.arch.core:core-runtime | 2.2.0 | Apache-2.0 |
| androidx.asynclayoutinflater:asynclayoutinflater | 1.0.0 | Apache-2.0 |
| androidx.browser:browser | 1.9.0 | Apache-2.0 |
| androidx.collection:collection | 1.4.2 | Apache-2.0 |
| androidx.collection:collection-jvm | 1.4.2 | Apache-2.0 |
| androidx.collection:collection-ktx | 1.4.2 | Apache-2.0 |
| androidx.compose.runtime:runtime-annotation | 1.9.0 | Apache-2.0 |
| androidx.compose.runtime:runtime-annotation-android | 1.9.0 | Apache-2.0 |
| androidx.concurrent:concurrent-futures | 1.1.0 | Apache-2.0 |
| androidx.concurrent:concurrent-futures-ktx | 1.1.0 | Apache-2.0 |
| androidx.coordinatorlayout:coordinatorlayout | 1.0.0 | Apache-2.0 |
| androidx.core:core | 1.18.0 | Apache-2.0 |
| androidx.core:core-ktx | 1.18.0 | Apache-2.0 |
| androidx.core:core-viewtree | 1.0.0 | Apache-2.0 |
| androidx.cursoradapter:cursoradapter | 1.0.0 | Apache-2.0 |
| androidx.customview:customview | 1.1.0 | Apache-2.0 |
| androidx.datastore:datastore | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-android | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-core | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-core-android | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-core-okio | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-core-okio-jvm | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-preferences | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-preferences-android | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-preferences-core | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-preferences-core-android | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-preferences-external-protobuf | 1.1.7 | Apache-2.0 |
| androidx.datastore:datastore-preferences-proto | 1.1.7 | Apache-2.0 |
| androidx.documentfile:documentfile | 1.0.0 | Apache-2.0 |
| androidx.drawerlayout:drawerlayout | 1.0.0 | Apache-2.0 |
| androidx.emoji2:emoji2 | 1.2.0 | Apache-2.0 |
| androidx.emoji2:emoji2-views-helper | 1.2.0 | Apache-2.0 |
| androidx.exifinterface:exifinterface | 1.4.2 | Apache-2.0 |
| androidx.fragment:fragment | 1.7.1 | Apache-2.0 |
| androidx.fragment:fragment-ktx | 1.7.1 | Apache-2.0 |
| androidx.interpolator:interpolator | 1.0.0 | Apache-2.0 |
| androidx.legacy:legacy-support-core-ui | 1.0.0 | Apache-2.0 |
| androidx.legacy:legacy-support-core-utils | 1.0.0 | Apache-2.0 |
| androidx.lifecycle:lifecycle-common | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-common-java8 | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-common-jvm | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-livedata | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-livedata-core | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-livedata-core-ktx | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-process | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-runtime | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-runtime-android | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-runtime-ktx | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-runtime-ktx-android | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-service | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-viewmodel | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-viewmodel-android | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-viewmodel-ktx | 2.8.7 | Apache-2.0 |
| androidx.lifecycle:lifecycle-viewmodel-savedstate | 2.8.7 | Apache-2.0 |
| androidx.loader:loader | 1.0.0 | Apache-2.0 |
| androidx.localbroadcastmanager:localbroadcastmanager | 1.0.0 | Apache-2.0 |
| androidx.media:media | 1.1.0 | Apache-2.0 |
| androidx.media3:media3-common | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-container | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-database | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-datasource | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-decoder | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-exoplayer | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-exoplayer-dash | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-exoplayer-hls | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-exoplayer-rtsp | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-exoplayer-smoothstreaming | 1.9.2 | Apache-2.0 |
| androidx.media3:media3-extractor | 1.9.2 | Apache-2.0 |
| androidx.navigationevent:navigationevent | 1.0.0 | Apache-2.0 |
| androidx.navigationevent:navigationevent-android | 1.0.0 | Apache-2.0 |
| androidx.preference:preference | 1.2.1 | Apache-2.0 |
| androidx.print:print | 1.0.0 | Apache-2.0 |
| androidx.profileinstaller:profileinstaller | 1.4.0 | Apache-2.0 |
| androidx.recyclerview:recyclerview | 1.0.0 | Apache-2.0 |
| androidx.resourceinspection:resourceinspection-annotation | 1.0.1 | Apache-2.0 |
| androidx.room:room-common | 2.7.0 | Apache-2.0 |
| androidx.room:room-common-jvm | 2.7.0 | Apache-2.0 |
| androidx.room:room-runtime | 2.7.0 | Apache-2.0 |
| androidx.room:room-runtime-android | 2.7.0 | Apache-2.0 |
| androidx.savedstate:savedstate | 1.2.1 | Apache-2.0 |
| androidx.savedstate:savedstate-ktx | 1.2.1 | Apache-2.0 |
| androidx.slidingpanelayout:slidingpanelayout | 1.2.0 | Apache-2.0 |
| androidx.sqlite:sqlite | 2.5.0 | Apache-2.0 |
| androidx.sqlite:sqlite-android | 2.5.0 | Apache-2.0 |
| androidx.sqlite:sqlite-framework | 2.5.0 | Apache-2.0 |
| androidx.sqlite:sqlite-framework-android | 2.5.0 | Apache-2.0 |
| androidx.startup:startup-runtime | 1.1.1 | Apache-2.0 |
| androidx.swiperefreshlayout:swiperefreshlayout | 1.0.0 | Apache-2.0 |
| androidx.tracing:tracing | 1.2.0 | Apache-2.0 |
| androidx.tracing:tracing-ktx | 1.2.0 | Apache-2.0 |
| androidx.transition:transition | 1.4.1 | Apache-2.0 |
| androidx.vectordrawable:vectordrawable | 1.1.0 | Apache-2.0 |
| androidx.vectordrawable:vectordrawable-animated | 1.1.0 | Apache-2.0 |
| androidx.versionedparcelable:versionedparcelable | 1.1.1 | Apache-2.0 |
| androidx.viewpager:viewpager | 1.0.0 | Apache-2.0 |
| androidx.webkit:webkit | 1.15.0 | Apache-2.0 |
| androidx.window:window | 1.2.0 | Apache-2.0 |
| androidx.window:window-java | 1.2.0 | Apache-2.0 |
| androidx.window.extensions.core:core | 1.0.0 | Apache-2.0 |
| androidx.work:work-runtime | 2.11.2 | Apache-2.0 |
| com.getkeepsafe.relinker:relinker | 1.4.5 | Apache-2.0 |
| com.google.code.gson:gson | 2.12.0 | Apache-2.0 |
| com.google.errorprone:error_prone_annotations | 2.36.0 | Apache-2.0 |
| com.google.guava:failureaccess | 1.0.2 | Apache-2.0 |
| com.google.guava:guava | 33.3.1-android | Apache-2.0 |
| com.google.guava:listenablefuture | 9999.0-empty-to-avoid-conflict-with-guava | Apache-2.0 |
| com.squareup.okio:okio | 3.4.0 | Apache-2.0 |
| com.squareup.okio:okio-jvm | 3.4.0 | Apache-2.0 |
| commons-io:commons-io | 2.20.0 | Apache-2.0 |
| org.apache.tika:tika-core | 3.2.3 | Apache-2.0 |
| org.jetbrains:annotations | 23.0.0 | Apache-2.0 |
| org.jetbrains.kotlin:kotlin-android-extensions-runtime | 1.9.22 | Apache-2.0 |
| org.jetbrains.kotlin:kotlin-bom | 1.8.0 | Apache-2.0 |
| org.jetbrains.kotlin:kotlin-parcelize-runtime | 1.9.22 | Apache-2.0 |
| org.jetbrains.kotlin:kotlin-stdlib | 2.4.0 | Apache-2.0 |
| org.jetbrains.kotlin:kotlin-stdlib-jdk7 | 1.8.0 | Apache-2.0 |
| org.jetbrains.kotlin:kotlin-stdlib-jdk8 | 1.8.0 | Apache-2.0 |
| org.jetbrains.kotlinx:kotlinx-coroutines-android | 1.9.0 | Apache-2.0 |
| org.jetbrains.kotlinx:kotlinx-coroutines-bom | 1.9.0 | Apache-2.0 |
| org.jetbrains.kotlinx:kotlinx-coroutines-core | 1.9.0 | Apache-2.0 |
| org.jetbrains.kotlinx:kotlinx-coroutines-core-jvm | 1.9.0 | Apache-2.0 |
| org.jspecify:jspecify | 1.0.0 | Apache-2.0 |
| org.slf4j:slf4j-api | 2.0.17 | MIT |

另有 4 个 `io.flutter` 引擎 AAR（BSD-3-Clause，按 ABI 拆分：arm64_v8a_release、armeabi_v7a_release、flutter_embedding_release、x86_64_release），其许可文本同样收录在 `NOTICES`。

## 三、服务端与工具链（不随包分发）

这些组件只用于独立部署的子项目或开发脚本，不进入应用安装包：

**npm 生产依赖**（2 个）：

| 组件 | 版本 | 许可证 | 所属子项目 |
| --- | --- | --- | --- |
| @edgeone/pages-blob | 0.0.14 | MIT | announce-platform |
| express | 4.22.3 | MIT | announce-platform |

**Go 模块**：`server/`、`subprojects/go_proxy/`、`tool/gateway_go/` 的 `go.mod` 均无第三方 require，只依赖 Go 标准库（BSD-3-Clause）。

**Python 脚本**：`tool/` 下的抓取脚本使用 requests、urllib3、cryptography、pycryptodome、beautifulsoup4、Pillow，未固定版本，随执行环境提供，不随包分发。

**鸿蒙工程**：`harmonyos_app/` 是同一应用的独立分支，依赖为上述 Dart 清单的子集但版本不同，以其自身的 `pubspec.lock` 为准。

## 四、开发与构建期依赖（Dart 20 个 + npm 3 个，不随包分发）

根包的 `dev_dependencies` 及其独占依赖，以及 `subprojects/cf-proxy` 的构建工具。

| 组件 | 版本 | 许可证 | 地址 |
| --- | --- | --- | --- |
| boolean_selector | 2.1.2 | BSD-3-Clause | <https://pub.dev/packages/boolean_selector> |
| checked_yaml | 2.0.4 | BSD-3-Clause | <https://pub.dev/packages/checked_yaml> |
| cli_util | 0.4.2 | BSD-3-Clause | <https://pub.dev/packages/cli_util> |
| code_assets | 2.1.0 | BSD-3-Clause | <https://pub.dev/packages/code_assets> |
| fake_async | 1.3.3 | Apache-2.0 | <https://pub.dev/packages/fake_async> |
| flutter_launcher_icons | 0.14.4 | MIT | <https://pub.dev/packages/flutter_launcher_icons> |
| flutter_lints | 6.0.0 | BSD-3-Clause | <https://pub.dev/packages/flutter_lints> |
| hooks | 2.2.0 | BSD-3-Clause | <https://pub.dev/packages/hooks> |
| leak_tracker | 11.0.2 | BSD-3-Clause | <https://pub.dev/packages/leak_tracker> |
| leak_tracker_flutter_testing | 3.0.10 | BSD-3-Clause | <https://pub.dev/packages/leak_tracker_flutter_testing> |
| leak_tracker_testing | 3.0.2 | BSD-3-Clause | <https://pub.dev/packages/leak_tracker_testing> |
| lints | 6.1.0 | BSD-3-Clause | <https://pub.dev/packages/lints> |
| matcher | 0.12.20 | BSD-3-Clause | <https://pub.dev/packages/matcher> |
| record_use | 1.1.1 | BSD-3-Clause | <https://pub.dev/packages/record_use> |
| shelf | 1.4.2 | BSD-3-Clause | <https://pub.dev/packages/shelf> |
| shelf_static | 1.1.3 | BSD-3-Clause | <https://pub.dev/packages/shelf_static> |
| stack_trace | 1.12.2 | BSD-3-Clause | <https://pub.dev/packages/stack_trace> |
| stream_channel | 2.1.4 | BSD-3-Clause | <https://pub.dev/packages/stream_channel> |
| test_api | 0.7.12 | BSD-3-Clause | <https://pub.dev/packages/test_api> |
| vm_service | 15.3.0 | BSD-3-Clause | <https://pub.dev/packages/vm_service> |

**npm 构建工具**（3 个）：

| 组件 | 版本 | 许可证 | 所属子项目 |
| --- | --- | --- | --- |
| @cloudflare/workers-types | 5.20261019.1 | MIT OR Apache-2.0 | cf-proxy |
| typescript | 5.9.3 | Apache-2.0 | cf-proxy |
| wrangler | 4.151.2 | MIT OR Apache-2.0 | cf-proxy |
