import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/lost_found_item.dart';
import 'package:njust_schedule/services/njust_jwc_service.dart';
import 'package:njust_schedule/viewmodels/zxzx_consult_view_model.dart';

class _FakeService extends NjustJwcService {
  int attachmentCalls = 0;

  @override
  Future<List<LostFoundAttachment>> fetchConsultAttachments(
    String token,
  ) async {
    attachmentCalls++;
    return const [
      LostFoundAttachment(
        id: 'image-1',
        name: '现场照片.jpg',
        fileUrl: '/publicappnew/sys/emapcomponent/file/file-1.do',
        middleUrl: '/publicappnew/sys/emapcomponent/file/file-1_1.do',
        smallUrl: '/publicappnew/sys/emapcomponent/file/file-1_2.do',
        isImage: true,
      ),
      LostFoundAttachment(
        id: 'file-1',
        name: '说明.pdf',
        fileUrl: '/publicappnew/sys/emapcomponent/file/file-2.do',
        smallUrl: '',
        middleUrl: '',
        isImage: false,
      ),
    ];
  }
}

void main() {
  test('Web 图片使用学校直链且只解析图片附件', () async {
    final service = _FakeService();
    final viewModel = ZxzxConsultViewModel(service);

    final urls = await viewModel.directImageUrlsOf('token');
    final cached = await viewModel.directImageUrlsOf('token');

    expect(urls, [
      'https://ehall.njust.edu.cn/publicappnew/sys/emapcomponent/file/'
          'file-1_1.do',
    ]);
    expect(cached, same(urls));
    expect(service.attachmentCalls, 1);
  });
}
