import 'package:flutter_test/flutter_test.dart';
import 'package:njust_schedule/models/employment_info.dart';
import 'package:njust_schedule/services/employment_service.dart';

void main() {
  test('岗位详情用查询参数，其余栏目详情用路径参数', () {
    expect(
      employmentDetailUri(EmploymentColumn.jobs, '123').toString(),
      'https://njust.91job.org.cn/web/wsjysc/lbxq/getZpgwxq'
      '?zpgwid=123&xxdm=10288',
    );
    expect(
      employmentDetailUri(
        EmploymentColumn.fairs,
        '1000000000082063',
      ).toString(),
      'https://njust.91job.org.cn/web/wsjysc/lbxq/getZphxq/1000000000082063',
    );
    expect(
      employmentDetailUri(
        EmploymentColumn.lectures,
        '1000000000344070',
      ).toString(),
      'https://njust.91job.org.cn/web/wsjysc/lbxq/getXjhxq/1000000000344070',
    );
    expect(
      employmentDetailUri(EmploymentColumn.news, '5C08').toString(),
      'https://njust.91job.org.cn/web/wsjysc/lbxq/getTzggxq/5C08',
    );
  });
}
