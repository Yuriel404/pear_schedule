import 'package:flutter/material.dart';

import '../app/app_colors.dart';
import '../app/app_typography.dart';
import 'app_section_card.dart';

/// 宿舍用电概况。冬季制热开启电辅热，耗电明显高于夏季制冷。
const String dormEnergyUsageNote =
    '宿舍用电的大头是空调，冬季制热往往会同时开启“电辅热”，每小时约耗电 '
    '1.5~2 度（开一晚 8 小时约 12~16 度）；夏季制冷仅压缩机工作，每小时约耗电 '
    '0.8~1.2 度（一晚约 6~10 度），因此冬天电费明显更高属于正常现象。'
    '此外，空调安装不规范或散热不良（如外机装在阳台/走廊内、未抽真空等），'
    '以及房间保温、设定温度和开关频率，都会影响实际耗电量。';

/// 宿舍安全用电提醒。
const String dormEnergySafetyNote =
    '请选用正规厂家生产、同时标有产品型号、生产厂家和 CCC 标识的设备。'
    '切勿私拉乱接、串联插排或同时接入多个大功率电器。'
    '请不要将插排放在床上或用衣物、书本遮挡散热孔。'
    '设备充满电或人离开宿舍时需及时断电；插拔插头请保持手部干燥并握住插头本体，'
    '不要拉扯电线。如遇插座、线路、设备发烫、有焦糊味、冒烟或频繁跳闸，'
    '请立即断电并联系宿管或后勤报修，切勿擅自拆改线路与电表。';

/// 宿舍电费页底部的用电说明与安全提醒，南京、江阴两页共用。
class DormEnergyNotes extends StatelessWidget {
  const DormEnergyNotes({super.key});

  @override
  Widget build(BuildContext context) {
    final secondary = AppColors.textSecondary(context);
    final primary = AppColors.textPrimary(context);
    return AppSectionCard(
      title: '宿舍用电说明',
      density: AppSectionDensity.compact,
      elevated: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            dormEnergyUsageNote,
            style: AppType.secondary.copyWith(color: secondary, height: 1.65),
          ),
          const SizedBox(height: 14),
          Text(
            '安全用电提醒',
            style: AppType.bodyDense.copyWith(
              color: primary,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            dormEnergySafetyNote,
            style: AppType.secondary.copyWith(color: secondary, height: 1.65),
          ),
        ],
      ),
    );
  }
}
