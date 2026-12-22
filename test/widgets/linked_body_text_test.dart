import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/widgets/linked_body_text.dart';

void main() {
  test('空行分段，段内换行保留', () {
    final blocks = parseBodyTextBlocks('第一行\n第二行\n\n第二段');
    expect(blocks, hasLength(2));
    expect(blocks[0], isA<BodyParagraph>());
    expect(blocks[0].text, '第一行\n第二行');
    expect(blocks[1].text, '第二段');
  });

  test('列表项与中文序号标题单独成块', () {
    final blocks = parseBodyTextBlocks('一、时间\n\n- 条目一\n- 条目二');
    expect(blocks[0], isA<BodyHeading>());
    expect(blocks[0].text, '一、时间');
    expect(blocks[1], isA<BodyBullet>());
    expect(blocks[1].text, '条目一');
    expect(blocks[2].text, '条目二');
  });

  test('空文本不产生块', () {
    expect(parseBodyTextBlocks('   \n\n '), isEmpty);
  });

  testWidgets('正文渲染出段落，地址可点击', (tester) async {
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SelectionArea(
            child: LinkedBodyText(
              '报名见 https://njust.91job.org.cn/sub-station/detail 查看',
              onLinkTap: (uri) => opened = uri,
            ),
          ),
        ),
      ),
    );
    expect(find.textContaining('报名见'), findsOneWidget);

    await tester.tapOnText(
      find.textRange.ofSubstring(
        'https://njust.91job.org.cn/sub-station/detail',
      ),
    );
    await tester.pump();
    expect(opened, Uri.parse('https://njust.91job.org.cn/sub-station/detail'));
  });

  testWidgets('地址不吞掉结尾标点', (tester) async {
    Uri? opened;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LinkedBodyText(
            '见（http://a.example.com/x），。',
            onLinkTap: (uri) => opened = uri,
          ),
        ),
      ),
    );
    await tester.tapOnText(
      find.textRange.ofSubstring('http://a.example.com/x'),
    );
    await tester.pump();
    expect(opened, Uri.parse('http://a.example.com/x'));
    expect(find.textContaining('），。'), findsOneWidget);
  });
}
