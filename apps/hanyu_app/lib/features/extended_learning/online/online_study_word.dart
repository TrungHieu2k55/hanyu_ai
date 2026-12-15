import 'package:uuid/uuid.dart';

import '../../../core/network/learner_api.dart';

Future<void> saveOnlineStudyWord(
  LearnerApi api, {
  required String account,
  required String scope,
  required String hanzi,
  required String pinyin,
  required String meaning,
}) async {
  final results = await api.get(
    '/v1/vocabulary',
    query: {'q': hanzi, 'limit': '50'},
  );
  final matches = jsonRows(results)
      .where((row) => row['hanzi'] == hanzi && row['pinyin'] == pinyin)
      .toList();
  if (matches.length > 1) {
    throw StateError('Có nhiều mục từ trùng. Hãy chọn từ trong từ điển.');
  }
  const uuid = Uuid();
  const endpoint = '/v1/learning-items';
  if (matches.length == 1) {
    await api.write(endpoint, uuid.v4(), {
      'source': {'kind': 'canonical', 'entry_id': matches.single['entry_id']},
    });
    return;
  }
  final saved = await api.write(
    endpoint,
    uuid.v5(Namespace.url.value, 'hanyu:$scope:$account:$hanzi:$pinyin'),
    {
      'source': {
        'kind': 'personal_new',
        'personal': {
          'hanzi': hanzi,
          'pinyin': pinyin,
          'vietnamese': meaning,
          'source': {'kind': 'manual'},
        },
      },
    },
  );
  final mergedTarget = saved['merged_into_id'];
  final current = saved['status'] == 'merged' && mergedTarget is String
      ? await api.get('$endpoint/$mergedTarget')
      : saved;
  if (current['status'] == 'active') {
    return;
  }
  final id = current['id'];
  final version = current['version'];
  if (current['status'] != 'archived' || id is! String || version is! int) {
    throw StateError('Chưa xác định được mục từ đang dùng trong bộ ôn.');
  }
  await api.write('$endpoint/$id', uuid.v4(), {
    'status': 'active',
    'expected_version': version,
  }, method: 'PATCH');
}
