/// 首页（播放列表 / 设置 / 关于等）的屏幕方向策略执行入口。
///
/// 移动端应用：启动首页、退出播放页、以及在设置页切换选项时都调用
/// [applyHomeOrientationPolicy]，保证三处行为一致。
///
/// 播放页本身不受此策略限制：仍按视频横竖版自动转屏（见 PlayerPage）。
library;

import 'package:flutter/services.dart';

import '../settings/app_settings.dart';
import 'platform_utils.dart';

/// 首页是否处于"强制竖屏"策略。
bool get homeOrientationLockedPortrait =>
    isMobilePlatform && homeOrientationMode.value == 'portrait';

/// 按当前设置应用首页方向。
///
/// - 强制竖屏：锁 `portraitUp`，即使手机横着拿首页也保持竖屏；
/// - 跟随系统：放开四个方向，由系统按自动旋转开关与重力传感器决定
///   （等效于原行为；不要传空列表 —— 实测空列表映射到 UNSPECIFIED 后，
///   从强制横屏的播放页退出时系统可能不会主动评估传感器，页面会卡在横屏）。
Future<void> applyHomeOrientationPolicy() async {
  if (!isMobilePlatform) return;
  if (homeOrientationLockedPortrait) {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
    ]);
  } else {
    await SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.portraitDown,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
  }
}
