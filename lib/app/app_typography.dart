import 'package:flutter/widgets.dart';

import 'package:flutter_miuix/miuix.dart';

abstract final class AppTypography {
  // 大标题 w700，分区与组件标题 w600，正文与控件 w400。
  static const inherited = TextStyle(fontSize: 16, fontWeight: FontWeight.w400);

  static TextStyle measurementStyle(TextStyle style) => inherited.merge(style);

  static const largeTitle = TextStyle(
    fontSize: 34,
    fontWeight: FontWeight.w700,
  );
  static const title = TextStyle(fontSize: 28, fontWeight: FontWeight.w600);
  static const title2 = TextStyle(fontSize: 22, fontWeight: FontWeight.w600);
  static const title3 = TextStyle(fontSize: 20, fontWeight: FontWeight.w600);
  static const headline = TextStyle(fontSize: 17, fontWeight: FontWeight.w600);
  static const sectionHeader = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w600,
  );
  static const body = TextStyle(fontSize: 17, fontWeight: FontWeight.w400);
  static const callout = TextStyle(fontSize: 16, fontWeight: FontWeight.w400);
  static const subheadline = TextStyle(
    fontSize: 15,
    fontWeight: FontWeight.w400,
  );
  static const footnote = TextStyle(fontSize: 13, fontWeight: FontWeight.w400);
  static const caption = TextStyle(fontSize: 12, fontWeight: FontWeight.w400);
  static const caption2 = TextStyle(fontSize: 11, fontWeight: FontWeight.w400);
  static const button = TextStyle(fontSize: 17, fontWeight: FontWeight.w400);
  static const miuix = MiuixTextStyles(
    main: body,
    paragraph: body,
    body1: callout,
    body2: subheadline,
    button: button,
    footnote1: footnote,
    footnote2: caption2,
    headline1: headline,
    headline2: callout,
    subtitle: sectionHeader,
    title1: largeTitle,
    title2: title,
    title3: title2,
    title4: title3,
  );
}
